import SwiftUI
import Photos
import GallerybeamCore

struct HomeView: View {
    @EnvironmentObject private var sharing: SharingController
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        NavigationView {
            Group {
                if sharing.isSharing {
                    SharingList()
                } else {
                    IdleList()
                }
            }
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Gallerybeam")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink(destination: SettingsView()) {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}

// MARK: - Not sharing

private struct IdleList: View {
    @EnvironmentObject private var sharing: SharingController

    var body: some View {
        List {
            Section {
                StatusHeader(
                    symbol: "photo.on.rectangle",
                    title: "Not sharing",
                    detail: "Your photos stay private until you start sharing.",
                    tint: .secondary)
            }

            if let notice = sharing.notice {
                Section {
                    Label(notice, systemImage: "moon.zzz")
                        .font(.subheadline)
                }
            }
            AccessNotice()

            if case .failed(let message) = sharing.state {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
            }

            Section(header: Text("How it works"),
                    footer: Text("On the same Wi-Fi network already? That works too, no hotspot needed.")) {
                StepRow(number: 1, title: "Turn on Personal Hotspot",
                        detail: "Settings › Personal Hotspot › Allow Others to Join.")
                StepRow(number: 2, title: "Join it from the other device",
                        detail: "A laptop, tablet, TV or another phone.")
                StepRow(number: 3, title: "Start sharing and scan the code",
                        detail: "Photos and videos open in any web browser.")
            }

            Section {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: {
                    Label("Open Settings", systemImage: "arrow.up.forward.app")
                }
            }
        }
        .listStyle(.insetGrouped)
        .safeAreaInset(edge: .bottom) {
            BottomAction {
                Button {
                    Task { await sharing.start() }
                } label: {
                    Text(sharing.state == .starting ? "Starting…" : "Start Sharing")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(sharing.state == .starting)
            }
        }
    }
}

// MARK: - Sharing

private struct SharingList: View {
    @EnvironmentObject private var sharing: SharingController
    @EnvironmentObject private var settings: AppSettings
    @State private var copied = false

    var body: some View {
        List {
            Section {
                StatusHeader(symbol: "dot.radiowaves.left.and.right", title: "Sharing",
                             detail: sinceText, tint: Color.accentColor)
            }

            Section {
                VStack(spacing: 14) {
                    if let link = sharing.link {
                        QRCodeView(text: link)
                            .frame(width: 196, height: 196)
                            .padding(12)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.08)))
                            .accessibilityLabel("QR code for the sharing link")
                        Text("Scan with the other device's camera")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .listRowSeparator(.hidden)

                if let link = sharing.link {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Or type this address")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(shortLink(link))
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                        }
                        Spacer()
                        Button {
                            UIPasteboard.general.string = link
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                        } label: {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(copied ? "Copied" : "Copy the full link")
                    }
                }

                if let pin = sharing.pin {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("PIN")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("Asked for when the address is typed")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Text(pin.map(String.init).joined(separator: " "))
                            .font(.system(size: 28, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .accessibilityLabel("PIN \(pin.map(String.init).joined(separator: " "))")
                    }
                }
            }

            Section(header: Text("Status"),
                    footer: Text("Keep Gallerybeam open with the screen on. iPhone pauses sharing in the background, and resumes it with the same address and PIN when you come back.")) {
                NetworkRow(address: sharing.network)
                NavigationLink(destination: DevicesView()) {
                    HStack {
                        Label("Connected devices", systemImage: "laptopcomputer.and.iphone")
                        Spacer()
                        Text("\(sharing.devices.count)")
                            .foregroundStyle(.secondary)
                    }
                }
                AccessNotice.Row()
            }
        }
        .listStyle(.insetGrouped)
        .safeAreaInset(edge: .bottom) {
            BottomAction {
                Button(role: .destructive) {
                    Task { await sharing.stop() }
                } label: {
                    Text("Stop Sharing")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .controlSize(.large)
            }
        }
    }

    private var sinceText: String {
        guard let start = sharing.startedAt else { return "Ready for devices to connect." }
        let f = DateFormatter()
        f.timeStyle = .short
        return "Since \(f.string(from: start)). Stops by itself when idle."
    }

    /// The address without the long token, easier to read out and type.
    private func shortLink(_ link: String) -> String {
        guard let url = URL(string: link), let host = url.host else { return link }
        return "\(host):\(url.port ?? settings.port)"
    }
}

// MARK: - Pieces

private struct StatusHeader: View {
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
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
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

private struct NetworkRow: View {
    let address: LocalAddress?

    var body: some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer()
            Text(address?.ip ?? "Waiting")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private var title: String {
        switch address?.kind {
        case .hotspot?: return "Personal Hotspot"
        case .wifi?: return "Wi-Fi"
        case .other?: return "Local network"
        case nil: return "No device joined yet"
        }
    }

    private var symbol: String {
        switch address?.kind {
        case .hotspot?: return "personalhotspot"
        case .wifi?: return "wifi"
        default: return "wifi.slash"
        }
    }
}

/// Explains limited or missing photo access, with a way to fix it.
private struct AccessNotice: View {
    @EnvironmentObject private var sharing: SharingController

    var body: some View {
        if sharing.photoAccess == .denied || sharing.photoAccess == .restricted {
            Section {
                Row()
            }
        }
    }

    struct Row: View {
        @EnvironmentObject private var sharing: SharingController

        var body: some View {
            switch sharing.photoAccess {
            case .limited:
                Button(action: openSettings) {
                    Label("Only selected photos are shared. Change in Settings.", systemImage: "photo.on.rectangle.angled")
                        .font(.subheadline)
                }
            case .denied, .restricted:
                Button(action: openSettings) {
                    Label("Gallerybeam can't read your photos. Allow access in Settings.", systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                }
            default:
                EmptyView()
            }
        }

        private func openSettings() {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        }
    }
}

/// A full-width button pinned above the home indicator.
private struct BottomAction<Content: View>: View {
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
