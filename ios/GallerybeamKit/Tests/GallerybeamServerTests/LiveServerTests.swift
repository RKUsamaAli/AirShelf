import XCTest
import GallerybeamCore
import GallerybeamServer
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Runs the real FlyingFox server on a loopback socket.
final class LiveServerTests: XCTestCase {
    var server: GallerybeamHTTPServer!
    var base: String!
    var file: URL!

    override func setUp() async throws {
        file = FileManager.default.temporaryDirectory.appendingPathComponent("gallerybeam-live-\(UUID().uuidString).mp4")
        // 5 MB, so streaming spans several 1 MB chunks.
        try Data((0..<5_000_000).map { UInt8($0 % 253) }).write(to: file)
        let service = GallerybeamService(library: OneVideoLibrary(file: file),
                                      auth: AuthManager(token: "tok", pin: "1234"), staticFiles: nil)
        server = GallerybeamHTTPServer(service: service, bindIP: "127.0.0.1", port: 0)
        try await server.start()
        let port = await server.boundPort
        base = "http://127.0.0.1:\(try XCTUnwrap(port))"
    }

    override func tearDown() async throws {
        await server.stop()
        try? FileManager.default.removeItem(at: file)
    }

    func fetch(_ path: String, headers: [String: String] = [:], method: String = "GET",
               body: Data? = nil) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: URL(string: base + path)!)
        req.httpMethod = method
        req.httpBody = body
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, resp) = try await URLSession.shared.data(for: req)
        return (data, resp as! HTTPURLResponse)
    }

    func testRangeOverSocketIsByteExact() async throws {
        let original = try Data(contentsOf: file)
        let (data, resp) = try await fetch("/video/v1?t=tok", headers: ["Range": "bytes=3999990-4000009"])
        XCTAssertEqual(resp.statusCode, 206)
        XCTAssertEqual(data, original.subdata(in: 3_999_990..<4_000_010))
        XCTAssertEqual(resp.value(forHTTPHeaderField: "Content-Range"), "bytes 3999990-4000009/5000000")
    }

    func testFullStreamAndFiveConcurrentViewers() async throws {
        let original = try Data(contentsOf: file)
        try await withThrowingTaskGroup(of: Data.self) { group in
            for _ in 0..<5 {
                group.addTask { try await self.fetch("/video/v1?t=tok").0 }
            }
            for try await data in group { XCTAssertEqual(data, original) }
        }
    }

    func testAuthCookieOverSocket() async throws {
        let (_, unauthorized) = try await fetch("/api/info")
        XCTAssertEqual(unauthorized.statusCode, 401)
        let (_, ok) = try await fetch("/api/auth", headers: ["Content-Type": "application/json"], method: "POST",
                                      body: Data(#"{"pin":"1234"}"#.utf8))
        XCTAssertEqual(ok.statusCode, 200)
        let cookie = try XCTUnwrap(ok.value(forHTTPHeaderField: "Set-Cookie"))
        let sid = String(cookie.split(separator: ";")[0])
        let (info, resp) = try await fetch("/api/info", headers: ["Cookie": sid])
        XCTAssertEqual(resp.statusCode, 200)
        XCTAssertTrue(String(decoding: info, as: UTF8.self).contains("\"videos\":1"))
    }

    func testHeadOverSocket() async throws {
        let (data, resp) = try await fetch("/video/v1?t=tok", method: "HEAD")
        XCTAssertEqual(resp.statusCode, 200)
        XCTAssertEqual(resp.value(forHTTPHeaderField: "Content-Length"), "5000000")
        XCTAssertTrue(data.isEmpty)
    }

    func testRefusesBadBindAddress() async {
        let s = GallerybeamHTTPServer(service: server.service, bindIP: "not-an-ip", port: 0)
        do { try await s.start(); XCTFail("should not start") } catch {}
    }
}

private final class OneVideoLibrary: MediaLibrary, @unchecked Sendable {
    let deviceName = "Live"
    let platform = "test"
    let file: URL
    init(file: URL) { self.file = file }
    func counts() async throws -> LibraryCounts { LibraryCounts(images: 0, videos: 1) }
    func media(type: MediaKind?, offset: Int, limit: Int) async throws -> MediaSlice { MediaSlice(items: [], total: 0) }
    func folders(parent: String?) async throws -> FolderListing { FolderListing(folders: [], path: []) }
    func albumMedia(id: String, type: MediaKind?, offset: Int, limit: Int) async throws -> MediaSlice { throw LibraryError.notFound }
    func thumbnail(id: String, size: Int) async throws -> AssetPayload { throw LibraryError.notFound }
    func image(id: String, acceptsHEIC: Bool) async throws -> AssetPayload { throw LibraryError.notFound }
    func prepareVideo(id: String, compatible: Bool) async throws -> VideoPreparation { VideoPreparation(ready: true, progress: 1, converted: false) }
    func video(id: String, compatible: Bool) async throws -> AssetPayload {
        guard id == "v1" else { throw LibraryError.notFound }
        return AssetPayload(body: .file(file), mime: "video/mp4")
    }
    func original(id: String) async throws -> AssetPayload { try await video(id: id, compatible: false) }
    func items(ids: [String]) async throws -> [MediaItem] { [] }
}
