import XCTest
@testable import GallerybeamCore

final class ServiceTests: XCTestCase {
    var library: TestLibrary!
    var clock: TestClock!
    var service: GallerybeamService!
    var webDir: URL!

    override func setUpWithError() throws {
        library = try TestLibrary()
        clock = TestClock()
        webDir = FileManager.default.temporaryDirectory.appendingPathComponent("gallerybeam-web-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: webDir.appendingPathComponent("assets"), withIntermediateDirectories: true)
        try Data("<html>app</html>".utf8).write(to: webDir.appendingPathComponent("index.html"))
        try Data("console.log(1)".utf8).write(to: webDir.appendingPathComponent("assets/app-abc.js"))
        let c = clock!
        service = GallerybeamService(library: library, auth: AuthManager(token: "tok", pin: "1234", now: { c.now }),
                                  staticFiles: StaticFiles(root: webDir), idleTimeoutMinutes: 30, now: { c.now })
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: webDir)
    }

    func get(_ path: String, _ query: [String: String] = [:], headers: [String: String] = [:], method: String = "GET",
             body: String = "") async -> CoreResponse {
        var q = query
        if q["t"] == nil && headers["Cookie"] == nil { q["t"] = "tok" }
        return await service.handle(CoreRequest(method: method, path: path, query: q, headers: headers,
                                                body: Data(body.utf8), remoteIP: "10.0.0.9"))
    }

