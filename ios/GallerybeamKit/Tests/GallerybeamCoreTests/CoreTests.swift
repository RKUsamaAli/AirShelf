import XCTest
@testable import GallerybeamCore

final class ByteRangeTests: XCTestCase {
    func testForms() {
        XCTAssertEqual(ByteRange.parse(nil, size: 100), .full)
        XCTAssertEqual(ByteRange.parse("bytes=0-9", size: 100), .partial(0..<10))
        XCTAssertEqual(ByteRange.parse("bytes=90-", size: 100), .partial(90..<100))
        XCTAssertEqual(ByteRange.parse("bytes=-10", size: 100), .partial(90..<100))
        XCTAssertEqual(ByteRange.parse("bytes=-500", size: 100), .partial(0..<100))
        XCTAssertEqual(ByteRange.parse("bytes=50-5000", size: 100), .partial(50..<100))
        XCTAssertEqual(ByteRange.parse("bytes=0-0", size: 100), .partial(0..<1))
        XCTAssertEqual(ByteRange.parse("bytes=0-9, 20-29", size: 100), .partial(0..<10))
    }

    func testUnsatisfiableAndMalformed() {
        XCTAssertEqual(ByteRange.parse("bytes=100-", size: 100), .unsatisfiable)
        XCTAssertEqual(ByteRange.parse("bytes=-0", size: 100), .unsatisfiable)
        XCTAssertEqual(ByteRange.parse("bytes=0-", size: 0), .unsatisfiable)
        XCTAssertEqual(ByteRange.parse("bytes=9-3", size: 100), .full)
        XCTAssertEqual(ByteRange.parse("items=0-3", size: 100), .full)
        XCTAssertEqual(ByteRange.parse("bytes=abc", size: 100), .full)
        XCTAssertEqual(ByteRange.parse("bytes=-", size: 100), .full)
    }
}

final class IdentifierTests: XCTestCase {
    func testRoundTripPhotoKitStyleIDs() {
        let raw = "1F2E3D4C-ABCD-4EF0-9876-0123456789AB/L0/001"
        let id = MediaID.encode(raw)
        XCTAssertTrue(id.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        XCTAssertEqual(MediaID.decode(id), raw)
        XCTAssertEqual(MediaID.decode(MediaID.encode("ü/ß?+")), "ü/ß?+")
        XCTAssertNil(MediaID.decode("../etc"))
        XCTAssertNil(MediaID.decode(""))
    }

    func testTokensAndPins() {
        let t = RandomToken.hex()
        XCTAssertEqual(t.count, 32)
        XCTAssertNotEqual(t, RandomToken.hex())
        for _ in 0..<50 {
            let p = RandomToken.pin()
            XCTAssertEqual(p.count, 4)
            XCTAssertTrue(p.allSatisfy(\.isNumber))
        }
        XCTAssertTrue(secureEquals("abc", "abc"))
        XCTAssertFalse(secureEquals("abc", "abd"))
        XCTAssertFalse(secureEquals("abc", "abcd"))
    }
}

final class AuthTests: XCTestCase {
    func testLockoutAfterFiveFailures() {
        let clock = TestClock()
        let auth = AuthManager(token: "tok", pin: "1234", now: { clock.now })
        for left in [4, 3, 2, 1] {
            XCTAssertEqual(auth.signIn(pin: "0000", token: nil, userAgent: nil, ip: "1.1.1.1"), .badCredentials(attemptsLeft: left))
        }
        XCTAssertEqual(auth.signIn(pin: "0000", token: nil, userAgent: nil, ip: "1.1.1.1"), .locked(retryAfter: 60))
        // Even the right PIN is refused while locked.
        XCTAssertEqual(auth.signIn(pin: "1234", token: nil, userAgent: nil, ip: "1.1.1.2"), .locked(retryAfter: 60))
        clock.advance(30)
        XCTAssertEqual(auth.signIn(pin: "1234", token: nil, userAgent: nil, ip: "1.1.1.2"), .locked(retryAfter: 30))
        clock.advance(31)
        guard case .ok = auth.signIn(pin: "1234", token: nil, userAgent: nil, ip: "1.1.1.2") else { return XCTFail() }
        // Counter was reset by the lock expiring.
        XCTAssertEqual(auth.signIn(pin: "9", token: nil, userAgent: nil, ip: nil), .badCredentials(attemptsLeft: 4))
    }

