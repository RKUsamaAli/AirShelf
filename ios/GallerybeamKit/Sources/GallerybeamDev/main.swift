import Foundation
import GallerybeamCore
import GallerybeamServer

// gallerybeam-dev: runs the Gallerybeam server on a Mac or Linux machine, without an
// iPhone, so the web client can be developed and tested.
//
//   swift run gallerybeam-dev --media ~/Pictures/sample --web ../../web/dist
//   swift run gallerybeam-dev --synthetic 50000 --video sample.mp4
//
// Options:
//   --media DIR        serve this folder (sub-folders become albums)
//   --synthetic N      serve N generated items instead
//   --video FILE       sample video for --synthetic
//   --thumb-delay MS   make each synthetic thumbnail take MS ms (a busy device)
//   --web DIR          the built web client (web/dist)
//   --host IP          address to bind (default 0.0.0.0)
//   --port N           port (default 8080)
//   --pin NNNN         fixed PIN (default random)
//   --token HEX        fixed token (default random)
//   --idle MINUTES     idle auto-stop (default 30, 0 = never)
//   --name TEXT        device name shown in the gallery
//   --connection NAME:N  also share only the N newest items as connection NAME
//   --connection-token HEX, --connection-pin NNNN   its fixed link token / PIN

func arg(_ name: String) -> String? {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let host = arg("--host") ?? "0.0.0.0"
let port = UInt16(arg("--port") ?? "8080") ?? 8080
let idle = Int(arg("--idle") ?? "30") ?? 30
let cache = DiskCache(directory: FileManager.default.temporaryDirectory.appendingPathComponent("gallerybeam-dev-cache-\(port)"),
                      capacity: 500 * 1024 * 1024)

let library: MediaLibrary
if let n = arg("--synthetic").flatMap(Int.init) {
    let synthetic = SyntheticLibrary(count: n, sampleVideo: arg("--video").map { URL(fileURLWithPath: $0) })
    synthetic.thumbDelayMs = Int(arg("--thumb-delay") ?? "0") ?? 0
    library = synthetic
} else if let dir = arg("--media") {
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: dir, isDirectory: &isDir), isDir.boolValue else { fail("No such folder: \(dir)") }
    library = FolderLibrary(root: URL(fileURLWithPath: dir), cache: cache, deviceName: arg("--name") ?? "Gallerybeam Dev")
} else {
    fail("Pass --media DIR or --synthetic N. See the comment at the top of main.swift.")
}

let web = arg("--web").map { StaticFiles(root: URL(fileURLWithPath: $0)) }
var shares = [ShareGrant(id: "all", name: "All photos & videos", token: arg("--token") ?? RandomToken.hex(),
                         pin: arg("--pin") ?? RandomToken.pin())]
// --connection "Ali:5" adds a connection that shares only the 5 newest items.
if let spec = arg("--connection"), let colon = spec.lastIndex(of: ":"), let n = Int(spec[spec.index(after: colon)...]) {
    let ids = (try? awaitSync { try await library.media(type: nil, offset: 0, limit: n).items.map(\.id) }) ?? []
    shares.append(ShareGrant(id: "c1", name: String(spec[..<colon]), token: arg("--connection-token") ?? RandomToken.hex(),
                             pin: arg("--connection-pin") ?? RandomToken.pin(), scope: .items(Set(ids))))
}
let auth = AuthManager(shares: shares)

/// Runs async work from top-level code before the server starts.
func awaitSync<T>(_ work: @escaping () async throws -> T) throws -> T {
    let box = ResultBox<T>()
    let sem = DispatchSemaphore(value: 0)
    Task {
        do { box.result = .success(try await work()) } catch { box.result = .failure(error) }
        sem.signal()
    }
    sem.wait()
    return try box.result!.get()
}
final class ResultBox<T>: @unchecked Sendable { var result: Result<T, Error>? }

let service = GallerybeamService(library: library, auth: auth, staticFiles: web, appVersion: "dev", idleTimeoutMinutes: idle)
let server = GallerybeamHTTPServer(service: service, bindIP: host, port: port)

let semaphore = DispatchSemaphore(value: 0)
Task {
    do {
        try await server.start()
        let shownIP = host == "0.0.0.0" ? (NetworkInterfaces.localAddresses().first?.ip ?? "127.0.0.1") : host
        let actualPort = Int(await server.boundPort ?? port)
        let counts = try? await library.counts()
        print("Gallerybeam dev server")
        print("  library: \(counts.map { "\($0.images) images, \($0.videos) videos" } ?? "?")")
        print("  link:    \(NetworkInterfaces.shareURL(ip: shownIP, port: actualPort, token: auth.token))")
        print("  local:   http://127.0.0.1:\(actualPort)/?t=\(auth.token)")
        print("  PIN:     \(auth.pin)")
        for extra in auth.currentShares.dropFirst() {
            print("  connection \"\(extra.name)\": PIN \(extra.pin), link /?t=\(extra.token)")
        }
        if web == nil { print("  (no --web given: only the API is served)") }
        fflush(stdout)
        // Idle auto-stop, as in the app.
        while true {
            try await Task.sleep(nanoseconds: 15_000_000_000)
            if service.isIdle {
                print("Idle for \(idle) minutes, stopping.")
                await server.stop()
                cache.clear()
                semaphore.signal()
                return
            }
        }
    } catch {
        fail("\(error.localizedDescription)")
    }
}
semaphore.wait()
