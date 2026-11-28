import Foundation

/// The Gallerybeam HTTP API (docs/API.md), independent of any socket library.
///
/// One instance per sharing run. `handle(_:)` is safe to call concurrently.
public final class GallerybeamService: @unchecked Sendable {
    public let library: MediaLibrary
    public let auth: AuthManager
    public let staticFiles: StaticFiles?
    public let appVersion: String
    public let idleTimeoutMinutes: Int
    /// When set, requests from clients it refuses get 403 (e.g. cellular).
    public let clientFilter: ClientFilter?

    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private var _lastActivity: Date

    public static let defaultLimit = 100
    public static let maxLimit = 500
    public static let thumbSizes = [160, 300, 600, 1024]

    public init(library: MediaLibrary, auth: AuthManager = AuthManager(), staticFiles: StaticFiles?,
                appVersion: String = "1.0", idleTimeoutMinutes: Int = 30, clientFilter: ClientFilter? = nil,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.clientFilter = clientFilter
        self.library = library
        self.auth = auth
        self.staticFiles = staticFiles
        self.appVersion = appVersion
        self.idleTimeoutMinutes = idleTimeoutMinutes
        self.now = now
        self._lastActivity = now()
    }

    /// Time of the last real request (pings from an idle open tab don't count).
    public var lastActivity: Date {
        lock.lock(); defer { lock.unlock() }
        return _lastActivity
    }

    /// True once nobody has used the server for `idleTimeoutMinutes`. 0 disables.
    public var isIdle: Bool {
        guard idleTimeoutMinutes > 0 else { return false }
        return now().timeIntervalSince(lastActivity) >= Double(idleTimeoutMinutes) * 60
    }

    private func touch() {
        lock.lock(); _lastActivity = now(); lock.unlock()
    }

    // MARK: Entry point

    public func handle(_ request: CoreRequest) async -> CoreResponse {
        var response = await route(request)
        response.setHeader("X-Content-Type-Options", "nosniff")
        response.setHeader("Referrer-Policy", "no-referrer")
        if request.method == "HEAD" {
            response.setHeader("Content-Length", String(response.bodyLength))
            response.body = .empty
        }
        return response
    }

    private func route(_ req: CoreRequest) async -> CoreResponse {
        if let clientFilter, !clientFilter.allows(req.remoteIP) { return .error(403, "forbidden_network") }
        let parts = req.path.split(separator: "/").map(String.init)
        let isRead = req.method == "GET" || req.method == "HEAD"

        // Public routes.
        if parts.first != "api" && !["thumb", "image", "video", "download"].contains(parts.first ?? "") {
            guard isRead else { return .error(405, "method_not_allowed") }
            if let r = staticFiles?.response(for: req.path) { return r }
            if parts.isEmpty { return CoreResponse(status: 200, headers: [("Content-Type", "text/plain; charset=utf-8")],
                                                   body: .data(Data("Gallerybeam is running. The web client is not bundled.".utf8))) }
            return .error(404, "not_found")
        }
        if parts == ["api", "ping"] { return .json(JSONValue.object(["ok": .bool(true)])) }
        if parts == ["api", "auth"] {
            guard req.method == "POST" else { return .error(405, "method_not_allowed") }
            return signIn(req)
        }

        // Everything else needs auth.
        let session: String?
        let share: ShareGrant
        switch auth.access(for: req) {
        case .blocked: return .error(403, "blocked")
        case .off: return .error(403, "share_off")
        case .denied: return .error(401, "unauthorized")
        case .token(let s): session = nil; share = s
        case .session(let sid, let s): session = sid; share = s
        }
        touch()

        let response: CoreResponse
        do {
            response = try await authorizedRoute(req, parts: parts, isRead: isRead, share: share)
        } catch let e as LibraryError {
            response = Self.map(e)
        } catch {
            response = .error(500, "server_error")
        }
        if let session { auth.record(session: session, bytes: response.bodyLength) }
        return response
    }

