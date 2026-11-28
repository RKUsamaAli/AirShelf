import Foundation
import Photos
import UIKit
import UniformTypeIdentifiers
import GallerybeamCore

/// Options the user can change in Settings. Applied when sharing starts.
struct LibraryOptions: Sendable {
    var includeHidden: Bool
    /// Convert HEIC to JPEG and HEVC to H.264 for browsers that need it.
    var autoConvert: Bool
    /// JPEG quality for thumbnails, 0...1.
    var thumbnailQuality: Double
}

/// `MediaLibrary` on top of PhotoKit.
///
/// - Lists come from `PHFetchResult`s, which index lazily, so paging through
///   50,000 assets never loads them all.
/// - Nothing is copied except what the spec allows: thumbnails (small LRU
///   cache), iCloud-only videos and H.264 conversions (500 MB LRU cache).
///   Both caches are cleared when sharing stops.
final class PhotoLibrary: NSObject, MediaLibrary, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    let deviceName: String
    let platform = "ios"
    let options: LibraryOptions
    let thumbCache: DiskCache
    let tempCache: DiskCache

    private let imageManager = PHImageManager.default()
    private let lock = NSLock()
    private var fetchCache: [String: PHFetchResult<PHAsset>] = [:]
    private var resourceInfo: [String: (name: String?, mime: String)] = [:]
    private let thumbLimiter = AsyncLimiter(limit: 6)
    private let imageLimiter = AsyncLimiter(limit: 3)
    /// Set once in init; never changes.
    private(set) var videos: VideoPreparer!

    init(deviceName: String, options: LibraryOptions, thumbCache: DiskCache, tempCache: DiskCache) {
        self.deviceName = deviceName
        self.options = options
        self.thumbCache = thumbCache
        self.tempCache = tempCache
        super.init()
        videos = VideoPreparer(library: self)
        PHPhotoLibrary.shared().register(self)
    }

    /// Call when sharing stops.
    func invalidate() {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
        videos.cancelAll()
        lock.locked {
            fetchCache.removeAll()
            resourceInfo.removeAll()
        }
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        // Simplest correct answer: drop cached fetches; the next request refetches.
        lock.locked { fetchCache.removeAll() }
    }

    // MARK: Fetching

    func fetchOptions(type: MediaKind?) -> PHFetchOptions {
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        switch type {
        case .image?:
            o.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        case .video?:
            o.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        case nil:
            o.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d",
                                      PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        }
        o.includeHiddenAssets = options.includeHidden
        return o
    }

    private func cachedFetch(_ key: String, _ make: () -> PHFetchResult<PHAsset>) -> PHFetchResult<PHAsset> {
        if let hit = lock.locked({ fetchCache[key] }) { return hit }
        let result = make()
        lock.locked { fetchCache[key] = result }
        return result
    }

    func asset(_ id: String) throws -> PHAsset {
        guard let lid = MediaID.decode(id) else { throw LibraryError.notFound }
        let o = PHFetchOptions()
        o.includeHiddenAssets = options.includeHidden
        guard let a = PHAsset.fetchAssets(withLocalIdentifiers: [lid], options: o).firstObject else {
            throw LibraryError.notFound
        }
        return a
    }

    static func version(of a: PHAsset) -> String {
        let d = a.modificationDate ?? a.creationDate ?? Date(timeIntervalSince1970: 0)
        return String(Int64(d.timeIntervalSince1970 * 1000))
    }

    /// Original file name and MIME type, from the asset's primary resource.
    func info(for a: PHAsset) -> (name: String?, mime: String) {
        if let hit = lock.locked({ resourceInfo[a.localIdentifier] }) { return hit }
        let resources = PHAssetResource.assetResources(for: a)
        let primaryTypes: [PHAssetResourceType] = a.mediaType == .video ? [.video, .fullSizeVideo] : [.photo, .fullSizePhoto]
        let primary = resources.first { primaryTypes.contains($0.type) } ?? resources.first
        let fallback = a.mediaType == .video ? "video/quicktime" : "image/jpeg"
        let mime = primary.flatMap { UTType($0.uniformTypeIdentifier)?.preferredMIMEType } ?? fallback
        let result = (name: primary?.originalFilename, mime: mime)
        lock.locked { resourceInfo[a.localIdentifier] = result }
        return result
    }

    func item(_ a: PHAsset) -> MediaItem {
        let created = Int64((a.creationDate ?? Date(timeIntervalSince1970: 0)).timeIntervalSince1970 * 1000)
        let i = info(for: a)
        return MediaItem(id: MediaID.encode(a.localIdentifier), type: a.mediaType == .video ? .video : .image,
                         width: a.pixelWidth, height: a.pixelHeight,
                         duration: a.mediaType == .video ? a.duration : nil, size: nil,
                         createdAt: created, mime: i.mime, version: Self.version(of: a), name: i.name)
    }

    private func slice(_ fetch: PHFetchResult<PHAsset>, offset: Int, limit: Int) -> MediaSlice {
        let total = fetch.count
        let end = min(offset + limit, total)
        guard offset < end else { return MediaSlice(items: [], total: total) }
        let assets = fetch.objects(at: IndexSet(integersIn: offset..<end))
        return MediaSlice(items: assets.map(item), total: total)
    }

    // MARK: MediaLibrary: lists

    func counts() async throws -> LibraryCounts {
        LibraryCounts(images: cachedFetch("all-image") { PHAsset.fetchAssets(with: fetchOptions(type: .image)) }.count,
                      videos: cachedFetch("all-video") { PHAsset.fetchAssets(with: fetchOptions(type: .video)) }.count)
    }

    func media(type: MediaKind?, offset: Int, limit: Int) async throws -> MediaSlice {
        let key = "all-\(type?.rawValue ?? "any")"
        let fetch = cachedFetch(key) { PHAsset.fetchAssets(with: fetchOptions(type: type)) }
        return slice(fetch, offset: offset, limit: limit)
    }

    /// Smart albums shown at the root, in this order, when not empty.
    private var smartAlbumTypes: [PHAssetCollectionSubtype] {
        var list: [PHAssetCollectionSubtype] = [
            .smartAlbumUserLibrary, .smartAlbumFavorites, .smartAlbumVideos, .smartAlbumSelfPortraits,
            .smartAlbumLivePhotos, .smartAlbumDepthEffect, .smartAlbumPanoramas, .smartAlbumScreenshots,
            .smartAlbumSlomoVideos, .smartAlbumTimelapses, .smartAlbumBursts, .smartAlbumAnimated,
            .smartAlbumLongExposures,
        ]
        if options.includeHidden { list.append(.smartAlbumAllHidden) }
        return list
    }

    func folders(parent: String?) async throws -> FolderListing {
        if let parent {
            guard let lid = MediaID.decode(parent),
                  let list = PHCollectionList.fetchCollectionLists(withLocalIdentifiers: [lid], options: nil).firstObject else {
                throw LibraryError.notFound
            }
            let children = PHCollection.fetchCollections(in: list, options: nil)
            return FolderListing(folders: entries(children), path: ancestors(of: list) + [crumb(list)])
        }
        var out: [FolderEntry] = []
        for subtype in smartAlbumTypes {
            let found = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: subtype, options: nil)
            found.enumerateObjects { c, _, _ in
                if let e = self.albumEntry(c), e.count > 0 { out.append(e) }
            }
        }
        out += entries(PHCollectionList.fetchTopLevelUserCollections(with: nil))
        return FolderListing(folders: out, path: [])
    }

    func albumMedia(id: String, type: MediaKind?, offset: Int, limit: Int) async throws -> MediaSlice {
        guard let lid = MediaID.decode(id),
              let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [lid], options: nil).firstObject else {
            throw LibraryError.notFound
        }
        let fetch = cachedFetch("album-\(lid)-\(type?.rawValue ?? "any")") {
            PHAsset.fetchAssets(in: album, options: fetchOptions(type: type))
        }
        var s = slice(fetch, offset: offset, limit: limit)
        let me = crumb(album)
        s.folder = me
        s.path = (album.assetCollectionType == .smartAlbum ? [] : ancestors(of: album)) + [me]
        return s
    }

    private func entries(_ collections: PHFetchResult<PHCollection>) -> [FolderEntry] {
        var out: [FolderEntry] = []
        collections.enumerateObjects { c, _, _ in
            if let album = c as? PHAssetCollection {
                if let e = self.albumEntry(album) { out.append(e) }
            } else if let list = c as? PHCollectionList {
                let children = PHCollection.fetchCollections(in: list, options: nil)
                let cover = self.coverAsset(in: children, depth: 0)
                out.append(FolderEntry(id: MediaID.encode(list.localIdentifier), name: list.localizedTitle ?? "Folder",
                                       kind: .folder, count: children.count,
                                       coverId: cover.map { MediaID.encode($0.localIdentifier) },
                                       coverVersion: cover.map(Self.version)))
            }
        }
        return out
    }

    /// Newest asset of the first non-empty album inside a folder (looking a few levels deep).
    private func coverAsset(in collections: PHFetchResult<PHCollection>, depth: Int) -> PHAsset? {
        guard depth < 4 else { return nil }
        var found: PHAsset?
        collections.enumerateObjects { c, _, stop in
            if let album = c as? PHAssetCollection {
                let o = self.fetchOptions(type: nil)
                o.fetchLimit = 1
                found = PHAsset.fetchAssets(in: album, options: o).firstObject
            } else if let list = c as? PHCollectionList {
                found = self.coverAsset(in: PHCollection.fetchCollections(in: list, options: nil), depth: depth + 1)
            }
            if found != nil { stop.pointee = true }
        }
        return found
    }

    private func albumEntry(_ album: PHAssetCollection) -> FolderEntry? {
        let fetch = PHAsset.fetchAssets(in: album, options: fetchOptions(type: nil))
        let cover = fetch.firstObject
        return FolderEntry(id: MediaID.encode(album.localIdentifier), name: album.localizedTitle ?? "Album",
                           kind: .album, count: fetch.count,
                           coverId: cover.map { MediaID.encode($0.localIdentifier) },
                           coverVersion: cover.map(Self.version))
    }

    private func crumb(_ c: PHCollection) -> Crumb {
        Crumb(id: MediaID.encode(c.localIdentifier), name: c.localizedTitle ?? "Album")
    }

    /// Folders containing `c`, from the top down (not including `c`).
    private func ancestors(of c: PHCollection) -> [Crumb] {
        var chain: [Crumb] = []
        var current = c
        while chain.count < 32, let parent = PHCollectionList.fetchCollectionListsContaining(current, options: nil).firstObject {
            chain.insert(crumb(parent), at: 0)
            current = parent
        }
        return chain
    }

    // MARK: MediaLibrary: bytes

    func thumbnail(id: String, size: Int) async throws -> AssetPayload {
        let a = try asset(id)
        let key = "thumb-\(id)-\(Self.version(of: a))-\(size).jpg"
        if let data = thumbCache.data(for: key) { return AssetPayload(body: .data(data), mime: "image/jpeg") }
        // Screen-sized images (the viewer) get a higher quality than grid thumbnails.
        let quality = size > 1024 ? 0.85 : options.thumbnailQuality
        let started = Date()
        let data: Data = try await thumbLimiter.run {
            let image = try await self.bestImage(a, size: size)
            guard let jpeg = image.jpegData(compressionQuality: quality) else {
                throw LibraryError.unavailable("thumbnail encoding failed")
            }
            return jpeg
        }
        Self.logIfSlow("image \(size)px", since: started)
        thumbCache.store(data, for: key)
        return AssetPayload(body: .data(data), mime: "image/jpeg")
    }

    /// An image about `size` px on the long side. Uses what's already on the
    /// device first (with "Optimize iPhone Storage", that's a screen-sized
    /// copy), so it's quick even when iCloud can't be reached, e.g. over
    /// mobile data while the iPhone is a hotspot. Goes to iCloud only when the
    /// local copy is much smaller than asked, and falls back to the local copy
    /// if that fails.
    private func bestImage(_ a: PHAsset, size: Int) async throws -> UIImage {
        let local = await localImage(a, size: size)
        if let local, Self.pixels(local) >= CGFloat(size) * 0.6 { return local }
        do {
            return try await requestImage(a, size: size)
        } catch {
            if let local { return local }
            throw error
        }
    }

    /// Best image available without the network, or nil.
    private func localImage(_ a: PHAsset, size: Int) async -> UIImage? {
        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = false
        o.isSynchronous = false
        let manager = imageManager
        let target = CGSize(width: size, height: size)
        return await withCheckedContinuation { cont in
            let once = Once()
            let best = ImageBox()
            let id = manager.requestImage(for: a, targetSize: target, contentMode: .aspectFit, options: o) { image, info in
                if let image { best.set(image) }
                // A low-resolution version may come first; wait for the final one.
                if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                guard once.claim() else { return }
                cont.resume(returning: best.get())
            }
            // If only a low-resolution version ever arrives, use what we have.
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                guard once.claim() else { return }
                manager.cancelImageRequest(id)
                cont.resume(returning: best.get())
            }
        }
    }

    private static func pixels(_ image: UIImage) -> CGFloat {
        max(image.size.width, image.size.height) * image.scale
    }

    /// Shows slow PhotoKit work in Xcode's console, to tell slow iCloud
    /// downloads apart from network problems.
    static func logIfSlow(_ what: String, since start: Date) {
        let seconds = Date().timeIntervalSince(start)
        if seconds > 3 { print("Gallerybeam: slow \(what): \(String(format: "%.1f", seconds)) s") }
    }

    func image(id: String, acceptsHEIC: Bool) async throws -> AssetPayload {
        let a = try asset(id)
        guard a.mediaType == .image else { throw LibraryError.notFound }
        let started = Date()
        let (data, uti) = try await imageLimiter.run { try await self.requestImageData(a) }
        Self.logIfSlow("original photo", since: started)
        let mime = UTType(uti)?.preferredMIMEType ?? "application/octet-stream"
        let isHEIC = uti == UTType.heic.identifier || uti == UTType.heif.identifier
        if !options.autoConvert || ImageConverter.browserSafe.contains(uti) || (isHEIC && acceptsHEIC) {
            return AssetPayload(body: .data(data), mime: mime)
        }
        // HEIC, RAW/DNG, TIFF…: convert so any browser can show it.
        guard let jpeg = ImageConverter.jpeg(from: data, quality: 0.9) else {
            return AssetPayload(body: .data(data), mime: mime)
        }
        return AssetPayload(body: .data(jpeg), mime: "image/jpeg")
    }

    func prepareVideo(id: String, compatible: Bool) async throws -> VideoPreparation {
        let a = try asset(id)
        guard a.mediaType == .video else { throw LibraryError.notFound }
        return try await videos.prepare(a, id: id, compatible: compatible && options.autoConvert)
    }

    func video(id: String, compatible: Bool) async throws -> AssetPayload {
        let a = try asset(id)
        guard a.mediaType == .video else { throw LibraryError.notFound }
        let url = try await videos.playableURL(a, id: id, compatible: compatible && options.autoConvert)
        // QuickTime files with H.264/HEVC are ISO media; browsers play them when labelled MP4.
        return AssetPayload(body: .file(url), mime: "video/mp4")
    }

    func original(id: String) async throws -> AssetPayload {
        let a = try asset(id)
        let i = info(for: a)
        if a.mediaType == .video {
            let url = try await videos.playableURL(a, id: id, compatible: false)
            return AssetPayload(body: .file(url), mime: i.mime, filename: i.name ?? "\(id).mov")
        }
        let (data, uti) = try await requestImageData(a)
        // An edited photo may have a different type than the original file name says.
        var name = i.name ?? id
        if let ext = UTType(uti)?.preferredFilenameExtension {
            name = (name as NSString).deletingPathExtension + "." + ext
        }
        return AssetPayload(body: .data(data), mime: UTType(uti)?.preferredMIMEType ?? i.mime, filename: name)
    }

    /// These items, newest first; ids that no longer exist are skipped.
    func items(ids: [String]) async throws -> [MediaItem] {
        let identifiers = ids.compactMap(MediaID.decode)
        guard !identifiers.isEmpty else { return [] }
        let o = fetchOptions(type: nil)
        let fetch = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: o)
        return fetch.objects(at: IndexSet(integersIn: 0..<fetch.count)).map(item)
    }

    // MARK: PhotoKit requests

    private func requestImage(_ a: PHAsset, size: Int) async throws -> UIImage {
        let o = PHImageRequestOptions()
        o.deliveryMode = .highQualityFormat
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = true
        o.isSynchronous = false
        let target = CGSize(width: size, height: size)
        let manager = imageManager
        return try await withCheckedThrowingContinuation { cont in
            let once = Once()
            let id = manager.requestImage(for: a, targetSize: target, contentMode: .aspectFit, options: o) { image, info in
                if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                guard once.claim() else { return }
                if let image {
                    cont.resume(returning: image)
                } else {
                    let why = (info?[PHImageErrorKey] as? Error)?.localizedDescription ?? "no image"
                    cont.resume(throwing: LibraryError.unavailable(why))
                }
            }
            // Never leave a browser waiting forever on a stalled iCloud download.
            DispatchQueue.global().asyncAfter(deadline: .now() + Self.thumbnailTimeout) {
                guard once.claim() else { return }
                manager.cancelImageRequest(id)
                cont.resume(throwing: LibraryError.unavailable("thumbnail timed out"))
            }
        }
    }

    /// Seconds before a thumbnail or full-size request gives up (the browser can retry).
    static let thumbnailTimeout: TimeInterval = 30
    static let imageTimeout: TimeInterval = 90

    /// Current version of the photo (with edits), downloading from iCloud if needed.
    private func requestImageData(_ a: PHAsset) async throws -> (Data, String) {
        let o = PHImageRequestOptions()
        o.version = .current
        o.deliveryMode = .highQualityFormat
        o.isNetworkAccessAllowed = true
        o.isSynchronous = false
        let manager = imageManager
        return try await withCheckedThrowingContinuation { cont in
            let once = Once()
            let id = manager.requestImageDataAndOrientation(for: a, options: o) { data, uti, _, info in
                guard once.claim() else { return }
                if let data {
                    cont.resume(returning: (data, uti ?? UTType.jpeg.identifier))
                } else {
                    let why = (info?[PHImageErrorKey] as? Error)?.localizedDescription ?? "photo unavailable"
                    cont.resume(throwing: LibraryError.unavailable(why))
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + Self.imageTimeout) {
                guard once.claim() else { return }
                manager.cancelImageRequest(id)
                cont.resume(throwing: LibraryError.unavailable("timed out downloading the photo from iCloud"))
            }
        }
    }
}

/// The latest image PhotoKit delivered, shared between callbacks.
final class ImageBox: @unchecked Sendable {
    private let lock = NSLock()
    private var image: UIImage?
    func set(_ i: UIImage) { lock.locked { image = i } }
    func get() -> UIImage? { lock.locked { image } }
}

/// Makes sure a continuation is resumed only once, whatever PhotoKit does.
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.locked {
            if done { return false }
            done = true
            return true
        }
    }
}

/// Limits how many expensive operations run at once (thumbnail rendering
/// for several viewers scrolling quickly would otherwise spike memory).
///
/// Waiting work is served newest first: after fast scrolling, what's on
/// screen now (and the photo just opened) goes ahead of requests for tiles
/// that have already scrolled away. Work whose browser has already given up
/// (the task was cancelled) is skipped.
actor AsyncLimiter {
    private let limit: Int
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { self.limit = limit }

    func run<T: Sendable>(_ work: @Sendable () async throws -> T) async throws -> T {
        await acquire()
        defer { release() }
        try Task.checkCancellation()
        return try await work()
    }

    private func acquire() async {
        if running < limit {
            running += 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        if waiters.isEmpty {
            running -= 1
        } else {
            waiters.removeLast().resume() // newest first
        }
    }
}
