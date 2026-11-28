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
//   --web DIR          the built web client (web/dist)
//   --host IP          address to bind (default 0.0.0.0)
//   --port N           port (default 8080)
//   --pin NNNN         fixed PIN (default random)
//   --token HEX        fixed token (default random)
//   --idle MINUTES     idle auto-stop (default 30, 0 = never)
//   --name TEXT        device name shown in the gallery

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
    library = SyntheticLibrary(count: n, sampleVideo: arg("--video").map { URL(fileURLWithPath: $0) })
} else if let dir = arg("--media") {
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: dir, isDirectory: &isDir), isDir.boolValue else { fail("No such folder: \(dir)") }
    library = FolderLibrary(root: URL(fileURLWithPath: dir), cache: cache, deviceName: arg("--name") ?? "Gallerybeam Dev")
} else {
    fail("Pass --media DIR or --synthetic N. See the comment at the top of main.swift.")
}

let web = arg("--web").map { StaticFiles(root: URL(fileURLWithPath: $0)) }
let auth = AuthManager(token: arg("--token") ?? RandomToken.hex(), pin: arg("--pin") ?? RandomToken.pin())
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
