import Foundation

/// Runs command-line tools (ffmpeg, ffprobe, ImageMagick) for the dev server.
/// The iOS app never uses this: it has PhotoKit, ImageIO and AVFoundation.
enum Tools {
    static func find(_ name: String) -> String? {
        let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/usr/local/bin:/opt/homebrew/bin")
            .split(separator: ":").map(String.init) + ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
        for dir in paths {
            let p = dir + "/" + name
            if FileManager.default.isExecutableFile(atPath: p) { return p }
        }
        return nil
    }

    static let ffmpeg = find("ffmpeg")
    static let ffprobe = find("ffprobe")
    static let magick = find("magick") ?? find("convert")

    /// Runs a tool and returns stdout, or nil when it fails.
    @discardableResult
    static func run(_ tool: String, _ args: [String], stderrLine: ((String) -> Void)? = nil) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let out = Pipe()
        let err = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let errReader = Thread {
            var buffer = Data()
            while true {
                let chunk = err.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let nl = buffer.firstIndex(where: { $0 == 10 || $0 == 13 }) {
                    let line = String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self)
                    buffer.removeSubrange(buffer.startIndex...nl)
                    if !line.isEmpty { stderrLine?(line) }
                }
            }
        }
        errReader.start()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? data : nil
    }

    struct VideoInfo {
        var codec: String
        var width: Int
        var height: Int
        var duration: Double
    }

    static func probeVideo(_ url: URL) -> VideoInfo? {
        guard let ffprobe else { return nil }
        guard let data = run(ffprobe, ["-v", "error", "-select_streams", "v:0",
                                       "-show_entries", "stream=codec_name,width,height:format=duration",
                                       "-of", "json", url.path]),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let stream = (obj["streams"] as? [[String: Any]])?.first ?? [:]
        let format = obj["format"] as? [String: Any] ?? [:]
        return VideoInfo(codec: stream["codec_name"] as? String ?? "?",
                         width: stream["width"] as? Int ?? 0,
                         height: stream["height"] as? Int ?? 0,
                         duration: Double(format["duration"] as? String ?? "") ?? 0)
    }

    static func probeImageSize(_ url: URL) -> (Int, Int)? {
        guard let ffprobe else { return nil }
        guard let data = run(ffprobe, ["-v", "error", "-select_streams", "v:0", "-show_entries",
                                       "stream=width,height", "-of", "csv=p=0", url.path]),
              let line = String(data: data, encoding: .utf8)?.split(separator: "\n").first else { return nil }
        let parts = line.split(separator: ",").compactMap { Int($0) }
        return parts.count >= 2 ? (parts[0], parts[1]) : nil
    }

    /// JPEG thumbnail with the longer side `size`, from an image or a video frame.
    static func thumbnail(of url: URL, size: Int, isVideo: Bool, to out: URL) -> Bool {
        if let ffmpeg {
            var args = ["-v", "error", "-y"]
            if isVideo { args += ["-ss", "0.5"] }
            args += ["-i", url.path, "-frames:v", "1",
                     "-vf", "scale='if(gt(iw,ih),\(size),-2)':'if(gt(iw,ih),-2,\(size))'",
                     "-q:v", "5", "-f", "image2", "-c:v", "mjpeg", out.path]
            if run(ffmpeg, args) != nil, FileManager.default.fileExists(atPath: out.path) { return true }
            if isVideo {
                // Very short clips: take the first frame.
                args = ["-v", "error", "-y", "-i", url.path, "-frames:v", "1",
                        "-vf", "scale='if(gt(iw,ih),\(size),-2)':'if(gt(iw,ih),-2,\(size))'",
                        "-q:v", "5", "-f", "image2", "-c:v", "mjpeg", out.path]
                if run(ffmpeg, args) != nil { return true }
            }
        }
        if !isVideo, let magick {
            return run(magick, [url.path + "[0]", "-auto-orient", "-thumbnail", "\(size)x\(size)", "-quality", "80",
                                "jpg:" + out.path]) != nil
        }
        return false
    }

    static func toJPEG(_ url: URL, to out: URL) -> Bool {
        if let magick, run(magick, [url.path + "[0]", "-auto-orient", "-quality", "90", "jpg:" + out.path]) != nil {
            return true
        }
        if let ffmpeg {
            return run(ffmpeg, ["-v", "error", "-y", "-i", url.path, "-frames:v", "1", "-q:v", "2",
                                "-f", "image2", "-c:v", "mjpeg", out.path]) != nil
        }
        return false
    }

    /// Converts to H.264/AAC MP4, reporting progress 0...1.
    static func transcodeH264(_ url: URL, duration: Double, to out: URL, progress: @escaping (Double) -> Void) -> Bool {
        guard let ffmpeg else { return false }
        let ok = run(ffmpeg, ["-v", "error", "-y", "-i", url.path, "-c:v", "libx264", "-preset", "veryfast",
                              "-crf", "23", "-pix_fmt", "yuv420p", "-c:a", "aac", "-movflags", "+faststart",
                              "-progress", "pipe:2", "-nostats", out.path]) { line in
            if line.hasPrefix("out_time_us="), duration > 0, let us = Double(line.dropFirst("out_time_us=".count)) {
                progress(min(max(us / 1_000_000 / duration, 0), 0.99))
            }
        } != nil
        return ok
    }
}