    func testAccessByTokenCookieAndKick() {
        let auth = AuthManager(token: "tok", pin: "1234")
        XCTAssertEqual(auth.access(for: CoreRequest(path: "/api/info")), .denied)
        XCTAssertEqual(auth.access(for: CoreRequest(path: "/api/info", query: ["t": "tok"])), .token(auth.currentShares[0]))
        XCTAssertEqual(auth.access(for: CoreRequest(path: "/api/info", headers: ["X-Gallerybeam-Token": "tok"])), .token(auth.currentShares[0]))
        XCTAssertEqual(auth.access(for: CoreRequest(path: "/api/info", query: ["t": "nope"])), .denied)

        guard case .ok(let sid, _) = auth.signIn(pin: nil, token: "tok", userAgent: "Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) Safari/604.1", ip: "10.0.0.5") else { return XCTFail() }
        let req = CoreRequest(path: "/api/info", headers: ["Cookie": "a=b; gallerybeam_session=\(sid)"], remoteIP: "10.0.0.5")
        XCTAssertEqual(auth.access(for: req), .session(sid, auth.currentShares[0]))
        XCTAssertEqual(auth.devices.first?.name, "iPad · Safari")

        auth.record(session: sid, bytes: 500)
        XCTAssertEqual(auth.devices.first?.bytesSent, 500)

        auth.kick(deviceID: sid)
        XCTAssertEqual(auth.access(for: req), .blocked)
        XCTAssertTrue(auth.devices.isEmpty)
        // Same IP with the token is refused too.
        XCTAssertEqual(auth.access(for: CoreRequest(path: "/", query: ["t": "tok"], remoteIP: "10.0.0.5")), .blocked)
        XCTAssertEqual(auth.signIn(pin: "1234", token: nil, userAgent: nil, ip: "10.0.0.5"), .blocked)
    }

    func testDeviceNames() {
        XCTAssertEqual(DeviceName.from(userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36 Edg/120.0"), "Windows · Edge")
        XCTAssertEqual(DeviceName.from(userAgent: "Mozilla/5.0 (Linux; Android 14; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) SamsungBrowser/23.0 Chrome/115.0 Mobile Safari/537.36"), "Android phone · Samsung Internet")
        XCTAssertEqual(DeviceName.from(userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0; rv:120.0) Gecko/20100101 Firefox/120.0"), "Mac · Firefox")
        XCTAssertEqual(DeviceName.from(userAgent: "Mozilla/5.0 (SMART-TV; Linux; Tizen 6.0) AppleWebKit/537.36 Chrome/85.0 Safari/537.36"), "TV · Chrome")
        XCTAssertEqual(DeviceName.from(userAgent: nil), "Unknown device")
    }
}

final class NetworkTests: XCTestCase {
    func testClassification() {
        XCTAssertEqual(NetworkInterfaces.classify(interface: "bridge100", ip: "172.20.10.1")?.kind, .hotspot)
        XCTAssertEqual(NetworkInterfaces.classify(interface: "en0", ip: "192.168.1.20")?.kind, .wifi)
        XCTAssertNil(NetworkInterfaces.classify(interface: "pdp_ip0", ip: "10.20.30.40"), "cellular must be refused")
        XCTAssertNil(NetworkInterfaces.classify(interface: "utun3", ip: "10.8.0.2"), "VPN must be refused")
        XCTAssertNil(NetworkInterfaces.classify(interface: "en0", ip: "8.8.8.8"), "public must be refused")
        XCTAssertNil(NetworkInterfaces.classify(interface: "lo0", ip: "127.0.0.1"))
        let sorted = NetworkInterfaces.sorted([
            LocalAddress(interface: "en0", ip: "192.168.1.2", kind: .wifi),
            LocalAddress(interface: "eth0", ip: "10.0.0.2", kind: .other),
            LocalAddress(interface: "bridge100", ip: "172.20.10.1", kind: .hotspot),
        ])
        XCTAssertEqual(sorted.map(\.kind), [.hotspot, .wifi, .other])
        XCTAssertTrue(NetworkInterfaces.isPrivateIPv4("172.31.255.255"))
        XCTAssertFalse(NetworkInterfaces.isPrivateIPv4("172.32.0.1"))
        XCTAssertEqual(NetworkInterfaces.shareURL(ip: "172.20.10.1", port: 8080, token: "ab"), "http://172.20.10.1:8080/?t=ab")
        XCTAssertEqual(NetworkInterfaces.shareURL(ip: "172.20.10.1", port: 80, token: "ab"), "http://172.20.10.1/?t=ab")
        XCTAssertEqual(NetworkInterfaces.hostPort("gb.local", 80), "gb.local")
        XCTAssertEqual(NetworkInterfaces.hostPort("gb.local", 8080), "gb.local:8080")
        XCTAssertEqual(NetworkInterfaces.localHostname(attempt: 1), "gb.local")
        XCTAssertEqual(NetworkInterfaces.localHostname(attempt: 2), "gb-2.local")
        // Must not crash, whatever this machine has.
        _ = NetworkInterfaces.localAddresses()
    }
}

final class DiskCacheTests: XCTestCase {
    func testLRUEvictionRespectsCapAndPins() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gallerybeam-cache-\(UUID().uuidString)")
        let cache = DiskCache(directory: dir, capacity: 3000)
        defer { cache.clear(); try? FileManager.default.removeItem(at: dir) }
        let kb = Data(repeating: 1, count: 1000)
        cache.store(kb, for: "a.jpg")
        cache.store(kb, for: "b.jpg")
        cache.store(kb, for: "c.jpg")
        XCTAssertNotNil(cache.lookup("a.jpg")) // a is now most recent
        cache.pin("b.jpg")
        cache.store(kb, for: "d.jpg")            // over cap: evict LRU unpinned = c
        XCTAssertNotNil(cache.lookup("a.jpg"))
        XCTAssertNotNil(cache.lookup("b.jpg"))
        XCTAssertNil(cache.lookup("c.jpg"))
        XCTAssertNotNil(cache.lookup("d.jpg"))
        XCTAssertLessThanOrEqual(cache.totalSize, 3000)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.url(for: "c.jpg").path))
        XCTAssertTrue(cache.url(for: "x.mp4").lastPathComponent.hasSuffix(".mp4"))
        cache.clear()
        XCTAssertEqual(cache.totalSize, 0)
        XCTAssertNil(cache.lookup("a.jpg"))
    }
}

final class ClientFilterTests: XCTestCase {
    func testOnlyHotspotAndWiFiSubnets() {
        let hotspot = LocalAddress(interface: "bridge100", ip: "172.20.10.1", kind: .hotspot, netmask: "255.255.255.240")
        let wifi = LocalAddress(interface: "en0", ip: "192.168.1.20", kind: .wifi, netmask: "255.255.255.0")
        let filter = ClientFilter(networks: [hotspot, wifi])
        XCTAssertTrue(filter.allows("172.20.10.2"))
        XCTAssertTrue(filter.allows("172.20.10.14"))
        XCTAssertFalse(filter.allows("172.20.10.17"), "outside the /28")
        XCTAssertTrue(filter.allows("192.168.1.99"))
        XCTAssertTrue(filter.allows("::ffff:192.168.1.99"))
        XCTAssertFalse(filter.allows("10.44.0.7"), "carrier network")
        XCTAssertFalse(filter.allows("8.8.8.8"))
        XCTAssertFalse(filter.allows(nil))
        XCTAssertTrue(filter.allows("127.0.0.1"))
        filter.update([])
        XCTAssertFalse(filter.allows("172.20.10.2"))
    }

