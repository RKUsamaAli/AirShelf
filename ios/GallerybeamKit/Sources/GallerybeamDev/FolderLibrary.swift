import Foundation
import GallerybeamCore

/// A `MediaLibrary` backed by a folder on disk, for running the server
/// without an iPhone. Sub-folders become folders and albums:
///
/// - The root lists two "smart albums" (All Photos, Videos), then each
///   sub-folder.
/// - A folder that has sub-folders is a `folder`; if it also holds files
///   directly, those appear as an extra album inside it.
/// - A folder with only files is an `album`.
final class FolderLibrary: MediaLibrary, @unchecked Sendable {
    let root: URL
    let deviceName: String
    let platform: String
    let cache: DiskCache

    private struct Entry {
        var item: MediaItem
        var url: URL
        var codec: String?
    }

    private var all: [Entry] = []
    private var byID: [String: Entry] = [:]
    /// Directory relative path -> media in that directory (not nested).
    private var dirMedia: [String: [Entry]] = [:]
    /// Directory relative path -> child directory relative paths.
    private var dirChildren: [String: [String]] = [:]

    private let lock = NSLock()
    private var jobs: [String: Double] = [:]

    static let smartAll = "smart-all"
    static let smartVideos = "smart-videos"
    static let selfSuffix = "#files"

    init(root: URL, cache: DiskCache, deviceName: String = "Gallerybeam Dev") {
        self.root = root.standardizedFileURL
        self.cache = cache
        self.deviceName = deviceName
        #if os(macOS)
        self.platform = "macos"
        #else
        self.platform = "linux"
        #endif
        scan()
    }

    // MARK: Scanning

