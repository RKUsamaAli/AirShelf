import Foundation

/// What the server needs from a photo library.
///
/// The iOS app implements this on top of PhotoKit (`PhotoLibrary`), and the
/// dev server implements it on top of a folder on disk (`FolderLibrary`) or
/// generated fake data (`SyntheticLibrary`). Implementations must be safe to
/// call from many requests at once.
public protocol MediaLibrary: Sendable {
    /// Display name of the device ("Usama's iPhone").
    var deviceName: String { get }
    /// "ios", "macos", "linux"…
    var platform: String { get }

    func counts() async throws -> LibraryCounts

    /// The whole library, newest first. `type == nil` means both kinds.
    func media(type: MediaKind?, offset: Int, limit: Int) async throws -> MediaSlice

    /// Folders and albums at one level. `parent == nil` is the root.
    func folders(parent: String?) async throws -> FolderListing

    /// Media of one album, newest first.
    func albumMedia(id: String, type: MediaKind?, offset: Int, limit: Int) async throws -> MediaSlice

    /// JPEG thumbnail whose longer side is `size` px.
    func thumbnail(id: String, size: Int) async throws -> AssetPayload

    /// Full image. When `acceptsHEIC` is false, HEIC must be converted to JPEG.
    func image(id: String, acceptsHEIC: Bool) async throws -> AssetPayload

    /// Starts any work needed before playback (iCloud download, H.264
    /// conversion when `compatible` is true) and reports progress.
    func prepareVideo(id: String, compatible: Bool) async throws -> VideoPreparation

    /// The video file to stream. Throws `.notReady` while `prepareVideo` work runs.
    func video(id: String, compatible: Bool) async throws -> AssetPayload

    /// The original file, for downloading.
    func original(id: String) async throws -> AssetPayload

    /// These items (API ids), newest first. Ids that no longer exist are skipped.
    func items(ids: [String]) async throws -> [MediaItem]
}
