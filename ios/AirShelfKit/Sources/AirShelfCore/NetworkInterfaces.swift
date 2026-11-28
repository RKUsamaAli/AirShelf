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

    public init(interface: String, ip: String, kind: Kind) {
        self.interface = interface
        self.ip = ip
        self.kind = kind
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
            if let a = classify(interface: name, ip: ip) { result.append(a) }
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

    /// The share link: `http://ip:port/?t=token`.
    public static func shareURL(ip: String, port: Int, token: String) -> String {
        "http://\(ip):\(port)/?t=\(token)"
    }
}
