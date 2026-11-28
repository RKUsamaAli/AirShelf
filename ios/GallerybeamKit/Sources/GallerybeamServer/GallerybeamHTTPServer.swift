import Foundation
import FlyingFox
import FlyingSocks
import GallerybeamCore

/// Runs an `GallerybeamService` on a FlyingFox HTTP server bound to one IPv4
/// address (the hotspot or Wi-Fi interface, never cellular).
public final class GallerybeamHTTPServer: @unchecked Sendable {
    public let service: GallerybeamService
    public let bindIP: String
    public let port: UInt16

    /// Videos and downloads are streamed in chunks of this size.
    public static let chunkSize = 1_048_576

    private var server: HTTPServer?
    private var task: Task<Void, Never>?
    private let lock = NSLock()

    public init(service: GallerybeamService, bindIP: String, port: UInt16) {
        self.service = service
        self.bindIP = bindIP
        self.port = port
    }

    public enum StartError: Error, LocalizedError {
        case bindFailed(String)

        public var errorDescription: String? {
            switch self {
            case .bindFailed(let why): return "Could not start the server: \(why)"
            }
        }
    }

    /// Starts listening and returns once the socket is ready.
    public func start() async throws {
        let address: sockaddr_in
        do { address = try .inet(ip4: bindIP, port: port) } catch {
            throw StartError.bindFailed("bad address \(bindIP)")
        }
        let handler = ServiceHandler(service: service)
        // Long timeout: a paused video keeps its connection open.
        let server = HTTPServer(address: address, timeout: 600, logger: .disabled, handler: handler)
        lock.locked { self.server = server }

        let failure = FailureBox()
        let task = Task {
            do { try await server.run() } catch { failure.set(error) }
        }
        lock.locked { self.task = task }

        do {
            try await server.waitUntilListening(timeout: 5)
        } catch {
            task.cancel()
            throw StartError.bindFailed(failure.get().map { "\($0)" } ?? "\(error)")
        }
    }

    /// Stops accepting connections and closes open ones.
    public func stop() async {
        let (server, task) = lock.locked { () -> (HTTPServer?, Task<Void, Never>?) in
            defer { self.server = nil; self.task = nil }
            return (self.server, self.task)
        }
        await server?.stop(timeout: 1)
        task?.cancel()
    }

    /// The port actually bound (useful when `port` was 0 in tests).
    public var boundPort: UInt16? {
        get async {
            let s = lock.locked { server }
            guard let addr = await s?.listeningAddress else { return nil }
            if case let .ip4(_, port) = addr { return port }
            if case let .ip6(_, port) = addr { return port }
            return nil
        }
    }
}

private final class FailureBox: @unchecked Sendable {
    private let lock = NSLock()
    private var error: Error?
    func set(_ e: Error) { lock.lock(); error = e; lock.unlock() }
    func get() -> Error? { lock.lock(); defer { lock.unlock() }; return error }
}

/// Bridges FlyingFox requests to the transport-neutral service.
struct ServiceHandler: HTTPHandler {
    let service: GallerybeamService

    func handleRequest(_ request: HTTPRequest) async throws -> HTTPResponse {
        let core = try await Self.convert(request)
        let response = await service.handle(core)
        return try Self.convert(response)
    }

    static func convert(_ request: HTTPRequest) async throws -> CoreRequest {
        var query: [String: String] = [:]
        for item in request.query where query[item.name] == nil { query[item.name] = item.value }
        var headers: [String: String] = [:]
        for (key, value) in request.headers { headers[key.rawValue.lowercased()] = value }
        // Bodies are tiny (auth only); refuse anything large.
        var body = Data()
        if request.method == .POST, (request.bodySequence.count ?? 0) <= 4096 {
            body = try await request.bodyData
        }
        let ip: String?
        switch request.remoteAddress {
        case let .ip4(addr, _): ip = addr
        case let .ip6(addr, _): ip = addr
        default: ip = nil
        }
        return CoreRequest(method: request.method.rawValue, path: request.path, query: query,
                           headers: headers, body: body, remoteIP: ip)
    }

    static func convert(_ r: CoreResponse) throws -> HTTPResponse {
        var headers = HTTPHeaders()
        for (k, v) in r.headers { headers.addValue(v, for: HTTPHeader(k)) }
        let status = HTTPStatusCode(r.status, phrase: phrase(r.status))
        switch r.body {
        case .empty:
            return HTTPResponse(statusCode: status, headers: headers, body: Data())
        case .data(let d):
            return HTTPResponse(statusCode: status, headers: headers, body: d)
        case .file(let url, let range):
            let seq = try HTTPBodySequence(file: url, range: range, suggestedBufferSize: GallerybeamHTTPServer.chunkSize)
            return HTTPResponse(statusCode: status, headers: headers, body: seq)
        }
    }

    static func phrase(_ code: Int) -> String {
        switch code {
        case 200: return "OK"
        case 204: return "No Content"
        case 206: return "Partial Content"
        case 304: return "Not Modified"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 409: return "Conflict"
        case 416: return "Range Not Satisfiable"
        case 429: return "Too Many Requests"
        case 503: return "Service Unavailable"
        default: return code < 400 ? "OK" : "Error"
        }
    }
}
