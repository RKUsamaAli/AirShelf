import Foundation
@preconcurrency import AVFoundation
import Photos
import UIKit

/// Turns photos (and optional music) into a 1080p video, so a slideshow can
/// play on a TV over AirPlay like any video: it keeps playing with the phone
/// locked, and the TV remote and lock screen can pause it.
enum SlideshowMaker {
    struct Options {
        var secondsPerPhoto: Int = 5
        /// An audio file (copied into the app by the file picker).
        var music: URL?
    }

    enum Failure: LocalizedError {
        case noPhotos
        case writer(String)

        var errorDescription: String? {
            switch self {
            case .noPhotos: return "Choose at least one photo for the slideshow."
            case .writer(let why): return "Couldn't make the slideshow. \(why)"
            }
        }
    }

    static let size = CGSize(width: 1920, height: 1080)
    /// Cross-fade between photos.
    private static let fade = 0.6
    private static let fadeSteps = 8

    /// Builds the slideshow, reporting progress 0...1. Photos are in the order given.
    static func make(_ assets: [PHAsset], options: Options, progress: @escaping (Double) -> Void) async throws -> URL {
        let photos = assets.filter { $0.mediaType == .image }
        guard !photos.isEmpty else { throw Failure.noPhotos }

        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("slideshows", isDirectory: true)
        // Only the latest slideshow is kept.
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let silent = dir.appendingPathComponent("pictures.mov")
        let final = dir.appendingPathComponent("Slideshow.mov")

        let duration = try await writeVideo(photos, to: silent, seconds: Double(options.secondsPerPhoto)) { p in
            progress(options.music == nil ? p : p * 0.85)
        }
        guard let music = options.music else {
            progress(1)
            return silent
        }
        try await addMusic(music, to: silent, duration: duration, output: final)
        try? FileManager.default.removeItem(at: silent)
        progress(1)
        return final
    }

    // MARK: Pictures

    private static func writeVideo(_ photos: [PHAsset], to url: URL, seconds: Double,
                                   progress: (Double) -> Void) async throws -> CMTime {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 10_000_000],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ])
        guard writer.canAdd(input) else { throw Failure.writer("The video format isn't supported.") }
        writer.add(input)
        guard writer.startWriting() else { throw Failure.writer(writer.error?.localizedDescription ?? "") }
        writer.startSession(atSourceTime: .zero)

        func append(_ images: [(UIImage, CGFloat)], at t: Double) async throws {
            while !input.isReadyForMoreMediaData {
                try Task.checkCancellation()
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            guard let buffer = render(images, pool: adaptor.pixelBufferPool) else {
                throw Failure.writer("Not enough memory.")
            }
            if !adaptor.append(buffer, withPresentationTime: CMTime(seconds: t, preferredTimescale: 600)) {
                throw Failure.writer(writer.error?.localizedDescription ?? "")
            }
        }

        var previous: UIImage?
        do {
            for (i, asset) in photos.enumerated() {
                try Task.checkCancellation()
                let start = Double(i) * seconds
                guard let image = await loadImage(asset) else { continue }
                if let previous {
                    for step in 0..<fadeSteps {
                        let a = CGFloat(step) / CGFloat(fadeSteps)
                        try await append([(previous, 1), (image, a)], at: start + fade * Double(step) / Double(fadeSteps))
                    }
                    try await append([(image, 1)], at: start + fade)
                } else {
                    try await append([(image, 1)], at: start)
                }
                // A frame every second keeps seeking and AirPlay smooth.
                var t = start + 1
                while t < start + seconds - 0.01 {
                    try await append([(image, 1)], at: t)
                    t += 1
                }
                previous = image
                progress(Double(i + 1) / Double(photos.count))
            }
        } catch {
            writer.cancelWriting()
            throw error
        }
        let end = CMTime(seconds: Double(photos.count) * seconds, preferredTimescale: 600)
        input.markAsFinished()
        writer.endSession(atSourceTime: end)
        await writer.finishWriting()
        guard writer.status == .completed else { throw Failure.writer(writer.error?.localizedDescription ?? "") }
        return end
    }

    private static func loadImage(_ asset: PHAsset) async -> UIImage? {
        let o = PHImageRequestOptions()
        o.deliveryMode = .highQualityFormat
        o.isNetworkAccessAllowed = true
        o.resizeMode = .exact
        return await withCheckedContinuation { cont in
            PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFit, options: o) { img, _ in
                cont.resume(returning: img)
            }
        }
    }

    /// Draws the photos (fitted, centred, on black) into one video frame.
    private static func render(_ images: [(UIImage, CGFloat)], pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        } else {
            CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, nil, &buffer)
        }
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer),
                                  width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        // UIKit draws top-down and honours the photo's orientation.
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(ctx)
        for (image, alpha) in images where alpha > 0 {
            image.draw(in: fit(image.size), blendMode: .normal, alpha: alpha)
        }
        UIGraphicsPopContext()
        return buffer
    }

    private static func fit(_ s: CGSize) -> CGRect {
        guard s.width > 0, s.height > 0 else { return CGRect(origin: .zero, size: size) }
        let k = min(size.width / s.width, size.height / s.height)
        let w = s.width * k, h = s.height * k
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    // MARK: Music

    /// Loops the music to the slideshow's length and fades it out at the end.
    private static func addMusic(_ music: URL, to video: URL, duration: CMTime, output: URL) async throws {
        let videoAsset = AVURLAsset(url: video)
        let audioAsset = AVURLAsset(url: music)
        let comp = AVMutableComposition()
        guard let vSource = try await videoAsset.loadTracks(withMediaType: .video).first,
              let vTrack = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw Failure.writer("The pictures couldn't be read back.") }
        try vTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: vSource, at: .zero)

        guard let aSource = try await audioAsset.loadTracks(withMediaType: .audio).first else {
            throw Failure.writer("That music file has no sound Gallerybeam can play. Choose another, or no music.")
        }
        let songLength = try await audioAsset.load(.duration)
        guard songLength.seconds > 0.5,
              let aTrack = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw Failure.writer("That music file is too short.") }
        var at = CMTime.zero
        while at < duration {
            let piece = CMTimeMinimum(songLength, duration - at)
            try aTrack.insertTimeRange(CMTimeRange(start: .zero, duration: piece), of: aSource, at: at)
            at = at + piece
        }

        let params = AVMutableAudioMixInputParameters(track: aTrack)
        let fadeLength = CMTime(seconds: min(3, duration.seconds / 4), preferredTimescale: 600)
        params.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0,
                             timeRange: CMTimeRange(start: duration - fadeLength, duration: fadeLength))
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]

        guard let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPreset1920x1080) else {
            throw Failure.writer("This iPhone can't export video.")
        }
        export.outputURL = output
        export.outputFileType = .mov
        export.audioMix = mix
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            export.exportAsynchronously { cont.resume() }
        }
        guard export.status == .completed else {
            throw Failure.writer(export.error?.localizedDescription ?? "Exporting failed.")
        }
    }
}