    func testServiceRefusesOtherNetworks() async throws {
        let filter = ClientFilter(networks: [LocalAddress(interface: "bridge100", ip: "172.20.10.1", kind: .hotspot, netmask: "255.255.255.240")])
        let service = GallerybeamService(library: try TestLibrary(), auth: AuthManager(token: "tok", pin: "1234"),
                                      staticFiles: nil, clientFilter: filter)
        let ok = await service.handle(CoreRequest(path: "/api/info", query: ["t": "tok"], remoteIP: "172.20.10.3"))
        XCTAssertEqual(ok.status, 200)
        let refused = await service.handle(CoreRequest(path: "/api/info", query: ["t": "tok"], remoteIP: "100.64.3.9"))
        XCTAssertEqual(refused.status, 403)
        let refusedPage = await service.handle(CoreRequest(path: "/", remoteIP: "100.64.3.9"))
        XCTAssertEqual(refusedPage.status, 403)
    }
}


final class ConnectionTests: XCTestCase {
    func makeService() throws -> (GallerybeamService, AuthManager) {
        let all = ShareGrant(id: "all", name: "Everything", token: "tok-all", pin: "1111")
        let ali = ShareGrant(id: "ali", name: "Ali", token: "tok-ali", pin: "2222", scope: .items(["m5", "m6", "m0"]))
        let off = ShareGrant(id: "off", name: "Sara", token: "tok-off", pin: "3333", scope: .items(["m7"]), enabled: false)
        let auth = AuthManager(shares: [all, ali, off])
        return (GallerybeamService(library: try TestLibrary(), auth: auth, staticFiles: nil), auth)
    }

