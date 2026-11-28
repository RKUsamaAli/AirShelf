import Foundation

/// Image or video. Matches the `type` field of the API.
public enum MediaKind: String, Codable, Sendable, CaseIterable {
    case image
    case video
}

/// One photo or video as the web client sees it (see docs/API.md).
public struct MediaItem: Codable, Sendable, Equatable {
    public var id: String
    public var type: MediaKind
    public var width: Int
    public var height: Int
    /// Seconds, videos only.
    public var duration: Double?
    /// Bytes, when known cheaply.
    public var size: Int64?
    /// Epoch milliseconds.
    public var createdAt: Int64
    /// MIME type of the original file.
    public var mime: String
    /// Last modified time in epoch milliseconds, as a string. Busts caches on edit.
    public var version: String
    public var name: String?

    public init(id: String, type: MediaKind, width: Int, height: Int, duration: Double? = nil,
                size: Int64? = nil, createdAt: Int64, mime: String, version: String, name: String? = nil) {
        self.id = id
        self.type = type
        self.width = width
        self.height = height
        self.duration = duration
        self.size = size
        self.createdAt = createdAt
        self.mime = mime
        self.version = version
        self.name = name
    }

    // Encode nil optionals as explicit nulls so the JSON shape is stable.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(type, forKey: .type)
        try c.encode(width, forKey: .width)
        try c.encode(height, forKey: .height)
        try c.encode(duration, forKey: .duration)
        try c.encode(size, forKey: .size)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(mime, forKey: .mime)
        try c.encode(version, forKey: .version)
        try c.encode(name, forKey: .name)
    }
}

public enum FolderKind: String, Codable, Sendable {
    /// Holds more folders and albums.
    case folder
    /// Holds media.
    case album
}

public struct FolderEntry: Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var kind: FolderKind
    public var count: Int
    public var coverId: String?
    public var coverVersion: String?

    public init(id: String, name: String, kind: FolderKind, count: Int,
                coverId: String? = nil, coverVersion: String? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.count = count
        self.coverId = coverId
        self.coverVersion = coverVersion
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(kind, forKey: .kind)
        try c.encode(count, forKey: .count)
        try c.encode(coverId, forKey: .coverId)
        try c.encode(coverVersion, forKey: .coverVersion)
    }
}

/// One breadcrumb step.
public struct Crumb: Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct FolderListing: Sendable, Equatable {
    public var folders: [FolderEntry]
    /// Ancestors from the root down to and including the listed folder.
    public var path: [Crumb]
    public init(folders: [FolderEntry], path: [Crumb]) {
        self.folders = folders
        self.path = path
    }
}

/// A slice of a media list. The library returns `items` for the requested
/// offset/limit plus the total count; the service builds the cursor.
public struct MediaSlice: Sendable, Equatable {
    public var items: [MediaItem]
    public var total: Int
    /// Set for album listings.
    public var folder: Crumb?
    public var path: [Crumb]
    public init(items: [MediaItem], total: Int, folder: Crumb? = nil, path: [Crumb] = []) {
        self.items = items
        self.total = total
        self.folder = folder
        self.path = path
    }
}

public struct LibraryCounts: Sendable, Equatable {
    public var images: Int
    public var videos: Int
    public init(images: Int, videos: Int) {
        self.images = images
        self.videos = videos
    }
}

/// Bytes to send for a thumbnail, image, video or download.
public enum AssetBody: Sendable {
    /// Small payloads (thumbnails, images): sent from one buffer, then released.
    case data(Data)
    /// Large payloads (videos, downloads): streamed from disk in chunks, with Range support.
    case file(URL)
}

public struct AssetPayload: Sendable {
    public var body: AssetBody
    public var mime: String
    /// Suggested file name for downloads.
    public var filename: String?

    public init(body: AssetBody, mime: String, filename: String? = nil) {
        self.body = body
        self.mime = mime
        self.filename = filename
    }
}

/// State of a video before playback (see `POST /api/video/{id}/prepare`).
public struct VideoPreparation: Codable, Sendable, Equatable {
    public var ready: Bool
    /// 0...1
    public var progress: Double
    /// True when an H.264 copy is being or was made.
    public var converted: Bool
    public init(ready: Bool, progress: Double, converted: Bool) {
        self.ready = ready
        self.progress = progress
        self.converted = converted
    }
}

public enum LibraryError: Error, Equatable, Sendable {
    case notFound
    /// A video conversion or iCloud download is still running.
    case notReady(progress: Double)
    /// The asset cannot be read right now (iCloud failed, access revoked…).
    case unavailable(String)
}
