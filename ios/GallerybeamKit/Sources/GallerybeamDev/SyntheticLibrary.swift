import Foundation
import GallerybeamCore

/// A generated library of any size, for performance tests (10,000 and
/// 50,000 items). Images are SVG placeholders; every video plays the same
/// sample file when one is given.
final class SyntheticLibrary: MediaLibrary, @unchecked Sendable {
    let deviceName = "Synthetic Library"
    let platform = "synthetic"
    let count: Int
    let sampleVideo: URL?
    let videoEvery = 12
    let albumCount = 40
    let start: Int64 = 1_735_689_600_000 // 2025-01-01
    /// Simulates a busy device: each thumbnail takes this long (tests).
    var thumbDelayMs = 0

    init(count: Int, sampleVideo: URL?) {
        self.count = count
        self.sampleVideo = sampleVideo
    }

    private func item(_ i: Int) -> MediaItem {
        let isVideo = i % videoEvery == 5
        let created = start - Int64(i) * 3_600_000
        let portrait = i % 3 == 0
        return MediaItem(id: "s\(i)", type: isVideo ? .video : .image,
                         width: portrait ? 3024 : 4032, height: portrait ? 4032 : 3024,
                         duration: isVideo ? Double(5 + i % 90) : nil, size: Int64(1_000_000 + i % 5_000_000),
                         createdAt: created, mime: isVideo ? "video/mp4" : "image/jpeg",
                         version: String(created), name: isVideo ? "VID_\(i).MP4" : "IMG_\(i).JPG")
    }

    private func index(_ id: String) throws -> Int {
        guard id.hasPrefix("s"), let i = Int(id.dropFirst()), i >= 0, i < count else { throw LibraryError.notFound }
        return i
    }

    /// Indexes of one kind, computed without building arrays.
    private func indexes(type: MediaKind?, in range: Range<Int>) -> [Int] {
        range.filter { i in type == nil || (type == .video) == (i % videoEvery == 5) }
    }

    func counts() async throws -> LibraryCounts {
        let videos = indexes(type: .video, in: 0..<count).count
        return LibraryCounts(images: count - videos, videos: videos)
    }

    func media(type: MediaKind?, offset: Int, limit: Int) async throws -> MediaSlice {
        let all = indexes(type: type, in: 0..<count)
        let s = min(offset, all.count), e = min(s + limit, all.count)
        return MediaSlice(items: all[s..<e].map(item), total: all.count)
    }

    func folders(parent: String?) async throws -> FolderListing {
        if parent == nil {
            let years = FolderEntry(id: "years", name: "By year", kind: .folder, count: albumCount,
                                    coverId: "s1", coverVersion: item(1).version)
            let recents = FolderEntry(id: "a-all", name: "Recents", kind: .album, count: count,
                                      coverId: "s0", coverVersion: item(0).version)
            return FolderListing(folders: [recents, years], path: [])
        }
        guard parent == "years" else { throw LibraryError.notFound }
        let folders = (0..<albumCount).map { a -> FolderEntry in
            let n = (0..<count).filter { $0 % albumCount == a }.count
            return FolderEntry(id: "a\(a)", name: "Album \(a + 1)", kind: .album, count: n,
                               coverId: n > 0 ? "s\(a)" : nil, coverVersion: n > 0 ? item(a).version : nil)
        }
        return FolderListing(folders: folders, path: [Crumb(id: "years", name: "By year")])
    }

    func albumMedia(id: String, type: MediaKind?, offset: Int, limit: Int) async throws -> MediaSlice {
        let members: [Int]
        let crumbs: [Crumb]
        if id == "a-all" {
            members = indexes(type: type, in: 0..<count)
            crumbs = [Crumb(id: id, name: "Recents")]
        } else {
            guard id.hasPrefix("a"), let a = Int(id.dropFirst()), a < albumCount else { throw LibraryError.notFound }
            members = indexes(type: type, in: 0..<count).filter { $0 % albumCount == a }
            crumbs = [Crumb(id: "years", name: "By year"), Crumb(id: id, name: "Album \(a + 1)")]
        }
        let s = min(offset, members.count), e = min(s + limit, members.count)
        return MediaSlice(items: members[s..<e].map(item), total: members.count, folder: crumbs.last, path: crumbs)
    }

    func thumbnail(id: String, size: Int) async throws -> AssetPayload {
        let i = try index(id)
        if thumbDelayMs > 0, size <= 1024 { try await Task.sleep(nanoseconds: UInt64(thumbDelayMs) * 1_000_000) }
        let it = item(i)
        return AssetPayload(body: .data(Data(Placeholder.svg(label: it.type == .video ? "▶ \(i)" : "\(i)", seed: id,
                                                              width: size, height: size).utf8)),
                            mime: "image/svg+xml")
    }

    func image(id: String, acceptsHEIC: Bool) async throws -> AssetPayload {
        let i = try index(id)
        let it = item(i)
        return AssetPayload(body: .data(Data(Placeholder.svg(label: "IMG \(i)", seed: id, width: it.width / 4,
                                                              height: it.height / 4).utf8)),
                            mime: "image/svg+xml")
    }

    func prepareVideo(id: String, compatible: Bool) async throws -> VideoPreparation {
        _ = try index(id)
        return VideoPreparation(ready: true, progress: 1, converted: false)
    }

    func video(id: String, compatible: Bool) async throws -> AssetPayload {
        _ = try index(id)
        guard let sampleVideo else { throw LibraryError.unavailable("no sample video") }
        return AssetPayload(body: .file(sampleVideo), mime: "video/mp4")
    }

    func items(ids: [String]) async throws -> [MediaItem] {
        ids.compactMap { try? index($0) }.sorted().map(item)
    }

    func original(id: String) async throws -> AssetPayload {
        let i = try index(id)
        let it = item(i)
        if it.type == .video { return try await video(id: id, compatible: false).with(filename: it.name) }
        return try await image(id: id, acceptsHEIC: true).with(filename: "IMG_\(i).svg")
    }
}

extension AssetPayload {
    func with(filename: String?) -> AssetPayload {
        var c = self
        c.filename = filename
        return c
    }
}
