import Foundation

/// Converts library-native identifiers (PhotoKit `localIdentifier`s contain
/// `/`) to URL-safe ids and back, using base64url without padding.
public enum MediaID {
    public static func encode(_ raw: String) -> String {
        Data(raw.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func decode(_ id: String) -> String? {
        guard !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }),
              id.allSatisfy({ $0.isASCII }) else { return nil }
        var s = id.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s.append("=") }
        guard let data = Data(base64Encoded: s) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

public enum RandomToken {
    /// `bytes` random bytes as lowercase hex. 16 bytes = 128 bits.
    public static func hex(bytes: Int = 16) -> String {
        var g = SystemRandomNumberGenerator()
        return (0..<bytes).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &g)) }.joined()
    }

    /// A 4-digit PIN, "0000"..."9999".
    public static func pin() -> String {
        String(format: "%04d", Int.random(in: 0...9999))
    }
}

/// Constant-time string comparison for secrets.
public func secureEquals(_ a: String, _ b: String) -> Bool {
    let x = Array(a.utf8), y = Array(b.utf8)
    guard x.count == y.count else { return false }
    var diff: UInt8 = 0
    for i in 0..<x.count { diff |= x[i] ^ y[i] }
    return diff == 0
}

public extension NSLock {
    /// Runs `body` holding the lock. Safe to call from async code.
    @inline(__always)
    func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
