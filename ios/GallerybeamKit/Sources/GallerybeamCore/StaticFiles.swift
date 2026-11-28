import Foundation

/// Serves the bundled web client from a directory (`index.html` + `assets/`).
public struct StaticFiles: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root.standardizedFileURL
    }

    /// Returns nil when the path is not a file inside `root`.
    public func response(for path: String) -> CoreResponse? {
        var rel = path
        if rel == "/" || rel.isEmpty { rel = "/index.html" }
        let decoded = rel.removingPercentEncoding ?? rel
        // Reject traversal outright rather than trusting standardization.
        if decoded.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }) { return nil }
        let url = root.appendingPathComponent(String(decoded.dropFirst())).standardizedFileURL
        guard url.path.hasPrefix(root.path + "/") else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue,
              let data = try? Data(contentsOf: url) else { return nil }
        let immutable = decoded.hasPrefix("/assets/")
        return CoreResponse(status: 200, headers: [
            ("Content-Type", MimeType.forExtension(url.pathExtension)),
            ("Cache-Control", immutable ? "public, max-age=31536000, immutable" : "no-cache"),
            ("X-Content-Type-Options", "nosniff"),
        ], body: .data(data))
    }
}

public enum MimeType {
    public static func forExtension(_ ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json", "webmanifest": return "application/json; charset=utf-8"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "heic": return "image/heic"
        case "heif": return "image/heif"
        case "ico": return "image/x-icon"
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        case "webm": return "video/webm"
        case "woff2": return "font/woff2"
        case "txt": return "text/plain; charset=utf-8"
        default: return "application/octet-stream"
        }
    }

    public static func kind(forExtension ext: String) -> MediaKind? {
        switch ext.lowercased() {
        case "jpg", "jpeg", "png", "gif", "webp", "heic", "heif": return .image
        case "mp4", "m4v", "mov", "webm": return .video
        default: return nil
        }
    }
}