    func json(_ r: CoreResponse) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(r.bodyData)) as? [String: Any])
    }

    // MARK: Auth & public routes

    func testPublicRoutesAndAuthGate() async throws {
        let index = await service.handle(CoreRequest(path: "/"))
        XCTAssertEqual(index.status, 200)
        XCTAssertEqual(index.header("Cache-Control"), "no-cache")
        XCTAssertEqual(index.header("Content-Type"), "text/html; charset=utf-8")

        let asset = await service.handle(CoreRequest(path: "/assets/app-abc.js"))
        XCTAssertEqual(asset.header("Cache-Control"), "public, max-age=31536000, immutable")

        let traversal = await service.handle(CoreRequest(path: "/assets/../../etc/passwd"))
        XCTAssertEqual(traversal.status, 404)

        let ping = await service.handle(CoreRequest(path: "/api/ping"))
        XCTAssertEqual(ping.status, 200)

        for path in ["/api/info", "/api/media", "/thumb/m5", "/video/m0", "/download/m5", "/api/folders"] {
            let r = await service.handle(CoreRequest(path: path))
            XCTAssertEqual(r.status, 401, path)
            XCTAssertEqual(try json(r)["error"] as? String, "unauthorized")
        }
    }

    func testPinSignInSetsCookieThatWorks() async throws {
        let bad = await service.handle(CoreRequest(method: "POST", path: "/api/auth", body: Data(#"{"pin":"9999"}"#.utf8)))
        XCTAssertEqual(bad.status, 401)
        XCTAssertEqual(try json(bad)["attemptsLeft"] as? Int, 4)

        let ok = await service.handle(CoreRequest(method: "POST", path: "/api/auth", headers: ["User-Agent": "Firefox/1"],
                                                  body: Data(#"{"pin":"1234"}"#.utf8), remoteIP: "10.0.0.2"))
        XCTAssertEqual(ok.status, 200)
        let cookie = try XCTUnwrap(ok.header("Set-Cookie"))
        XCTAssertTrue(cookie.contains("HttpOnly"))
        let sid = String(cookie.split(separator: ";")[0])

        let info = await service.handle(CoreRequest(path: "/api/info", headers: ["Cookie": sid], remoteIP: "10.0.0.2"))
        XCTAssertEqual(info.status, 200)
        let body = try json(info)
        XCTAssertEqual(body["images"] as? Int, 250)
        XCTAssertEqual(body["videos"] as? Int, 3)
        XCTAssertEqual(body["platform"] as? String, "ios")
        XCTAssertEqual(service.auth.devices.first?.requests, 1)

        let malformed = await service.handle(CoreRequest(method: "POST", path: "/api/auth", body: Data("pin=1".utf8)))
        XCTAssertEqual(malformed.status, 400)
    }

    func testLockedResponseHasRetryAfter() async throws {
        for _ in 0..<4 {
            _ = await service.handle(CoreRequest(method: "POST", path: "/api/auth", body: Data(#"{"pin":"0"}"#.utf8)))
        }
        let r = await service.handle(CoreRequest(method: "POST", path: "/api/auth", body: Data(#"{"token":"x"}"#.utf8)))
        XCTAssertEqual(r.status, 429)
        XCTAssertEqual(r.header("Retry-After"), "60")
        XCTAssertEqual(try json(r)["retryAfter"] as? Int, 60)
    }

    // MARK: Lists

    func testMediaPaging() async throws {
        var r = await get("/api/media", ["type": "image"])
        var body = try json(r)
        XCTAssertEqual((body["items"] as? [[String: Any]])?.count, 100)
        XCTAssertEqual(body["nextCursor"] as? String, "100")
        XCTAssertEqual(body["total"] as? Int, 250)
        XCTAssertEqual(r.header("Cache-Control"), "no-store")
        let first = try XCTUnwrap((body["items"] as? [[String: Any]])?.first)
        XCTAssertTrue(first.keys.contains("duration"), "null fields must be present")
        XCTAssertTrue(first["duration"] is NSNull)

        r = await get("/api/media", ["type": "image", "cursor": "200", "limit": "100"])
        body = try json(r)
        XCTAssertEqual((body["items"] as? [[String: Any]])?.count, 50)
        XCTAssertTrue(body["nextCursor"] is NSNull)

        r = await get("/api/media", ["type": "video"])
        XCTAssertEqual(try json(r)["total"] as? Int, 3)

        r = await get("/api/media", ["limit": "9999"])
        XCTAssertEqual((try json(r)["items"] as? [Any])?.count, 253) // capped at 500, 253 exist

        for bad in [["type": "gif"], ["cursor": "-1"], ["limit": "0"], ["cursor": "x"]] {
            let resp = await get("/api/media", bad)
            XCTAssertEqual(resp.status, 400, "\(bad)")
        }
    }

    func testFoldersAndAlbumMedia() async throws {
        var body = try json(await get("/api/folders"))
        XCTAssertEqual((body["folders"] as? [[String: Any]])?.count, 2)
        XCTAssertEqual((body["path"] as? [Any])?.count, 0)

        body = try json(await get("/api/folders", ["parent": "fold"]))
        XCTAssertEqual((body["path"] as? [[String: Any]])?.first?["name"] as? String, "Trips")

        let missing = await get("/api/folders", ["parent": "nope"])
        XCTAssertEqual(missing.status, 404)

        body = try json(await get("/api/folders/alb/media", ["type": "video"]))
        XCTAssertEqual(body["total"] as? Int, 3)
        XCTAssertEqual((body["folder"] as? [String: Any])?["name"] as? String, "All")
        XCTAssertEqual((body["path"] as? [Any])?.count, 2)
    }

    // MARK: Media

    func testThumbnailCachingAndNotModified() async throws {
        let r = await get("/thumb/m5", ["v": "v5", "size": "250"])
        XCTAssertEqual(r.status, 200)
        XCTAssertEqual(String(data: try XCTUnwrap(r.bodyData), encoding: .utf8), "thumb-m5-300", "size rounds up to 300")
        XCTAssertEqual(r.header("Cache-Control"), "public, max-age=31536000, immutable")
        let etag = try XCTUnwrap(r.header("ETag"))

        let calls = library.thumbCalls
        let again = await get("/thumb/m5", ["v": "v5", "size": "250"], headers: ["If-None-Match": etag])
        XCTAssertEqual(again.status, 304)
        XCTAssertEqual(library.thumbCalls, calls, "304 must not touch the library")

        let unversioned = await get("/thumb/m5")
        XCTAssertEqual(unversioned.header("Cache-Control"), "no-cache")

        XCTAssertEqual(GallerybeamService.thumbSize("5"), 160)
        XCTAssertEqual(GallerybeamService.thumbSize("5000"), 1024)
        XCTAssertEqual(GallerybeamService.thumbSize(nil), 300)
        XCTAssertEqual(GallerybeamService.thumbSize("601"), 1024)

        let missing = await get("/thumb/zzz")
        XCTAssertEqual(missing.status, 404)
    }

    func testHEICConversionDependsOnAccept() async throws {
        let jpeg = await get("/image/m4", ["v": "v4"], headers: ["Accept": "image/webp,*/*"])
        XCTAssertEqual(jpeg.header("Content-Type"), "image/jpeg")
        XCTAssertEqual(jpeg.header("Vary"), "Accept")
        let heic = await get("/image/m4", ["v": "v4"], headers: ["Accept": "image/heic,image/*"])
        XCTAssertEqual(heic.header("Content-Type"), "image/heic")
        XCTAssertNotEqual(jpeg.header("ETag"), heic.header("ETag"))
    }

    func testScreenSizedImage() async throws {
        let r = await get("/image/m5", ["v": "v5", "max": "1600"])
        XCTAssertEqual(r.status, 200)
        XCTAssertEqual(String(data: try XCTUnwrap(r.bodyData), encoding: .utf8), "thumb-m5-2048", "rounds up to 2048")
        XCTAssertEqual(r.header("Cache-Control"), "public, max-age=31536000, immutable")
        XCTAssertEqual(GallerybeamService.displaySize("100"), 1280)
        XCTAssertEqual(GallerybeamService.displaySize("9000"), 2560)
        let original = await get("/image/m5", ["v": "v5"])
        XCTAssertEqual(String(data: try XCTUnwrap(original.bodyData), encoding: .utf8), "orig", "without max: the original")
    }

    func testVideoRanges() async throws {
        var r = await get("/video/m0", ["v": "v0"], headers: ["Range": "bytes=100-199"])
        XCTAssertEqual(r.status, 206)
        XCTAssertEqual(r.header("Content-Range"), "bytes 100-199/10000")
        XCTAssertEqual(r.header("Accept-Ranges"), "bytes")
        XCTAssertEqual(r.body, .file(library.videoFile, range: 100..<200))
        XCTAssertEqual(r.bodyLength, 100)

        r = await get("/video/m0", ["v": "v0"], headers: ["Range": "bytes=9990-"])
        XCTAssertEqual(r.header("Content-Range"), "bytes 9990-9999/10000")

        r = await get("/video/m0", ["v": "v0"])
        XCTAssertEqual(r.status, 200)
        XCTAssertEqual(r.body, .file(library.videoFile, range: nil))
        XCTAssertEqual(r.bodyLength, 10000)

        r = await get("/video/m0", headers: ["Range": "bytes=10000-"])
        XCTAssertEqual(r.status, 416)
        XCTAssertEqual(r.header("Content-Range"), "bytes */10000")

        r = await get("/video/m5")
        XCTAssertEqual(r.status, 404, "an image is not a video")
    }

    func testHeadHasLengthButNoBody() async throws {
        let r = await get("/video/m0", headers: ["Range": "bytes=0-99"], method: "HEAD")
        XCTAssertEqual(r.status, 206)
        XCTAssertEqual(r.header("Content-Length"), "100")
        XCTAssertEqual(r.body, .empty)
    }

    func testVideoNotReadyAndPrepare() async throws {
        library.videoReady = false
        let r = await get("/video/m0", ["compat": "1"])
        XCTAssertEqual(r.status, 409)
        XCTAssertEqual(try json(r)["progress"] as? Double, 0.5)

        let prep = await get("/api/video/m0/prepare", ["compat": "1"], method: "POST")
        XCTAssertEqual(try json(prep)["ready"] as? Bool, false)
        let getPrep = await get("/api/video/m0/prepare", ["compat": "1"])
        XCTAssertEqual(getPrep.status, 405)
    }

    func testDownloadHeadersAndRanges() async throws {
        var r = await get("/download/m5")
        XCTAssertEqual(r.header("Content-Disposition"), #"attachment; filename="IMG _1_.HEIC"; filename*=UTF-8''IMG%20%221%22.HEIC"#)
        XCTAssertEqual(r.header("Cache-Control"), "no-cache")
        r = await get("/download/m5", headers: ["Range": "bytes=2-4"])
        XCTAssertEqual(r.status, 206)
        XCTAssertEqual(r.bodyData, Data("234".utf8))
        r = await get("/download/m0")
        XCTAssertEqual(r.header("Content-Disposition"), "attachment; filename=\"Clip _.mp4\"; filename*=UTF-8''Clip%20%C3%A9.mp4")
    }

    // MARK: Idle

    func testIdleIgnoresPings() async throws {
        XCTAssertFalse(service.isIdle)
        clock.advance(29 * 60)
        _ = await service.handle(CoreRequest(path: "/api/ping"))
        clock.advance(2 * 60)
        XCTAssertTrue(service.isIdle, "pings from an open tab are not activity")
        _ = await get("/api/info")
        XCTAssertFalse(service.isIdle)
    }

    func testUnknownRoutes() async throws {
        let a = await get("/api/nope")
        XCTAssertEqual(a.status, 404)
        let b = await service.handle(CoreRequest(path: "/nope.html"))
        XCTAssertEqual(b.status, 404)
        let c = await get("/api/media", method: "DELETE")
        XCTAssertEqual(c.status, 405)
    }
}
