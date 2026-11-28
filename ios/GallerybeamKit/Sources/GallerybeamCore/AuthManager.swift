import Foundation

/// A browser that signed in. The app's "Connected devices" screen lists these.
public struct ConnectedDevice: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var ip: String?
    public var connectedAt: Date
    public var lastSeen: Date
    public var bytesSent: Int64
    public var requests: Int

    public init(id: String, name: String, ip: String?, connectedAt: Date, lastSeen: Date, bytesSent: Int64, requests: Int) {
        self.id = id
        self.name = name
        self.ip = ip
        self.connectedAt = connectedAt
        self.lastSeen = lastSeen
        self.bytesSent = bytesSent
        self.requests = requests
    }
}

public enum AuthResult: Equatable, Sendable {
    case ok(sessionID: String)
    case badCredentials(attemptsLeft: Int)
    case locked(retryAfter: Int)
    case blocked
}

/// Token, PIN, sessions, lockout and kicked devices for one sharing run.
/// A new instance is made every time sharing starts, so stopping sharing
/// invalidates everything.
public final class AuthManager: @unchecked Sendable {
    public let token: String
    public let pin: String
    public let maxFailures: Int
    public let lockSeconds: TimeInterval

    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private var sessions: [String: ConnectedDevice] = [:]
    private var failures = 0
    private var lockedUntil: Date?
    private var blockedIPs: Set<String> = []
    private var blockedSessions: Set<String> = []

    public init(token: String = RandomToken.hex(), pin: String = RandomToken.pin(),
                maxFailures: Int = 5, lockSeconds: TimeInterval = 60,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.token = token
        self.pin = pin
        self.maxFailures = maxFailures
        self.lockSeconds = lockSeconds
        self.now = now
    }

    // MARK: Checking requests

    public enum Access: Equatable {
        case session(String)
        case token
        case denied
        case blocked
    }

    /// Decides whether a request may use the API.
    public func access(for request: CoreRequest) -> Access {
        lock.lock(); defer { lock.unlock() }
        if let ip = request.remoteIP, blockedIPs.contains(ip) { return .blocked }
        if let sid = request.cookie(AuthManager.cookieName) {
            if blockedSessions.contains(sid) { return .blocked }
            if sessions[sid] != nil { return .session(sid) }
        }
        if let t = request.query["t"] ?? request.header("x-gallerybeam-token"), secureEquals(t, token) {
            return .token
        }
        return .denied
    }

    public static let cookieName = "gallerybeam_session"

    // MARK: Signing in

    /// Checks a PIN or token from `POST /api/auth` and opens a session.
    public func signIn(pin candidatePin: String?, token candidateToken: String?,
                       userAgent: String?, ip: String?) -> AuthResult {
        lock.lock(); defer { lock.unlock() }
        let t = now()
        if let ip, blockedIPs.contains(ip) { return .blocked }
        if let until = lockedUntil {
            if until > t { return .locked(retryAfter: Int((until.timeIntervalSince(t)).rounded(.up))) }
            lockedUntil = nil
            failures = 0
        }
        let pinOK = candidatePin.map { secureEquals($0.trimmingCharacters(in: .whitespaces), pin) } ?? false
        let tokenOK = candidateToken.map { secureEquals($0, token) } ?? false
        guard pinOK || tokenOK else {
            failures += 1
            if failures >= maxFailures {
                lockedUntil = t.addingTimeInterval(lockSeconds)
                return .locked(retryAfter: Int(lockSeconds))
            }
            return .badCredentials(attemptsLeft: maxFailures - failures)
        }
        failures = 0
        let sid = RandomToken.hex(bytes: 24)
        sessions[sid] = ConnectedDevice(id: sid, name: DeviceName.from(userAgent: userAgent), ip: ip,
                                        connectedAt: t, lastSeen: t, bytesSent: 0, requests: 0)
        return .ok(sessionID: sid)
    }

    // MARK: Activity

    /// Records a served request for the devices list.
    public func record(session sid: String, bytes: Int) {
        lock.lock(); defer { lock.unlock() }
        guard var d = sessions[sid] else { return }
        d.lastSeen = now()
        d.bytesSent += Int64(bytes)
        d.requests += 1
        sessions[sid] = d
    }

    /// Signed-in devices, most recently active first.
    public var devices: [ConnectedDevice] {
        lock.lock(); defer { lock.unlock() }
        return sessions.values.sorted { $0.lastSeen > $1.lastSeen }
    }

    /// Disconnects a device and refuses it (by session and IP) until sharing restarts.
    public func kick(deviceID: String) {
        lock.lock(); defer { lock.unlock() }
        guard let d = sessions.removeValue(forKey: deviceID) else { return }
        blockedSessions.insert(deviceID)
        if let ip = d.ip { blockedIPs.insert(ip) }
    }
}

/// Turns a User-Agent into "iPad · Safari", "Windows · Edge" and so on.
public enum DeviceName {
    public static func from(userAgent ua: String?) -> String {
        guard let ua, !ua.isEmpty else { return "Unknown device" }
        let platform: String
        if ua.contains("iPad") { platform = "iPad" }
        else if ua.contains("iPhone") { platform = "iPhone" }
        else if ua.contains("SMART-TV") || ua.contains("SmartTV") || ua.contains("Tizen") || ua.contains("Web0S")
                    || ua.contains("webOS") || ua.contains("AFT") || ua.contains("BRAVIA") { platform = "TV" }
        else if ua.contains("Android") { platform = ua.contains("Mobile") ? "Android phone" : "Android tablet" }
        else if ua.contains("Windows") { platform = "Windows" }
        else if ua.contains("Macintosh") || ua.contains("Mac OS X") { platform = "Mac" }
        else if ua.contains("CrOS") { platform = "Chromebook" }
        else if ua.contains("Linux") { platform = "Linux" }
        else { platform = "Device" }

        let browser: String
        if ua.contains("SamsungBrowser") { browser = "Samsung Internet" }
        else if ua.contains("Edg/") || ua.contains("EdgA/") || ua.contains("EdgiOS/") { browser = "Edge" }
        else if ua.contains("Firefox/") || ua.contains("FxiOS/") { browser = "Firefox" }
        else if ua.contains("OPR/") { browser = "Opera" }
        else if ua.contains("Chrome/") || ua.contains("CriOS/") { browser = "Chrome" }
        else if ua.contains("Safari/") { browser = "Safari" }
        else { browser = "Browser" }
        return "\(platform) · \(browser)"
    }
}
