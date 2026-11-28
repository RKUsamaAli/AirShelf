import SwiftUI
import Photos
import GallerybeamCore

/// One connection: on/off, its QR code, address and PIN, what it shares,
/// who is connected, and resetting or deleting it.
struct ConnectionDetailView: View {
    let connectionID: String
    /// Just created: show a Done button (it's presented as a sheet).
    var isNew = false

    @EnvironmentObject private var store: ConnectionStore
    @EnvironmentObject private var sharing: SharingController
    @EnvironmentObject private var wifi: WiFiDetails
    @Environment(\.dismiss) private var dismiss
    /// Which QR code is showing: 0 = join Wi-Fi, 1 = open the gallery.
    @State private var qrStep = 0
    @State private var name = ""
    @State private var editingItems = false
    @State private var confirmReset = false
    @State private var confirmDelete = false
    @State private var copied = false

    var body: some View {
        Group {
            if let c = store.connection(connectionID) {
                list(c)
            } else {
                Text("This connection was deleted.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(store.connection(connectionID)?.name ?? "Connection")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isNew { Button("Done") { dismiss() } }
            }
        }
        .onAppear { name = store.connection(connectionID)?.name ?? "" }
    }

    private func list(_ c: Connection) -> some View {
        List {
            Section {
                HStack {
                    Text("Name")
                    TextField("Name", text: $name, onCommit: { store.rename(c.id, to: name) })
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(.secondary)
                        .submitLabel(.done)
                }
                Toggle("On", isOn: Binding(get: { c.enabled }, set: { store.setEnabled(c.id, $0) }))
            } footer: {
                Text(c.enabled ? "Anyone with this link or PIN can view and download what it shares." : "Turned off: its link and PIN don't work, and its devices are signed out.")
            }

            if c.enabled { accessSection(c) }

            Section(header: Text("Shared items")) {
                if c.everything {
                    Label("All photos & videos", systemImage: "photo.on.rectangle")
                    Button("Choose specific items instead") { editingItems = true }
                } else {
                    if !c.assetIDs.isEmpty {
                        ThumbnailStrip(assetIDs: c.assetIDs)
                            .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                    }
                    HStack {
                        Text(c.summary)
                        Spacer()
                        Button("Edit") { editingItems = true }
                    }
                }
            }

            if sharing.isSharing {
                let devices = sharing.devices(for: c)
                Section(header: Text("Devices on this connection")) {
                    if devices.isEmpty {
                        Text("No one has connected yet.").foregroundStyle(.secondary)
                    }
                    ForEach(devices) { d in
                        DeviceRow(device: d)
                            .swipeActions {
                                Button("Disconnect", role: .destructive) { sharing.kick(d) }
                            }
                    }
                }
            }

            Section {
                Button("New link and PIN") { confirmReset = true }
                Button("Delete connection", role: .destructive) { confirmDelete = true }
            } footer: {
                Text("A new link and PIN signs out everyone using the old ones.")
            }
        }
        .listStyle(.insetGrouped)
        .sheet(isPresented: $editingItems) {
            AssetPickerSheet(title: c.name, actionTitle: "Save", initial: Set(c.assetIDs)) { ids in
                store.setItems(c.id, Array(ids))
                editingItems = false
            }
        }
        .confirmationDialog("Make a new link and PIN for \(c.name)?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("New link and PIN") { store.resetLink(c.id) }
        }
        .confirmationDialog("Delete \(c.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                store.delete(c.id)
                dismiss()
            }
        } message: {
            Text("Its link and PIN stop working. Your photos are not affected.")
        }
    }

    private func accessSection(_ c: Connection) -> some View {
        Section {
            if sharing.isSharing {
                VStack(spacing: 12) {
                    // Two steps when Wi-Fi details are set: join the network, then open the gallery.
                    // (A QR code holds one thing, so they can't be combined.)
                    if wifi.isConfigured {
                        Picker("QR code", selection: $qrStep) {
                            Text("1  Join Wi-Fi").tag(0)
                            Text("2  Open gallery").tag(1)
                        }
                        .pickerStyle(.segmented)
                    }
                    let showWiFi = wifi.isConfigured && qrStep == 0
                    QRCodeView(text: showWiFi ? WiFiQR.payload(ssid: wifi.name, password: wifi.password) : sharing.link(for: c))
                        .frame(width: 184, height: 184)
                        .padding(12)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.08)))
                        .accessibilityLabel(showWiFi ? "QR code to join \(wifi.name)" : "QR code for \(c.name)")
                    Text(showWiFi ? "Scan to join “\(wifi.name)”, then switch to step 2" : "Scan with the other device's camera to open the gallery")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    if showWiFi {
                        Button("Next: open gallery") { qrStep = 1 }
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowSeparator(.hidden)
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Or open").font(.caption).foregroundStyle(.secondary)
                    Text(sharing.address).font(.system(.body, design: .monospaced))
                }
                Spacer()
                if sharing.isSharing {
                    Button {
                        UIPasteboard.general.string = sharing.link(for: c)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(copied ? "Copied" : "Copy the full link")
                }
            }
            HStack {
                Text("PIN").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(c.pin.map(String.init).joined(separator: " "))
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .accessibilityLabel("PIN \(c.pin.map(String.init).joined(separator: " "))")
            }
        } header: {
            Text("Access")
        } footer: {
            if !sharing.isSharing { Text("Start sharing to use this link. The PIN stays the same.") }
        }
    }
}

/// A row of thumbnails of a connection's items.
private struct ThumbnailStrip: View {
    let assetIDs: [String]
    @State private var assets: [PHAsset] = []

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                if assets.isEmpty {
                    ForEach(0..<min(assetIDs.count, 6), id: \.self) { _ in
                        SkeletonBlock(cornerRadius: 6).frame(width: 64, height: 64)
                    }
                }
                ForEach(assets, id: \.localIdentifier) { a in
                    AssetThumbnail(asset: a, side: 64)
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
        }
        .frame(height: 64)
        .onAppear {
            let fetch = PHAsset.fetchAssets(withLocalIdentifiers: Array(assetIDs.prefix(30)), options: nil)
            var list: [PHAsset] = []
            fetch.enumerateObjects { a, _, _ in list.append(a) }
            assets = list
        }
    }
}