    private func scan() {
        let fm = FileManager.default
        var entries: [Entry] = []
        var dirs: [String: [String]] = ["": []]
        let rootPath = root.path
        guard let it = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey],
                                     options: [.skipsHiddenFiles]) else { return }
        for case let url as URL in it {
            let rel = String(url.standardizedFileURL.path.dropFirst(rootPath.count + 1))
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey])
            let parent = (rel as NSString).deletingLastPathComponent
            if values?.isDirectory == true {
                dirs[rel, default: []] = dirs[rel] ?? []
                dirs[parent, default: []].append(rel)
                continue
            }
            guard let kind = MimeType.kind(forExtension: url.pathExtension) else { continue }
            let mtime = Int64((values?.contentModificationDate ?? Date()).timeIntervalSince1970 * 1000)
            var width = 0, height = 0
            var duration: Double?
            var codec: String?
            if kind == .video, let info = Tools.probeVideo(url) {
                width = info.width; height = info.height; duration = info.duration; codec = info.codec
            } else if kind == .image, let (w, h) = Tools.probeImageSize(url) {
                width = w; height = h
            }
            let item = MediaItem(id: MediaID.encode(rel), type: kind, width: width, height: height,
                                 duration: kind == .video ? (duration ?? 0) : nil,
                                 size: Int64(values?.fileSize ?? 0), createdAt: mtime,
                                 mime: MimeType.forExtension(url.pathExtension), version: String(mtime),
                                 name: url.lastPathComponent)
            entries.append(Entry(item: item, url: url, codec: codec))
        }
        entries.sort { ($0.item.createdAt, $0.item.id) > ($1.item.createdAt, $1.item.id) }
        all = entries
        byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.item.id, $0) })
        var media: [String: [Entry]] = [:]
        for e in entries {
            let rel = MediaID.decode(e.item.id) ?? ""
            media[(rel as NSString).deletingLastPathComponent, default: []].append(e)
        }
        dirMedia = media
        dirChildren = dirs.mapValues { $0.sorted() }
    }

    // MARK: MediaLibrary

    func counts() async throws -> LibraryCounts {
        LibraryCounts(images: all.filter { $0.item.type == .image }.count,
                      videos: all.filter { $0.item.type == .video }.count)
    }

    func media(type: MediaKind?, offset: Int, limit: Int) async throws -> MediaSlice {
        slice(all, type: type, offset: offset, limit: limit)
    }

    func folders(parent: String?) async throws -> FolderListing {
        guard let parent else {
            var list: [FolderEntry] = [
                entry(albumID: Self.smartAll, name: "All Photos", items: all),
                entry(albumID: Self.smartVideos, name: "Videos", items: all.filter { $0.item.type == .video }),
            ]
            if let rootFiles = dirMedia[""], !rootFiles.isEmpty {
                list.append(entry(albumID: MediaID.encode(Self.selfSuffix), name: "Unsorted", items: rootFiles))
            }
            list += (dirChildren[""] ?? []).map(folderEntry)
            return FolderListing(folders: list, path: [])
        }
        guard let rel = MediaID.decode(parent), dirChildren[rel] != nil, !(dirChildren[rel] ?? []).isEmpty else {
            throw LibraryError.notFound
        }
        var list: [FolderEntry] = []
        if let own = dirMedia[rel], !own.isEmpty {
            list.append(entry(albumID: MediaID.encode(rel + Self.selfSuffix), name: "Files in \(name(of: rel))", items: own))
        }
        list += (dirChildren[rel] ?? []).map(folderEntry)
        return FolderListing(folders: list, path: crumbs(rel))
    }

    func albumMedia(id: String, type: MediaKind?, offset: Int, limit: Int) async throws -> MediaSlice {
        if id == Self.smartAll {
            var s = slice(all, type: type, offset: offset, limit: limit)
            s.folder = Crumb(id: id, name: "All Photos"); s.path = [s.folder!]
            return s
        }
        if id == Self.smartVideos {
            var s = slice(all.filter { $0.item.type == .video }, type: type, offset: offset, limit: limit)
            s.folder = Crumb(id: id, name: "Videos"); s.path = [s.folder!]
            return s
        }
        guard let raw = MediaID.decode(id) else { throw LibraryError.notFound }
        let isSelf = raw.hasSuffix(Self.selfSuffix)
        let rel = isSelf ? String(raw.dropLast(Self.selfSuffix.count)) : raw
        guard let items = dirMedia[rel] ?? (dirChildren[rel] != nil ? [] : nil) else { throw LibraryError.notFound }
        var s = slice(items, type: type, offset: offset, limit: limit)
        let crumb = Crumb(id: id, name: isSelf ? (rel.isEmpty ? "Unsorted" : "Files in \(name(of: rel))") : name(of: rel))
        s.folder = crumb
        s.path = (isSelf ? crumbs(rel) : crumbs((rel as NSString).deletingLastPathComponent)) + [crumb]
        return s
    }

    func thumbnail(id: String, size: Int) async throws -> AssetPayload {
        let e = try lookup(id)
        let key = "thumb-\(id)-\(e.item.version)-\(size).jpg"
        if let data = cache.data(for: key) { return AssetPayload(body: .data(data), mime: "image/jpeg") }
        let out = cache.url(for: key)
        if Tools.thumbnail(of: e.url, size: size, isVideo: e.item.type == .video, to: out),
           let data = try? Data(contentsOf: out) {
            cache.register(key: key)
            return AssetPayload(body: .data(data), mime: "image/jpeg")
        }
        if e.item.type == .image { return AssetPayload(body: .data(try Data(contentsOf: e.url)), mime: e.item.mime) }
        return AssetPayload(body: .data(Data(Placeholder.svg(label: "▶", seed: id).utf8)), mime: "image/svg+xml")
    }

    func image(id: String, acceptsHEIC: Bool) async throws -> AssetPayload {
        let e = try lookup(id)
        guard e.item.type == .image else { throw LibraryError.notFound }
        let isHEIC = e.item.mime == "image/heic" || e.item.mime == "image/heif"
        if isHEIC && !acceptsHEIC {
            let key = "jpeg-\(id)-\(e.item.version).jpg"
            if let data = cache.data(for: key) { return AssetPayload(body: .data(data), mime: "image/jpeg") }
            let out = cache.url(for: key)
            if Tools.toJPEG(e.url, to: out), let data = try? Data(contentsOf: out) {
                cache.register(key: key)
                return AssetPayload(body: .data(data), mime: "image/jpeg")
            }
        }
        return AssetPayload(body: .data(try Data(contentsOf: e.url)), mime: e.item.mime)
    }

    func prepareVideo(id: String, compatible: Bool) async throws -> VideoPreparation {
        let e = try lookup(id)
        guard e.item.type == .video else { throw LibraryError.notFound }
        guard compatible, needsConversion(e) else { return VideoPreparation(ready: true, progress: 1, converted: false) }
        let key = convertedKey(e)
        if cache.lookup(key) != nil { return VideoPreparation(ready: true, progress: 1, converted: true) }
        let running: Double? = lock.locked {
            if let p = jobs[key] { return p }
            jobs[key] = 0
            return nil
        }
        if let running { return VideoPreparation(ready: false, progress: running, converted: true) }
        let out = cache.url(for: key)
        let duration = e.item.duration ?? 0
        Thread.detachNewThread { [weak self] in
            guard let self else { return }
            let tmp = out.appendingPathExtension("part.mp4")
            let ok = Tools.transcodeH264(e.url, duration: duration, to: tmp) { p in
                self.lock.locked { self.jobs[key] = p }
            }
            if ok { try? FileManager.default.moveItem(at: tmp, to: out); self.cache.register(key: key) }
            else { try? FileManager.default.removeItem(at: tmp) }
            self.lock.locked { self.jobs[key] = nil }
        }
        return VideoPreparation(ready: false, progress: 0, converted: true)
    }

    func video(id: String, compatible: Bool) async throws -> AssetPayload {
        let e = try lookup(id)
        guard e.item.type == .video else { throw LibraryError.notFound }
        if compatible, needsConversion(e) {
            let key = convertedKey(e)
            guard let url = cache.lookup(key) else {
                let p = lock.locked { jobs[key] ?? 0 }
                throw LibraryError.notReady(progress: p)
            }
            return AssetPayload(body: .file(url), mime: "video/mp4")
        }
        return AssetPayload(body: .file(e.url), mime: e.item.mime)
    }

    func original(id: String) async throws -> AssetPayload {
        let e = try lookup(id)
        return AssetPayload(body: .file(e.url), mime: e.item.mime, filename: e.url.lastPathComponent)
    }

    func items(ids: [String]) async throws -> [MediaItem] {
        let wanted = Set(ids)
        return all.filter { wanted.contains($0.item.id) }.map(\.item)
    }

    // MARK: Helpers

    private func lookup(_ id: String) throws -> Entry {
        guard let e = byID[id] else { throw LibraryError.notFound }
        return e
    }

    private func needsConversion(_ e: Entry) -> Bool {
        guard let c = e.codec?.lowercased() else { return false }
        return c == "hevc" || c == "h265"
    }

    private func convertedKey(_ e: Entry) -> String { "h264-\(e.item.id)-\(e.item.version).mp4" }

    private func slice(_ list: [Entry], type: MediaKind?, offset: Int, limit: Int) -> MediaSlice {
        let filtered = type.map { t in list.filter { $0.item.type == t } } ?? list
        let start = min(offset, filtered.count)
        let end = min(start + limit, filtered.count)
        return MediaSlice(items: filtered[start..<end].map(\.item), total: filtered.count)
    }

    private func name(of rel: String) -> String { (rel as NSString).lastPathComponent }

    private func crumbs(_ rel: String) -> [Crumb] {
        guard !rel.isEmpty else { return [] }
        var out: [Crumb] = []
        var acc = ""
        for part in rel.split(separator: "/") {
            acc = acc.isEmpty ? String(part) : acc + "/" + part
            out.append(Crumb(id: MediaID.encode(acc), name: String(part)))
        }
        return out
    }

    private func folderEntry(_ rel: String) -> FolderEntry {
        let children = dirChildren[rel] ?? []
        if children.isEmpty {
            return entry(albumID: MediaID.encode(rel), name: name(of: rel), items: dirMedia[rel] ?? [])
        }
        let own = (dirMedia[rel]?.isEmpty == false) ? 1 : 0
        let cover = newestDescendant(rel)
        return FolderEntry(id: MediaID.encode(rel), name: name(of: rel), kind: .folder, count: children.count + own,
                           coverId: cover?.item.id, coverVersion: cover?.item.version)
    }

    /// Newest item anywhere under `rel`, for folder covers.
    private func newestDescendant(_ rel: String) -> Entry? {
        let prefix = rel + "/"
        return all.first { e in (MediaID.decode(e.item.id) ?? "").hasPrefix(prefix) }
    }

    private func entry(albumID: String, name: String, items: [Entry]) -> FolderEntry {
        FolderEntry(id: albumID, name: name, kind: .album, count: items.count,
                    coverId: items.first?.item.id, coverVersion: items.first?.item.version)
    }
}

enum Placeholder {
    /// A coloured square with a label, for fake libraries.
    static func svg(label: String, seed: String, width: Int = 300, height: Int = 300) -> String {
        var h: UInt32 = 2166136261
        for b in seed.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        let hue = Int(h % 360)
        return """
        <svg xmlns="http://www.w3.org/2000/svg" width="\(width)" height="\(height)" viewBox="0 0 \(width) \(height)">\
        <rect width="100%" height="100%" fill="hsl(\(hue),55%,45%)"/>\
        <text x="50%" y="50%" fill="#fff" font-family="sans-serif" font-size="\(max(width / 8, 12))" \
        text-anchor="middle" dominant-baseline="middle">\(label)</text></svg>
        """
    }
}
