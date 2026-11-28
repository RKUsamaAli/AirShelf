import Foundation
import Photos
@preconcurrency import AVFoundation
import UniformTypeIdentifiers
import GallerybeamCore

/// Gets a video ready to stream:
///
/// 1. Find a readable file. Local videos are read in place (no copy).
///    iCloud-only videos are downloaded into the temporary cache. Videos
///    PhotoKit only offers as a composition (slo-mo, some edits) are
///    exported to H.264 in the temporary cache.
/// 2. If the browser can't play HEVC, make an H.264 copy in the temporary
///    cache.
///
/// Long steps run in the background; `prepare` reports progress and the
/// web client polls it until `ready`.
final class VideoPreparer: @unchecked Sendable {
    private unowned let library: PhotoLibrary
    private let lock = NSLock()

    private struct Source {
        var url: URL
        var isHEVC: Bool
        /// Temp-cache key when the file lives in our cache (pinned while known).
        var cacheKey: String?
    }

    /// Keyed by "<id>.<version>".
    private var sources: [String: Source] = [:]
    /// Running jobs: key -> progress. "<key>" resolves, "<key>.h264" converts.
    private var jobs: [String: Double] = [:]
    private var failures: [String: String] = [:]
    private var exportSessions: [String: AVAssetExportSession] = [:]
    private var resourceRequests: [String: PHAssetResourceDataRequestID] = [:]

    init(library: PhotoLibrary) {
        self.library = library
    }

    func cancelAll() {
        let (sessions, requests) = lock.locked { () -> ([AVAssetExportSession], [PHAssetResourceDataRequestID]) in
            defer {
                exportSessions.removeAll()
                resourceRequests.removeAll()
                jobs.removeAll()
                sources.removeAll()
                failures.removeAll()
            }
            return (Array(exportSessions.values), Array(resourceRequests.values))
        }
        sessions.forEach { $0.cancelExport() }
        requests.forEach { PHAssetResourceManager.default().cancelDataRequest($0) }
    }

    // MARK: Public

    func prepare(_ asset: PHAsset, id: String, compatible: Bool) async throws -> VideoPreparation {
        let key = Self.key(id: id, asset: asset)
        if let failure = lock.locked({ failures.removeValue(forKey: key) }) {
            throw LibraryError.unavailable(failure)
        }
        if let p = lock.locked({ jobs[key] }) { return VideoPreparation(ready: false, progress: p, converted: false) }

        guard let source = try await source(for: asset, key: key) else {
            // Download or export started.
            return VideoPreparation(ready: false, progress: lock.locked { jobs[key] ?? 0 }, converted: false)
        }
        guard compatible && source.isHEVC else { return VideoPreparation(ready: true, progress: 1, converted: false) }

        let convertedKey = key + ".h264"
        if library.tempCache.lookup(convertedKey + ".mp4") != nil {
            return VideoPreparation(ready: true, progress: 1, converted: true)
        }
        if let failure = lock.locked({ failures.removeValue(forKey: convertedKey) }) {
            throw LibraryError.unavailable(failure)
        }
        if let p = lock.locked({ jobs[convertedKey] }) { return VideoPreparation(ready: false, progress: p, converted: true) }
        startExport(of: AVURLAsset(url: source.url), jobKey: convertedKey)
        return VideoPreparation(ready: false, progress: 0, converted: true)
    }

    /// The file to stream. Throws `.notReady` while a download or conversion runs.
    func playableURL(_ asset: PHAsset, id: String, compatible: Bool) async throws -> URL {
        let key = Self.key(id: id, asset: asset)
        guard let source = try await source(for: asset, key: key) else {
            throw LibraryError.notReady(progress: lock.locked { jobs[key] ?? 0 })
        }
        guard compatible && source.isHEVC else { return source.url }
        let convertedKey = key + ".h264"
        if let url = library.tempCache.lookup(convertedKey + ".mp4") { return url }
        if lock.locked({ jobs[convertedKey] }) == nil {
            startExport(of: AVURLAsset(url: source.url), jobKey: convertedKey)
        }
        throw LibraryError.notReady(progress: lock.locked { jobs[convertedKey] ?? 0 })
    }

    // MARK: Finding the file

    private static func key(id: String, asset: PHAsset) -> String { "\(id).\(PhotoLibrary.version(of: asset))" }

