import Foundation
import dnssd
import GallerybeamCore

/// Announces "gb.local" on the hotspot and Wi-Fi networks with multicast DNS,
/// so people can type a name instead of an IP address. Macs, iPhones, iPads
/// and Windows 10+ resolve it; Android and many TVs don't, so the QR code and
/// IP address stay available.
///
/// If another device already answers to "gb.local", the name moves to
/// "gb-2.local", then "gb-3.local", and so on.
///
/// All dns_sd calls run on one serial queue; `onNameChange` is called on the
/// main queue.
final class HostnameAdvertiser: @unchecked Sendable {
    /// The current name ("gb.local"), or nil when nothing is announced.
    var onNameChange: ((String?) -> Void)?

    private let queue = DispatchQueue(label: "gallerybeam.hostname")
    private var connection: DNSServiceRef?
    private var attempt = 1
    private var addresses: [LocalAddress] = []

    /// Announces the name on these addresses (hotspot and Wi-Fi). Call again
    /// whenever the addresses change; unchanged addresses are a no-op.
    func update(addresses new: [LocalAddress]) {
        queue.async {
            let usable = new.filter { $0.kind == .hotspot || $0.kind == .wifi }
            guard usable != self.addresses else { return }
            self.addresses = usable
            self.register()
        }
    }

    func stop() {
        queue.async {
            self.tearDown()
            self.addresses = []
            self.attempt = 1
            self.publish(nil)
        }
    }

    // MARK: Private (on `queue`)

    private func tearDown() {
        if let connection { DNSServiceRefDeallocate(connection) } // also removes its records
        connection = nil
    }

    private func register() {
        tearDown()
        guard !addresses.isEmpty else { return publish(nil) }

        var ref: DNSServiceRef?
        guard DNSServiceCreateConnection(&ref) == DNSServiceErrorType(kDNSServiceErr_NoError), let ref else {
            return publish(nil)
        }
        DNSServiceSetDispatchQueue(ref, queue)
        connection = ref

        let name = NetworkInterfaces.localHostname(attempt: attempt)
        let context = Unmanaged.passUnretained(self).toOpaque()
        var registered = 0
        for address in addresses {
            var ip = in_addr()
            guard inet_pton(AF_INET, address.ip, &ip) == 1 else { continue }
            var record: DNSRecordRef?
            let err = withUnsafeBytes(of: &ip) { raw in
                DNSServiceRegisterRecord(ref, &record, DNSServiceFlags(kDNSServiceFlagsUnique),
                                         if_nametoindex(address.interface), name + ".",
                                         UInt16(kDNSServiceType_A), UInt16(kDNSServiceClass_IN),
                                         UInt16(raw.count), raw.baseAddress, 120,
                                         HostnameAdvertiser.reply, context)
            }
            if err == DNSServiceErrorType(kDNSServiceErr_NoError) { registered += 1 }
        }
        publish(registered > 0 ? name : nil)
    }

    /// Called by dns_sd on `queue` once a record is confirmed, or rejected
    /// because another device owns the name.
    private static let reply: DNSServiceRegisterRecordReply = { _, _, _, error, context in
        guard let context else { return }
        let me = Unmanaged<HostnameAdvertiser>.fromOpaque(context).takeUnretainedValue()
        if error == DNSServiceErrorType(kDNSServiceErr_NameConflict) {
            me.nameTaken()
        }
    }

    private func nameTaken() {
        guard attempt < 20 else { return publish(nil) }
        attempt += 1
        register()
    }

    private func publish(_ name: String?) {
        DispatchQueue.main.async { [onNameChange] in onNameChange?(name) }
    }
}