    func json(_ r: CoreResponse) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(r.bodyData)) as? [String: Any])
    }

    func testScopedConnectionSeesOnlyItsItems() async throws {
        let (service, _) = try makeService()
        let q = ["t": "tok-ali"]
        let info = try json(await service.handle(CoreRequest(path: "/api/info", query: q)))
        XCTAssertEqual(info["images"] as? Int, 2)
        XCTAssertEqual(info["videos"] as? Int, 1)
        XCTAssertEqual(info["shareName"] as? String, "Ali")
        XCTAssertEqual(info["scope"] as? String, "selection")

        let page = try json(await service.handle(CoreRequest(path: "/api/media", query: q)))
        XCTAssertEqual(Set((page["items"] as? [[String: Any]])?.compactMap { $0["id"] as? String } ?? []), ["m0", "m5", "m6"])
        XCTAssertEqual(page["total"] as? Int, 3)

        let allowed = await service.handle(CoreRequest(path: "/thumb/m5", query: q))
        XCTAssertEqual(allowed.status, 200)
        for path in ["/thumb/m9", "/image/m9", "/download/m9", "/video/m1"] {
            let r = await service.handle(CoreRequest(path: path, query: q))
            XCTAssertEqual(r.status, 404, "\(path) must be hidden from this connection")
        }
        let folders = try json(await service.handle(CoreRequest(path: "/api/folders", query: q)))
        XCTAssertEqual((folders["folders"] as? [Any])?.count, 0)
        let album = await service.handle(CoreRequest(path: "/api/folders/alb/media", query: q))
        XCTAssertEqual(album.status, 404)
    }

    func testEverythingConnectionSeesAll() async throws {
        let (service, _) = try makeService()
        let info = try json(await service.handle(CoreRequest(path: "/api/info", query: ["t": "tok-all"])))
        XCTAssertEqual(info["images"] as? Int, 250)
        XCTAssertEqual(info["scope"] as? String, "all")
    }

    func testPinPicksTheConnectionAndOffIsRefused() async throws {
        let (service, auth) = try makeService()
        let ok = await service.handle(CoreRequest(method: "POST", path: "/api/auth", body: Data(#"{"pin":"2222"}"#.utf8)))
        XCTAssertEqual(ok.status, 200)
        let cookie = String(try XCTUnwrap(ok.header("Set-Cookie")).split(separator: ";")[0])
        let info = try json(await service.handle(CoreRequest(path: "/api/info", headers: ["Cookie": cookie])))
        XCTAssertEqual(info["shareName"] as? String, "Ali")
        XCTAssertEqual(auth.devices.first?.shareID, "ali")

        // A turned-off connection: its PIN doesn't work, its link says so.
        let offPin = await service.handle(CoreRequest(method: "POST", path: "/api/auth", body: Data(#"{"pin":"3333"}"#.utf8)))
        XCTAssertEqual(offPin.status, 401)
        let offLink = await service.handle(CoreRequest(path: "/api/info", query: ["t": "tok-off"]))
        XCTAssertEqual(offLink.status, 403)
        XCTAssertEqual(try json(offLink)["error"] as? String, "share_off")

        // Turning Ali off ends the open session too; removing it drops the device.
        var shares = auth.currentShares
        shares[1].enabled = false
        auth.setShares(shares)
        let afterOff = await service.handle(CoreRequest(path: "/api/info", headers: ["Cookie": cookie]))
        XCTAssertEqual(afterOff.status, 403)
        auth.setShares(shares.filter { $0.id != "ali" })
        XCTAssertTrue(auth.devices.isEmpty)
        let afterRemove = await service.handle(CoreRequest(path: "/api/info", headers: ["Cookie": cookie]))
        XCTAssertEqual(afterRemove.status, 401)
    }

    func testUniquePIN() {
        let used: Set<String> = Set((0..<9990).map { String(format: "%04d", $0) })
        let pin = AuthManager.uniquePIN(avoiding: used)
        XCTAssertFalse(used.contains(pin))
    }
}

final class WiFiQRTests: XCTestCase {
    func testPayloads() {
        XCTAssertEqual(WiFiQR.payload(ssid: "Usama's iPhone", password: "secret123"),
                       "WIFI:T:WPA;S:Usama's iPhone;P:secret123;;")
        XCTAssertEqual(WiFiQR.payload(ssid: "a;b,c", password: #"p:a"ss\"#),
                       #"WIFI:T:WPA;S:a\;b\,c;P:p\:a\"ss\\;;"#)
        XCTAssertEqual(WiFiQR.payload(ssid: "Open", password: ""), "WIFI:T:nopass;S:Open;;")
    }
}