    private func authorizedRoute(_ req: CoreRequest, parts: [String], isRead: Bool,
                                 share: ShareGrant) async throws -> CoreResponse {
        // Everything below sees only what this connection may see.
        let library: MediaLibrary
        switch share.scope {
        case .all: library = self.library
        case .items(let ids): library = ScopedLibrary(base: self.library, ids: ids)
        }
        switch (parts.count, parts.first) {
        case (2, "api") where parts[1] == "info":
            guard isRead else { return .error(405, "method_not_allowed") }
            let c = try await library.counts()
            return .json(JSONValue.object([
                "name": .string(library.deviceName),
                "platform": .string(library.platform),
                "appVersion": .string(appVersion),
                "images": .int(c.images),
                "videos": .int(c.videos),
                "idleTimeoutMinutes": .int(idleTimeoutMinutes),
                "shareName": .string(share.name),
                "scope": .string(share.scope == .all ? "all" : "selection"),
            ]))

        case (2, "api") where parts[1] == "media":
            guard isRead else { return .error(405, "method_not_allowed") }
            guard let (type, offset, limit) = Self.listParams(req) else { return .error(400, "bad_request") }
            let slice = try await library.media(type: type, offset: offset, limit: limit)
            return Self.page(slice, offset: offset)

        case (2, "api") where parts[1] == "folders":
            guard isRead else { return .error(405, "method_not_allowed") }
            let parent = req.query["parent"].flatMap { $0.isEmpty ? nil : $0 }
            let listing = try await library.folders(parent: parent)
            return .json(FolderListingDTO(folders: listing.folders, path: listing.path))

        case (4, "api") where parts[1] == "folders" && parts[3] == "media":
            guard isRead else { return .error(405, "method_not_allowed") }
            guard let (type, offset, limit) = Self.listParams(req) else { return .error(400, "bad_request") }
            let slice = try await library.albumMedia(id: parts[2], type: type, offset: offset, limit: limit)
            return Self.page(slice, offset: offset)

        case (4, "api") where parts[1] == "video" && parts[3] == "prepare":
            guard req.method == "POST" else { return .error(405, "method_not_allowed") }
            let prep = try await library.prepareVideo(id: parts[2], compatible: req.query["compat"] == "1")
            return .json(prep)

        case (2, "thumb"):
            guard isRead else { return .error(405, "method_not_allowed") }
            let size = Self.thumbSize(req.query["size"])
            let etag = Self.etag(id: parts[1], version: req.query["v"], variant: "t\(size)")
            if let hit = Self.notModified(req, etag: etag) { return hit }
            let payload = try await library.thumbnail(id: parts[1], size: size)
            return Self.send(payload, req: req, versioned: req.query["v"] != nil, etag: etag)

        case (2, "image") where req.query["max"] != nil:
            // Screen-sized version (what the viewer shows): fast, small, and
            // available on the device even when the original is only in the cloud.
            guard isRead else { return .error(405, "method_not_allowed") }
            let size = Self.displaySize(req.query["max"])
            let etag = Self.etag(id: parts[1], version: req.query["v"], variant: "d\(size)")
            if let hit = Self.notModified(req, etag: etag) { return hit }
            let payload = try await library.thumbnail(id: parts[1], size: size)
            return Self.send(payload, req: req, versioned: req.query["v"] != nil, etag: etag)

        case (2, "image"):
            guard isRead else { return .error(405, "method_not_allowed") }
            let heic = Self.acceptsHEIC(req.header("accept"))
            let etag = Self.etag(id: parts[1], version: req.query["v"], variant: heic ? "ih" : "ij")
            if let hit = Self.notModified(req, etag: etag) { return hit }
            let payload = try await library.image(id: parts[1], acceptsHEIC: heic)
            var r = Self.send(payload, req: req, versioned: req.query["v"] != nil, etag: etag)
            r.setHeader("Vary", "Accept")
            return r

        case (2, "video"):
            guard isRead else { return .error(405, "method_not_allowed") }
            let payload = try await library.video(id: parts[1], compatible: req.query["compat"] == "1")
            return Self.send(payload, req: req, versioned: req.query["v"] != nil, etag: nil)

        case (2, "download"):
            guard isRead else { return .error(405, "method_not_allowed") }
            let payload = try await library.original(id: parts[1])
            var r = Self.send(payload, req: req, versioned: false, etag: nil)
            r.setHeader("Content-Disposition", Self.contentDisposition(payload.filename ?? "\(parts[1]).bin"))
            return r

        default:
            return .error(404, "not_found")
        }
    }

    // MARK: Auth

    private struct AuthBody: Decodable {
        var pin: String?
        var token: String?
    }

    private func signIn(_ req: CoreRequest) -> CoreResponse {
        guard let body = try? JSONDecoder().decode(AuthBody.self, from: req.body),
              body.pin != nil || body.token != nil else { return .error(400, "bad_request") }
        switch auth.signIn(pin: body.pin, token: body.token, userAgent: req.header("user-agent"), ip: req.remoteIP) {
        case .ok(let sid, _):
            touch()
            var r = CoreResponse.json(JSONValue.object(["ok": .bool(true)]))
            r.headers.append(("Set-Cookie", "\(AuthManager.cookieName)=\(sid); Path=/; HttpOnly; SameSite=Lax"))
            return r
        case .badCredentials(let left):
            return .error(401, "bad_credentials", extra: ["attemptsLeft": .int(left)])
        case .locked(let after):
            var r = CoreResponse.error(429, "locked", extra: ["retryAfter": .int(after)])
            r.setHeader("Retry-After", String(after))
            return r
        case .blocked:
            return .error(403, "blocked")
        }
    }

    // MARK: Helpers