    /// Returns the source when it's ready now; otherwise starts the work and returns nil.
    private func source(for asset: PHAsset, key: String) async throws -> Source? {
        if let s = lock.locked({ sources[key] }) {
            // A cached copy may have been evicted.
            if s.cacheKey == nil || FileManager.default.fileExists(atPath: s.url.path) { return s }
            lock.locked { sources[key] = nil }
        }
        if lock.locked({ jobs[key] }) != nil { return nil }

        switch await requestLocal(asset) {
        case .file(let url):
            let s = Source(url: url, isHEVC: await Self.isHEVC(url), cacheKey: nil)
            lock.locked { sources[key] = s }
            return s
        case .composition(let av):
            // Slo-mo and similar: render once to H.264 in the temp cache.
            startExport(of: av, jobKey: key, becomesSource: true)
            return nil
        case .inCloud:
            startDownload(of: asset, key: key)
            return nil
        case .failed(let why):
            throw LibraryError.unavailable(why)
        }
    }

    private enum LocalResult {
        case file(URL)
        case composition(AVAsset)
        case inCloud
        case failed(String)
    }

    /// Asks PhotoKit for the video without network access.
    private func requestLocal(_ asset: PHAsset) async -> LocalResult {
        let o = PHVideoRequestOptions()
        o.version = .current
        o.deliveryMode = .highQualityFormat
        o.isNetworkAccessAllowed = false
        return await withCheckedContinuation { cont in
            let once = Once()
            PHImageManager.default().requestAVAsset(forVideo: asset, options: o) { av, _, info in
                guard once.claim() else { return }
                if let urlAsset = av as? AVURLAsset {
                    cont.resume(returning: .file(urlAsset.url))
                } else if let av {
                    cont.resume(returning: .composition(av))
                } else if (info?[PHImageResultIsInCloudKey] as? Bool) == true {
                    cont.resume(returning: .inCloud)
                } else {
                    let why = (info?[PHImageErrorKey] as? Error)?.localizedDescription ?? "video unavailable"
                    cont.resume(returning: .failed(why))
                }
            }
        }
    }

    static func isHEVC(_ url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let descriptions = try? await track.load(.formatDescriptions) else { return false }
        let dolbyVision: FourCharCode = 0x6476_6831 // 'dvh1'
        let dolbyVision2: FourCharCode = 0x6476_6865 // 'dvhe'
        return descriptions.contains { d in
            let t = CMFormatDescriptionGetMediaSubType(d)
            return t == kCMVideoCodecType_HEVC || t == kCMVideoCodecType_HEVCWithAlpha || t == dolbyVision || t == dolbyVision2
        }
    }

    // MARK: iCloud download

    private func startDownload(of asset: PHAsset, key: String) {
        let resources = PHAssetResource.assetResources(for: asset)
        // Prefer the edited rendition when there is one.
        guard let resource = resources.first(where: { $0.type == .fullSizeVideo }) ?? resources.first(where: { $0.type == .video }) else {
            lock.locked { failures[key] = "This video has no downloadable file." }
            return
        }
        let ext = UTType(resource.uniformTypeIdentifier)?.preferredFilenameExtension ?? "mov"
        let cacheKey = "icloud-\(key).\(ext)"
        if let url = library.tempCache.lookup(cacheKey) {
            Task { await self.finishSource(key: key, url: url, cacheKey: cacheKey) }
            return
        }
        let out = library.tempCache.url(for: cacheKey)
        try? FileManager.default.removeItem(at: out)
        guard FileManager.default.createFile(atPath: out.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: out) else {
            lock.locked { failures[key] = "Couldn't create a temporary file." }
            return
        }
        lock.locked { jobs[key] = 0 }

        let o = PHAssetResourceRequestOptions()
        o.isNetworkAccessAllowed = true
        o.progressHandler = { [weak self] p in
            self?.lock.locked { if self?.jobs[key] != nil { self?.jobs[key] = p * 0.99 } }
        }
        let writeError = ErrorBox()
        let requestID = PHAssetResourceManager.default().requestData(for: resource, options: o, dataReceivedHandler: { chunk in
            // Written straight to disk, a chunk at a time.
            do { try handle.write(contentsOf: chunk) } catch { writeError.set(error) }
        }, completionHandler: { [weak self] error in
            try? handle.close()
            guard let self else { return }
            self.lock.locked { self.resourceRequests[key] = nil }
            if let error = error ?? writeError.get() {
                try? FileManager.default.removeItem(at: out)
                self.lock.locked {
                    self.jobs[key] = nil
                    self.failures[key] = "Couldn't download the video from iCloud: \(error.localizedDescription)"
                }
                return
            }
            self.library.tempCache.register(key: cacheKey)
            Task { await self.finishSource(key: key, url: out, cacheKey: cacheKey) }
        })
        lock.locked { resourceRequests[key] = requestID }
    }

