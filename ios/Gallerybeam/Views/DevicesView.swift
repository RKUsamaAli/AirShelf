import SwiftUI
import GallerybeamCore

struct DevicesView: View {
    @EnvironmentObject private var sharing: SharingController
    @EnvironmentObject private var store: ConnectionStore

    var body: some View {
        List {
            if sharing.devices.isEmpty {
                Section {
                    Text(sharing.isSharing ? "No one has connected yet." : "Start sharing to see connected devices.")
                        .foregroundStyle(.secondary)
                }
            } else {
                // One section per connection, so it's clear who sees what.
                ForEach(store.connections) { c in
                    let devices = sharing.devices(for: c)
                    if !devices.isEmpty {
                        Section(header: Text("\(c.name) · \(c.summary)")) {
                            ForEach(devices) { device in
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
                Section(footer: Text("Disconnecting a device signs it out and blocks it until you stop and start sharing again.")) {}
            }
        }
        .navigationTitle("Connected devices")
    }
}

struct DeviceRow: View {
    let device: ConnectedDevice

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .frame(width: 34)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name).font(.body.weight(.semibold))
                Text("\(ByteCountFormatter.string(fromByteCount: device.bytesSent, countStyle: .file)) sent · \(device.ip ?? "unknown address")")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(lastSeen)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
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
