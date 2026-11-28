import Foundation

/// What one connection may see.
public enum ShareScope: Sendable, Equatable {
    /// The whole library.
    case all
    /// Only these items (API ids).
    case items(Set<String>)
}

/// One connection: its own link token, PIN and contents. The app can have
/// several at once, for example one per friend.
public struct ShareGrant: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var token: String
    public var pin: String
    public var scope: ShareScope
    public var enabled: Bool

    public init(id: String = RandomToken.hex(bytes: 8), name: String, token: String = RandomToken.hex(),
                pin: String = RandomToken.pin(), scope: ShareScope = .all, enabled: Bool = true) {
        self.id = id
        self.name = name
        self.token = token
        self.pin = pin
        self.scope = scope
        self.enabled = enabled
    }
}

/// A browser that signed in. The app's "Connected devices" screens list these.
public struct ConnectedDevice: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var ip: String?
    /// The connection it signed in to.
    public var shareID: String
    public var connectedAt: Date
    public var lastSeen: Date
    public var bytesSent: Int64
    public var requests: Int

    public init(id: String, name: String, ip: String?, shareID: String = "", connectedAt: Date, lastSeen: Date,
                bytesSent: Int64, requests: Int) {
        self.id = id
        self.name = name
        self.ip = ip
        self.shareID = shareID
        self.connectedAt = connectedAt
        self.lastSeen = lastSeen
        self.bytesSent = bytesSent
        self.requests = requests
    }
}

public enum AuthResult: Equatable, Sendable {
    case ok(sessionID: String, shareID: String)
    case badCredentials(attemptsLeft: Int)
    case locked(retryAfter: Int)
    case blocked
}

/// Connections, sessions, lockout and kicked devices while the server runs.
/// Connections can change at any time (`setShares`); a session whose
/// connection is removed or turned off stops working at once.
public final class AuthManager: @unchecked Sendable {
    public let maxFailures: Int
    public let lockSeconds: TimeInterval

    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private var shares: [ShareGrant]
    private var sessions: [String: ConnectedDevice] = [:]
    private var failures = 0
    private var lockedUntil: Date?
    private var blockedIPs: Set<String> = []
    private var blockedSessions: Set<String> = []

    public init(shares: [ShareGrant], maxFailures: Int = 5, lockSeconds: TimeInterval = 60,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.shares = shares
        self.maxFailures = maxFailures
        self.lockSeconds = lockSeconds
        self.now = now
    }

    /// One connection to the whole library (the dev server and tests).
    public convenience init(token: String = RandomToken.hex(), pin: String = RandomToken.pin(),
                            maxFailures: Int = 5, lockSeconds: TimeInterval = 60,
                            now: @escaping @Sendable () -> Date = { Date() }) {
        self.init(shares: [ShareGrant(id: "all", name: "All photos & videos", token: token, pin: pin)],
                  maxFailures: maxFailures, lockSeconds: lockSeconds, now: now)
    }

    /// Token and PIN of the first connection (dev server, single-connection use).
    public var token: String { lock.locked { shares.first?.token ?? "" } }
    public var pin: String { lock.locked { shares.first?.pin ?? "" } }

    public var currentShares: [ShareGrant] { lock.locked { shares } }

    /// Replaces the connections. Sessions of removed connections are dropped.
    public func setShares(_ new: [ShareGrant]) {
        lock.locked {
            shares = new
            let ids = Set(new.map(\.id))
            sessions = sessions.filter { ids.contains($0.value.shareID) }
        }
    }

    // MARK: Checking requests

    public enum Access: Equatable {
        case session(String, ShareGrant)
        case token(ShareGrant)
        case denied
        case blocked
        /// The connection exists but is turned off.
        case off
    }

    /// Decides whether a request may use the API, and as which connection.
    public func access(for request: CoreRequest) -> Access {
        lock.lock(); defer { lock.unlock() }
        if let ip = request.remoteIP, blockedIPs.contains(ip) { return .blocked }
        if let sid = request.cookie(AuthManager.cookieName) {
            if blockedSessions.contains(sid) { return .blocked }
            if let d = sessions[sid], let share = shares.first(where: { $0.id == d.shareID }) {
                return share.enabled ? .session(sid, share) : .off
            }
        }
        if let t = request.query["t"] ?? request.header("x-gallerybeam-token"),
           let share = shares.first(where: { secureEquals(t, $0.token) }) {
            return share.enabled ? .token(share) : .off
        }
        return .denied
    }

    public static let cookieName = "gallerybeam_session"

    // MARK: Signing in

    /// Checks a PIN or token from `POST /api/auth` and opens a session on
    /// the matching connection. Turned-off connections don't match.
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
        let pin = candidatePin?.trimmingCharacters(in: .whitespaces)
        let match = shares.first { s in
            s.enabled && ((pin.map { secureEquals($0, s.pin) } ?? false) || (candidateToken.map { secureEquals($0, s.token) } ?? false))
        }
        guard let share = match else {
            failures += 1
            if failures >= maxFailures {
                lockedUntil = t.addingTimeInterval(lockSeconds)
                return .locked(retryAfter: Int(lockSeconds))
            }
            return .badCredentials(attemptsLeft: maxFailures - failures)
        }
        failures = 0
        let sid = RandomToken.hex(bytes: 24)
        sessions[sid] = ConnectedDevice(id: sid, name: DeviceName.from(userAgent: userAgent), ip: ip, shareID: share.id,
                                        connectedAt: t, lastSeen: t, bytesSent: 0, requests: 0)
        return .ok(sessionID: sid, shareID: share.id)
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

    /// A PIN no current connection uses.
    public static func uniquePIN(avoiding used: Set<String>) -> String {
        for _ in 0..<200 {
            let p = RandomToken.pin()
            if !used.contains(p) { return p }
        }
        // Nearly all taken: take the first free one.
        return (0...9999).lazy.map { String(format: "%04d", $0) }.first { !used.contains($0) } ?? RandomToken.pin()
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
