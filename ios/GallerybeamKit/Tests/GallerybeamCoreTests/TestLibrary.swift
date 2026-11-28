import Foundation
import GallerybeamCore

/// In-memory library used by the service tests.
final class TestLibrary: MediaLibrary, @unchecked Sendable {
    let deviceName = "Test iPhone"
    let platform = "ios"
    var items: [MediaItem]
    let videoFile: URL
    var videoReady = true

    init(imageCount: Int = 250, videoCount: Int = 3) throws {
        var list: [MediaItem] = []
        for i in 0..<(imageCount + videoCount) {
            let isVideo = i < videoCount
            list.append(MediaItem(id: "m\(i)", type: isVideo ? .video : .image, width: 400, height: 300,
                                  duration: isVideo ? 10 : nil, size: nil, createdAt: Int64(10_000 - i),
                                  mime: isVideo ? "video/mp4" : (i % 2 == 0 ? "image/heic" : "image/jpeg"),
                                  version: "v\(i)", name: "f\(i)"))
        }
        items = list
        videoFile = FileManager.default.temporaryDirectory.appendingPathComponent("gallerybeam-test-\(UUID().uuidString).bin")
        try Data((0..<10_000).map { UInt8($0 % 251) }).write(to: videoFile)
    }

    deinit { try? FileManager.default.removeItem(at: videoFile) }

    func find(_ id: String) throws -> MediaItem {
        guard let i = items.first(where: { $0.id == id }) else { throw LibraryError.notFound }
        return i
    }

    func counts() async throws -> LibraryCounts {
        LibraryCounts(images: items.filter { $0.type == .image }.count, videos: items.filter { $0.type == .video }.count)
    }

    func media(type: MediaKind?, offset: Int, limit: Int) async throws -> MediaSlice {
        let f = items.filter { type == nil || $0.type == type }
        let s = min(offset, f.count), e = min(s + limit, f.count)
        return MediaSlice(items: Array(f[s..<e]), total: f.count)
    }

    func folders(parent: String?) async throws -> FolderListing {
        if parent == nil {
            return FolderListing(folders: [FolderEntry(id: "fold", name: "Trips", kind: .folder, count: 1),
                                           FolderEntry(id: "alb", name: "All", kind: .album, count: items.count)], path: [])
        }
        guard parent == "fold" else { throw LibraryError.notFound }
        return FolderListing(folders: [FolderEntry(id: "alb", name: "All", kind: .album, count: items.count)],
                             path: [Crumb(id: "fold", name: "Trips")])
    }

    func albumMedia(id: String, type: MediaKind?, offset: Int, limit: Int) async throws -> MediaSlice {
        guard id == "alb" else { throw LibraryError.notFound }
        var s = try await media(type: type, offset: offset, limit: limit)
        s.folder = Crumb(id: "alb", name: "All")
        s.path = [Crumb(id: "fold", name: "Trips"), Crumb(id: "alb", name: "All")]
        return s
    }

    var thumbCalls = 0
    func thumbnail(id: String, size: Int) async throws -> AssetPayload {
        _ = try find(id)
        thumbCalls += 1
        return AssetPayload(body: .data(Data("thumb-\(id)-\(size)".utf8)), mime: "image/jpeg")
    }

    func image(id: String, acceptsHEIC: Bool) async throws -> AssetPayload {
        let item = try find(id)
        if item.mime == "image/heic" && !acceptsHEIC {
            return AssetPayload(body: .data(Data("jpeg".utf8)), mime: "image/jpeg")
        }
        return AssetPayload(body: .data(Data("orig".utf8)), mime: item.mime)
    }

    func prepareVideo(id: String, compatible: Bool) async throws -> VideoPreparation {
        _ = try find(id)
        return VideoPreparation(ready: videoReady || !compatible, progress: videoReady ? 1 : 0.5, converted: compatible)
    }

    func video(id: String, compatible: Bool) async throws -> AssetPayload {
        guard try find(id).type == .video else { throw LibraryError.notFound }
        if compatible && !videoReady { throw LibraryError.notReady(progress: 0.5) }
        return AssetPayload(body: .file(videoFile), mime: "video/mp4")
    }

    func items(ids: [String]) async throws -> [MediaItem] {
        let wanted = Set(ids)
        return items.filter { wanted.contains($0.id) }
    }

    func original(id: String) async throws -> AssetPayload {
        let item = try find(id)
        if item.type == .video { return AssetPayload(body: .file(videoFile), mime: "video/mp4", filename: "Clip é.mp4") }
        return AssetPayload(body: .data(Data("0123456789".utf8)), mime: item.mime, filename: "IMG \"1\".HEIC")
    }
}

/// A clock the tests can move.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var t = Date(timeIntervalSince1970: 1_000_000)
    var now: Date { lock.locked { t } }
    func advance(_ s: TimeInterval) { lock.locked { t = t.addingTimeInterval(s) } }
}