    private struct PageDTO: Encodable {
        var items: [MediaItem]
        var nextCursor: String?
        var total: Int
        var folder: Crumb?
        var path: [Crumb]?

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(items, forKey: .items)
            try c.encode(nextCursor, forKey: .nextCursor)
            try c.encode(total, forKey: .total)
            try c.encodeIfPresent(folder, forKey: .folder)
            try c.encodeIfPresent(path, forKey: .path)
        }
        enum CodingKeys: String, CodingKey { case items, nextCursor, total, folder, path }
    }

    private struct FolderListingDTO: Encodable {
        var folders: [FolderEntry]
        var path: [Crumb]
    }

    static func page(_ slice: MediaSlice, offset: Int) -> CoreResponse {
        let next = offset + slice.items.count
        let more = !slice.items.isEmpty && next < slice.total
        return .json(PageDTO(items: slice.items, nextCursor: more ? String(next) : nil, total: slice.total,
                             folder: slice.folder, path: slice.folder == nil ? nil : slice.path))
    }

    static func listParams(_ req: CoreRequest) -> (MediaKind?, Int, Int)? {
        var type: MediaKind?
        if let t = req.query["type"], !t.isEmpty {
            guard let k = MediaKind(rawValue: t) else { return nil }
            type = k
        }
        var offset = 0
        if let c = req.query["cursor"], !c.isEmpty {
            guard let n = Int(c), n >= 0 else { return nil }
            offset = n
        }
        var limit = defaultLimit
        if let l = req.query["limit"], !l.isEmpty {
            guard let n = Int(l), n > 0 else { return nil }
            limit = min(n, maxLimit)
        }
        return (type, offset, limit)
    }

    /// Screen sizes for the viewer: 1280, 2048 or 2560 px on the long side.
    public static let displaySizes = [1280, 2048, 2560]

    static func displaySize(_ raw: String?) -> Int {
        let requested = min(max(Int(raw ?? "") ?? 2048, 1), 2560)
        return displaySizes.first { $0 >= requested } ?? 2560
    }

    static func thumbSize(_ raw: String?) -> Int {
        let requested = min(max(Int(raw ?? "") ?? 300, 64), 1024)
        return thumbSizes.first { $0 >= requested } ?? 1024
    }

    static func acceptsHEIC(_ accept: String?) -> Bool {
        guard let a = accept?.lowercased() else { return false }
        return a.contains("image/heic") || a.contains("image/heif")
    }

    static func etag(id: String, version: String?, variant: String) -> String {
        "\"\(id).\(version ?? "0").\(variant)\""
    }

    static func notModified(_ req: CoreRequest, etag: String) -> CoreResponse? {
        guard req.query["v"] != nil, let inm = req.header("if-none-match") else { return nil }
        let tags = inm.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard tags.contains(etag) || tags.contains("W/" + etag) || tags.contains("*") else { return nil }
        return CoreResponse(status: 304, headers: [
            ("ETag", etag),
            ("Cache-Control", "public, max-age=31536000, immutable"),
        ])
    }

    /// Builds a 200/206/416 response for a payload, honouring Range.
    static func send(_ p: AssetPayload, req: CoreRequest, versioned: Bool, etag: String?) -> CoreResponse {
        var headers: [(String, String)] = [
            ("Content-Type", p.mime),
            ("Accept-Ranges", "bytes"),
            ("Cache-Control", versioned ? "public, max-age=31536000, immutable" : "no-cache"),
        ]
        if let etag { headers.append(("ETag", etag)) }

        let size: Int
        switch p.body {
        case .data(let d): size = d.count
        case .file(let url):
            size = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.intValue ?? 0
        }

        // If-Range with a different validator means "send everything".
        var rangeHeader = req.header("range")
        if let ifRange = req.header("if-range"), let etag, ifRange != etag { rangeHeader = nil }

        switch ByteRange.parse(rangeHeader, size: size) {
        case .unsatisfiable:
            headers.append(("Content-Range", "bytes */\(size)"))
            return CoreResponse(status: 416, headers: headers)
        case .full:
            switch p.body {
            case .data(let d): return CoreResponse(status: 200, headers: headers, body: .data(d))
            case .file(let url): return CoreResponse(status: 200, headers: headers, body: .file(url, range: nil))
            }
        case .partial(let r):
            headers.append(("Content-Range", "bytes \(r.lowerBound)-\(r.upperBound - 1)/\(size)"))
            switch p.body {
            case .data(let d): return CoreResponse(status: 206, headers: headers, body: .data(d.subdata(in: r)))
            case .file(let url): return CoreResponse(status: 206, headers: headers, body: .file(url, range: r))
            }
        }
    }

    static func contentDisposition(_ filename: String) -> String {
        let cleaned = filename.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\\", with: "_")
        let ascii = String(cleaned.unicodeScalars.map { s -> Character in
            (s.isASCII && s.value >= 0x20 && s != "\"" && s != "%") ? Character(s) : "_"
        })
        var allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: Unicode.Scalar(0)..<Unicode.Scalar(128)))
        allowed.insert(charactersIn: "-._~")
        let encoded = cleaned.addingPercentEncoding(withAllowedCharacters: allowed) ?? ascii
        return "attachment; filename=\"\(ascii)\"; filename*=UTF-8''\(encoded)"
    }

    static func map(_ e: LibraryError) -> CoreResponse {
        switch e {
        case .notFound: return .error(404, "not_found")
        case .notReady(let progress): return .error(409, "not_ready", extra: ["progress": .number(progress)])
        case .unavailable(let why): return .error(503, "unavailable", extra: ["detail": .string(why)])
        }
    }
}
