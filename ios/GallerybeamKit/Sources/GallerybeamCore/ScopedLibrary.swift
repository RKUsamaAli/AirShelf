import Foundation

/// A view of a library limited to a fixed set of items, for connections that
/// share a selection. Anything outside the set is reported as not found, so a
/// guest can't reach other photos even by guessing URLs. There are no albums:
/// the selection is one flat list, newest first.
public struct ScopedLibrary: MediaLibrary {
    public let base: MediaLibrary
    public let ids: Set<String>

    public init(base: MediaLibrary, ids: Set<String>) {
        self.base = base
        self.ids = ids
    }

    public var deviceName: String { base.deviceName }
    public var platform: String { base.platform }

    private func all() async throws -> [MediaItem] {
        try await base.items(ids: Array(ids))
    }

    private func check(_ id: String) throws {
        guard ids.contains(id) else { throw LibraryError.notFound }
    }

    public func counts() async throws -> LibraryCounts {
        let list = try await all()
        let videos = list.filter { $0.type == .video }.count
        return LibraryCounts(images: list.count - videos, videos: videos)
    }

    public func media(type: MediaKind?, offset: Int, limit: Int) async throws -> MediaSlice {
        let list = try await all().filter { type == nil || $0.type == type }
        let start = min(offset, list.count)
        let end = min(start + limit, list.count)
        return MediaSlice(items: Array(list[start..<end]), total: list.count)
    }

    public func folders(parent: String?) async throws -> FolderListing {
        guard parent == nil else { throw LibraryError.notFound }
        return FolderListing(folders: [], path: [])
    }

    public func albumMedia(id: String, type: MediaKind?, offset: Int, limit: Int) async throws -> MediaSlice {
        throw LibraryError.notFound
    }

    public func thumbnail(id: String, size: Int) async throws -> AssetPayload {
        try check(id)
        return try await base.thumbnail(id: id, size: size)
    }

    public func image(id: String, acceptsHEIC: Bool) async throws -> AssetPayload {
        try check(id)
        return try await base.image(id: id, acceptsHEIC: acceptsHEIC)
    }

    public func prepareVideo(id: String, compatible: Bool) async throws -> VideoPreparation {
        try check(id)
        return try await base.prepareVideo(id: id, compatible: compatible)
    }

    public func video(id: String, compatible: Bool) async throws -> AssetPayload {
        try check(id)
        return try await base.video(id: id, compatible: compatible)
    }

    public func original(id: String) async throws -> AssetPayload {
        try check(id)
        return try await base.original(id: id)
    }

    public func items(ids requested: [String]) async throws -> [MediaItem] {
        try await base.items(ids: requested.filter { ids.contains($0) })
    }
}
