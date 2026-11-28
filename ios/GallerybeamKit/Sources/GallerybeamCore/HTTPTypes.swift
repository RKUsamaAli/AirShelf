import Foundation

/// A transport-neutral HTTP request. The FlyingFox adapter converts to and
/// from these, so the whole API can be unit tested without sockets.
public struct CoreRequest: Sendable {
    public var method: String
    /// Path without the query, e.g. `/thumb/abc`.
    public var path: String
    public var query: [String: String]
    /// Header names in lowercase.
    public var headers: [String: String]
    public var body: Data
    public var remoteIP: String?

    public init(method: String = "GET", path: String, query: [String: String] = [:],
                headers: [String: String] = [:], body: Data = Data(), remoteIP: String? = nil) {
        self.method = method.uppercased()
        self.path = path
        self.query = query
        var lower: [String: String] = [:]
        for (k, v) in headers { lower[k.lowercased()] = v }
        self.headers = lower
        self.body = body
        self.remoteIP = remoteIP
    }

    public func header(_ name: String) -> String? { headers[name.lowercased()] }

    /// Cookie value by name.
    public func cookie(_ name: String) -> String? {
        guard let raw = header("cookie") else { return nil }
        for part in raw.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2, pair[0] == name { return pair[1] }
        }
        return nil
    }
}

public enum CoreBody: Sendable, Equatable {
    case empty
    case data(Data)
    /// Stream `range` of the file (whole file when nil).
    case file(URL, range: Range<Int>?)
}

public struct CoreResponse: Sendable {
    public var status: Int
    /// Ordered, so repeated headers such as Set-Cookie survive.
    public var headers: [(String, String)]
    public var body: CoreBody

    public init(status: Int, headers: [(String, String)] = [], body: CoreBody = .empty) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    public func header(_ name: String) -> String? {
        headers.first { $0.0.lowercased() == name.lowercased() }?.1
    }

    public mutating func setHeader(_ name: String, _ value: String) {
        headers.removeAll { $0.0.lowercased() == name.lowercased() }
        headers.append((name, value))
    }

    /// Bytes the body will put on the wire.
    public var bodyLength: Int {
        switch body {
        case .empty: return 0
        case .data(let d): return d.count
        case .file(let url, let range):
            if let range { return range.count }
            return (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        }
    }

    public var bodyData: Data? {
        if case .data(let d) = body { return d }
        return nil
    }

    // MARK: Helpers

    public static func json<T: Encodable>(_ value: T, status: Int = 200) -> CoreResponse {
        let data = (try? JSON.encoder.encode(value)) ?? Data("{}".utf8)
        return CoreResponse(status: status, headers: [
            ("Content-Type", "application/json; charset=utf-8"),
            ("Cache-Control", "no-store"),
        ], body: .data(data))
    }

    public static func error(_ status: Int, _ code: String, extra: [String: JSONValue] = [:]) -> CoreResponse {
        var obj = extra
        obj["error"] = .string(code)
        return json(JSONValue.object(obj), status: status)
    }
}

/// Minimal JSON value for ad-hoc response bodies.
public enum JSONValue: Encodable, Sendable, Equatable {
    case string(String)
    case number(Double)
    case int(Int)
    case bool(Bool)
    case null
    case object([String: JSONValue])
    case array([JSONValue])

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .int(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .null: try c.encodeNil()
        case .object(let o): try c.encode(o)
        case .array(let a): try c.encode(a)
        }
    }
}

public enum JSON {
    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()
}
