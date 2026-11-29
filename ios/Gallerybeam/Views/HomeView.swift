import SwiftUI
import Photos
import GallerybeamCore

/// The Share tab: is sharing on, the address to type, and the connections.
struct HomeView: View {
    @EnvironmentObject private var sharing: SharingController
    @EnvironmentObject private var store: ConnectionStore
    @EnvironmentObject private var wifi: WiFiDetails
    @State private var picking = false
    @State private var settingUpWiFi = false
    @State private var created: Connection?

    var body: some View {
        NavigationView {
            List {
                statusSection
                if let notice = sharing.notice {
                    Section { Label(notice, systemImage: "moon.zzz").font(.subheadline) }
                }
                if case .failed(let message) = sharing.state {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                }
                AccessNotice()
                if !wifi.isConfigured {
                    Section {
                        Button { settingUpWiFi = true } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "qrcode").font(.title3).foregroundStyle(Color("BrandViolet"))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Let guests join in one scan").font(.body.weight(.medium)).foregroundColor(.primary)
                                    Text("Add your Wi-Fi name and password for a “Join Wi-Fi” QR code.")
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                    }
                }
                if sharing.isSharing { addressSection }
                connectionsSection
                tvSection
                if !sharing.isSharing { howItWorks }
            }
            .listStyle(.insetGrouped)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { BrandTitle() } }
            .safeAreaInset(edge: .bottom) { startStop }
            .sheet(isPresented: $picking) {
                AssetPickerSheet(title: "New connection", actionTitle: "Next") { ids in
                    picking = false
                    created = store.add(name: Self.suggestedName(store), assetIDs: Array(ids))
                }
            }
            .sheet(item: $created) { c in
                NavigationView { ConnectionDetailView(connectionID: c.id, isNew: true) }
            }
            .background(EmptyView().sheet(isPresented: $settingUpWiFi) {
                NavigationView { WiFiSetupView(onFinish: { settingUpWiFi = false }) }
            })
        }
        .navigationViewStyle(.stack)
    }

    // MARK: Sections

    private var statusSection: some View {
        Section {
            StatusHeader(
                symbol: sharing.isSharing ? "dot.radiowaves.left.and.right" : "photo.on.rectangle",
                title: sharing.isSharing ? "Sharing" : "Not sharing",
                detail: sharing.isSharing ? sinceText : "Your photos stay private until you start sharing.",
                tint: sharing.isSharing ? Color.accentColor : .secondary)
        }
    }

    private var addressSection: some View {
        Section(header: Text("Open in a browser"),
                footer: Text("Type the address on a device on the same network, then enter that connection's PIN. Or scan a connection's QR code, which works on every device.")) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sharing.address)
                        .font(.system(.title3, design: .monospaced).weight(.semibold))
                        .textSelection(.enabled)
                    if sharing.hostname != nil {
                        Text("or \(NetworkInterfaces.hostPort(sharing.ip, sharing.port))")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: networkSymbol)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(networkLabel)
            }
            NavigationLink(destination: DevicesView()) {
                HStack {
                    Label("Connected devices", systemImage: "laptopcomputer.and.iphone")
                    Spacer()
                    Text("\(sharing.devices.count)").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var connectionsSection: some View {
        Section(header: Text("Connections"),
                footer: Text("Each connection has its own link and PIN, and shows only what you chose for it.")) {
            ForEach(store.connections) { c in
                NavigationLink(destination: ConnectionDetailView(connectionID: c.id)) {
                    ConnectionRow(connection: c, devices: sharing.devices(for: c).count, live: sharing.isSharing)
                }
            }
            Menu {
                Button {
                    picking = true
                } label: {
                    Label("Choose photos and videos…", systemImage: "checkmark.circle")
                }
                Button {
                    created = store.add(name: Self.suggestedName(store), assetIDs: [], everything: true)
                } label: {
                    Label("Everything", systemImage: "photo.on.rectangle")
                }
            } label: {
                Label("New connection", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
        }
    }

    /// Two ways onto a big screen: AirPlay where the TV has it, the browser everywhere else.
    private var tvSection: some View {
        Section(header: Text("Show on a TV")) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "airplayvideo").font(.title3).foregroundStyle(Color("BrandViolet")).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("TV with AirPlay").font(.body.weight(.medium))
                    Text("Apple TV and most newer smart TVs. Open a video or make a slideshow in Library, then tap AirPlay. It keeps playing when your iPhone is locked.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "globe").font(.title3).foregroundStyle(Color("BrandViolet")).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Any screen with a browser").font(.body.weight(.medium))
                    Text("Start sharing, then open \(sharing.isSharing ? sharing.address : "gb.local") or scan a QR code. Keep Gallerybeam open, or use Save offline on that screen first.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var howItWorks: some View {
        Section(header: Text("How it works"),
                footer: Text("On the same Wi-Fi network already? That works too, no hotspot needed.")) {
            StepRow(number: 1, title: "Turn on Personal Hotspot",
                    detail: "Settings › Personal Hotspot › Allow Others to Join.")
            StepRow(number: 2, title: "Join it from the other device",
                    detail: "A laptop, tablet, TV or another phone.")
            StepRow(number: 3, title: "Start sharing",
                    detail: "Open gb.local in a browser, or scan a connection's QR code.")
        }
    }

    private var startStop: some View {
        BottomAction {
            if sharing.isSharing {
                Button(role: .destructive) {
                    Task { await sharing.stop() }
                } label: {
                    Text("Stop Sharing").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .controlSize(.large)
            } else {
                Button {
                    Task { await sharing.start() }
                } label: {
                    HStack(spacing: 10) {
                        if sharing.state == .starting {
                            ProgressView().tint(.white)
                        }
                        Text(sharing.state == .starting ? "Starting…" : "Start Sharing")
                    }
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(sharing.state == .starting)
            }
        }
    }

    // MARK: Helpers

    private var sinceText: String {
        guard let start = sharing.startedAt else { return "Ready for devices to connect." }
        let f = DateFormatter()
        f.timeStyle = .short
        return "Since \(f.string(from: start)). Keep Gallerybeam open with the screen on."
    }

    private var networkSymbol: String {
        switch sharing.network?.kind {
        case .hotspot?: return "personalhotspot"
        case .wifi?: return "wifi"
        default: return "wifi.slash"
        }
    }

    private var networkLabel: String {
        switch sharing.network?.kind {
        case .hotspot?: return "Personal Hotspot"
        case .wifi?: return "Wi-Fi"
        default: return "No device joined yet"
        }
    }

    static func suggestedName(_ store: ConnectionStore) -> String {
        var n = store.connections.count + 1
        while store.connections.contains(where: { $0.name == "Connection \(n)" }) { n += 1 }
        return "Connection \(n)"
    }
}

// MARK: - Pieces

struct ConnectionRow: View {
    let connection: Connection
    let devices: Int
    let live: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: connection.everything ? "photo.on.rectangle" : "person.crop.rectangle")
                .font(.title3)
                .foregroundStyle(connection.enabled ? Color.accentColor : .secondary)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(connection.name).font(.body.weight(.medium))
                Text(subtitle).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(connection.enabled ? "On" : "Off")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .foregroundStyle(connection.enabled ? Color.accentColor : .secondary)
                .background((connection.enabled ? Color.accentColor : Color.secondary).opacity(0.12), in: Capsule())
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        var parts = [connection.summary, "PIN \(connection.pin)"]
        if live && devices > 0 { parts.append(devices == 1 ? "1 device" : "\(devices) devices") }
        return parts.joined(separator: " · ")
    }
}

struct StatusHeader: View {
    let symbol: String
    let title: String
    let detail: String
    let tint: Color

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title2.weight(.medium))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.semibold))
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct StepRow: View {
    let number: Int
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 24, height: 24)
                .background(Color.accentColor.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Explains limited or missing photo access, with a way to fix it.
private struct AccessNotice: View {
    @EnvironmentObject private var sharing: SharingController

    var body: some View {
        switch sharing.photoAccess {
        case .limited:
            Section {
                Button(action: openSettings) {
                    Label("Only selected photos are available. Change in Settings.", systemImage: "photo.on.rectangle.angled")
                        .font(.subheadline)
                }
            }
        case .denied, .restricted:
            Section {
                Button(action: openSettings) {
                    Label("Gallerybeam can't read your photos. Allow access in Settings.", systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                }
            }
        default:
            EmptyView()
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

/// A full-width button pinned above the home indicator.
struct BottomAction<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(.bar)
    }
}