    private func finishSource(key: String, url: URL, cacheKey: String) async {
        let hevc = await Self.isHEVC(url)
        library.tempCache.pin(cacheKey)
        lock.locked {
            sources[key] = Source(url: url, isHEVC: hevc, cacheKey: cacheKey)
            jobs[key] = nil
        }
    }

    // MARK: H.264 export

    /// Exports `asset` to H.264 MP4 in the temp cache under `jobKey + ".mp4"`.
    /// With `becomesSource`, the result is also recorded as the playable source.
    private func startExport(of asset: AVAsset, jobKey: String, becomesSource: Bool = false) {
        let started: Bool = lock.locked {
            if jobs[jobKey] != nil { return false }
            jobs[jobKey] = 0
            return true
        }
        guard started else { return }

        let cacheKey = jobKey + ".mp4"
        let out = library.tempCache.url(for: cacheKey)
        try? FileManager.default.removeItem(at: out)

        Task {
            // Non-HEVC presets encode H.264. Prefer 1080p; fall back for odd sources.
            let compatible = await Self.compatiblePresets(for: asset)
            let preset = [AVAssetExportPreset1920x1080, AVAssetExportPreset1280x720, AVAssetExportPresetMediumQuality]
                .first { compatible.contains($0) }
            guard let preset, let session = AVAssetExportSession(asset: asset, presetName: preset) else {
                self.fail(jobKey, "This video can't be converted on this iPhone.")
                return
            }
            session.outputURL = out
            session.outputFileType = .mp4
            session.shouldOptimizeForNetworkUse = true // moov atom first, so playback can start at once
            self.lock.locked { self.exportSessions[jobKey] = session }

            let poll = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    let p = Double(session.progress)
                    self.lock.locked { if self.jobs[jobKey] != nil { self.jobs[jobKey] = min(p, 0.99) } }
                }
            }
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                session.exportAsynchronously { cont.resume() }
            }
            poll.cancel()
            self.lock.locked { self.exportSessions[jobKey] = nil }

            guard session.status == .completed else {
                try? FileManager.default.removeItem(at: out)
                if session.status != .cancelled {
                    self.fail(jobKey, "Converting the video failed: \(session.error?.localizedDescription ?? "unknown error")")
                }
                return
            }
            self.library.tempCache.register(key: cacheKey)
            self.lock.locked {
                if becomesSource {
                    self.sources[jobKey] = Source(url: out, isHEVC: false, cacheKey: cacheKey)
                }
                self.jobs[jobKey] = nil
            }
            if becomesSource { self.library.tempCache.pin(cacheKey) }
        }
    }

    private static func compatiblePresets(for asset: AVAsset) async -> [String] {
        await withCheckedContinuation { cont in
            AVAssetExportSession.determineCompatibility(ofExportPreset: AVAssetExportPreset1920x1080, with: asset,
                                                        outputFileType: .mp4) { ok1080 in
                AVAssetExportSession.determineCompatibility(ofExportPreset: AVAssetExportPreset1280x720, with: asset,
                                                            outputFileType: .mp4) { ok720 in
                    var list: [String] = []
                    if ok1080 { list.append(AVAssetExportPreset1920x1080) }
                    if ok720 { list.append(AVAssetExportPreset1280x720) }
                    list.append(AVAssetExportPresetMediumQuality)
                    cont.resume(returning: list)
                }
            }
        }
    }

    private func fail(_ jobKey: String, _ why: String) {
        lock.locked {
            jobs[jobKey] = nil
            failures[jobKey] = why
        }
    }
}

private final class ErrorBox: @unchecked Sendable {
    private let lock = NSLock()
    private var error: Error?
    func set(_ e: Error) { lock.locked { if error == nil { error = e } } }
    func get() -> Error? { lock.locked { error } }
}
