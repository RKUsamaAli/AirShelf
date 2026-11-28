import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// A local IPv4 address the server could listen on.
public struct LocalAddress: Sendable, Equatable {
    public enum Kind: String, Sendable {
        /// Personal Hotspot (iOS `bridge100`).
        case hotspot
        /// Joined Wi-Fi network (iOS `en0`).
        case wifi
        /// Anything else that is private and not cellular (dev machines).
        case other
    }

    public var interface: String
    public var ip: String
    public var kind: Kind
    /// Dotted netmask, e.g. "255.255.255.240" for the iPhone hotspot.
    public var netmask: String

    public init(interface: String, ip: String, kind: Kind, netmask: String = "255.255.255.0") {
        self.interface = interface
        self.ip = ip
        self.kind = kind
        self.netmask = netmask
    }

    /// True when `remote` is on this address's subnet.
    public func contains(_ remote: String) -> Bool {
        guard let a = IPv4.parse(ip), let m = IPv4.parse(netmask), let r = IPv4.parse(IPv4.unmapped(remote)) else { return false }
        return a & m == r & m
    }
}

public enum IPv4 {
    public static func parse(_ s: String) -> UInt32? {
        let p = s.split(separator: ".", omittingEmptySubsequences: false)
        guard p.count == 4 else { return nil }
        var v: UInt32 = 0
        for part in p {
            guard let n = UInt32(part), n <= 255 else { return nil }
            v = v << 8 | n
        }
        return v
    }

    /// "::ffff:1.2.3.4" -> "1.2.3.4".
    public static func unmapped(_ s: String) -> String {
        s.lowercased().hasPrefix("::ffff:") ? String(s.dropFirst(7)) : s
    }
}

/// Decides which clients may talk to the server: only devices on the
/// hotspot or Wi-Fi subnets (and the phone itself). Anything arriving over
/// cellular or VPN is refused. Refresh it when interfaces change.
public final class ClientFilter: @unchecked Sendable {
    private let lock = NSLock()
    private var networks: [LocalAddress]

    public init(networks: [LocalAddress] = NetworkInterfaces.localAddresses()) {
        self.networks = networks
    }

    public func update(_ networks: [LocalAddress]) {
        lock.locked { self.networks = networks }
    }

    public func allows(_ remoteIP: String?) -> Bool {
        guard let ip = remoteIP.map(IPv4.unmapped) else { return false }
        if ip == "127.0.0.1" { return true }
        return lock.locked { networks.contains { $0.contains(ip) } }
    }
}

public enum NetworkInterfaces {
    /// The iPhone's hotspot address when nothing better is found.
    public static let defaultHotspotIP = "172.20.10.1"

    /// Private IPv4 addresses on non-cellular, non-loopback interfaces.
    public static func localAddresses() -> [LocalAddress] {
        var result: [LocalAddress] = []
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ifa = cursor {
            defer { cursor = ifa.pointee.ifa_next }
            guard let addr = ifa.pointee.ifa_addr, addr.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let flags = Int32(ifa.pointee.ifa_flags)
            guard flags & Int32(IFF_UP) != 0, flags & Int32(IFF_LOOPBACK) == 0 else { continue }
            let name = String(cString: ifa.pointee.ifa_name)
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            #if canImport(Darwin)
            let len = socklen_t(addr.pointee.sa_len)
            #else
            let len = socklen_t(MemoryLayout<sockaddr_in>.size)
            #endif
            guard getnameinfo(addr, len, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)
            var mask = "255.255.255.0"
            if let nm = ifa.pointee.ifa_netmask {
                // Read the bytes directly: on Darwin the netmask's sa_family is
                // often 0, which getnameinfo rejects.
                let raw = nm.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
                if raw != 0 { mask = "\(raw >> 24 & 255).\(raw >> 16 & 255).\(raw >> 8 & 255).\(raw & 255)" }
            }
            if var a = classify(interface: name, ip: ip) {
                a.netmask = mask
                result.append(a)
            }
        }
        return sorted(result)
    }

    /// Decides whether an interface/IP pair is usable, and what it is.
    /// Cellular (`pdp_ip*`), VPN (`utun*`, `ipsec*`) and public addresses are refused.
    public static func classify(interface name: String, ip: String) -> LocalAddress? {
        let blocked = ["pdp_ip", "utun", "ipsec", "lo", "awdl", "llw", "docker", "veth", "virbr"]
        if blocked.contains(where: { name.hasPrefix($0) }) { return nil }
        guard isPrivateIPv4(ip) else { return nil }
        let kind: LocalAddress.Kind
        if name.hasPrefix("bridge") { kind = .hotspot }
        else if name == "en0" { kind = .wifi }
        else { kind = .other }
        return LocalAddress(interface: name, ip: ip, kind: kind)
    }

    /// Hotspot first, then Wi-Fi, then the rest.
    public static func sorted(_ list: [LocalAddress]) -> [LocalAddress] {
        func rank(_ k: LocalAddress.Kind) -> Int {
            switch k { case .hotspot: return 0; case .wifi: return 1; case .other: return 2 }
        }
        return list.sorted { (rank($0.kind), $0.interface) < (rank($1.kind), $1.interface) }
    }

    /// 10/8, 172.16/12, 192.168/16.
    public static func isPrivateIPv4(_ ip: String) -> Bool {
        let p = ip.split(separator: ".").compactMap { Int($0) }
        guard p.count == 4, p.allSatisfy({ (0...255).contains($0) }) else { return false }
        if p[0] == 10 { return true }
        if p[0] == 172, (16...31).contains(p[1]) { return true }
        if p[0] == 192, p[1] == 168 { return true }
        return false
    }

    /// The share link: `http://ip:port/?t=token` (no port when it is 80).
    public static func shareURL(ip: String, port: Int, token: String) -> String {
        "http://\(hostPort(ip, port))/?t=\(token)"
    }

    /// "gb.local" or "172.20.10.1:8080": what someone types in the browser.
    public static func hostPort(_ host: String, _ port: Int) -> String {
        port == 80 ? host : "\(host):\(port)"
    }

    /// The name announced on the local network: "gb", then "gb-2", "gb-3"… when taken.
    public static func localHostname(attempt: Int) -> String {
        attempt <= 1 ? "gb.local" : "gb-\(attempt).local"
    }
}
