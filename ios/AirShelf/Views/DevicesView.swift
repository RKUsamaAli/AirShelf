import SwiftUI
import AirShelfCore

struct DevicesView: View {
    @EnvironmentObject private var sharing: SharingController

    var body: some View {
        List {
            if sharing.devices.isEmpty {
                Section {
                    Text(sharing.isSharing ? "No one has connected yet." : "Start sharing to see connected devices.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section(footer: Text("Disconnecting a device signs it out and blocks it until you stop and start sharing again.")) {
                    ForEach(sharing.devices) { device in
                        DeviceRow(device: device)
                            .swipeActions {
                                Button("Disconnect", role: .destructive) { sharing.kick(device) }
                            }
                            .contextMenu {
                                Button(role: .destructive) { sharing.kick(device) } label: {
                                    Label("Disconnect", systemImage: "xmark.circle")
                                }
                            }
                    }
                }
            }
        }
        .navigationTitle("Connected devices")
    }
}

private struct DeviceRow: View {
    let device: ConnectedDevice

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .frame(width: 34)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name).font(.body.weight(.semibold))
                Text("\(ByteCountFormatter.string(fromByteCount: device.bytesSent, countStyle: .file)) sent · \(device.requests) requests")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(lastSeen)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let ip = device.ip {
                Text(ip)
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }

    private var symbol: String {
        if device.name.hasPrefix("iPad") { return "ipad" }
        if device.name.hasPrefix("iPhone") || device.name.hasPrefix("Android phone") { return "iphone" }
        if device.name.hasPrefix("TV") { return "tv" }
        if device.name.hasPrefix("Android tablet") { return "ipad.landscape" }
        return "laptopcomputer"
    }

    private var lastSeen: String {
        let s = Int(Date().timeIntervalSince(device.lastSeen))
        if s < 10 { return "Active now" }
        if s < 60 { return "Active \(s) s ago" }
        return "Active \(s / 60) min ago"
    }
}
