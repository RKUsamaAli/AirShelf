import SwiftUI
import Photos
import AirShelfCore

struct HomeView: View {
    @EnvironmentObject private var sharing: SharingController
    @EnvironmentObject private var settings: AppSettings
    @State private var copied = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 20) {
                    if let notice = sharing.notice {
                        NoticeCard(text: notice, systemImage: "moon.zzz") { sharing.notice = nil }
                    }
                    if sharing.photoAccess == .limited {
                        NoticeCard(text: "Limited photo access: browsers only see the photos you picked. You can change this in Settings › AirShelf › Photos.",
                                   systemImage: "photo.on.rectangle.angled", action: openSettings)
                    }
                    if sharing.photoAccess == .denied || sharing.photoAccess == .restricted {
                        NoticeCard(text: "AirShelf can't read your photos. Allow access in Settings › AirShelf › Photos.",
                                   systemImage: "exclamationmark.triangle", action: openSettings)
                    }

                    switch sharing.state {
                    case .sharing:
                        sharingCard
                    case .starting:
                        ProgressView("Starting…").padding(40)
                    case .idle, .failed:
                        idleCard
                    }
                }
                .padding(20)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("AirShelf")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    NavigationLink(destination: AboutView()) { Image(systemName: "info.circle") }
                        .accessibilityLabel("About")
                    NavigationLink(destination: SettingsView()) { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: Not sharing

    private var idleCard: some View {
        VStack(spacing: 18) {
            if case .failed(let message) = sharing.state {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HotspotHelp()
            Button {
                Task { await sharing.start() }
            } label: {
                Label("Start Sharing", systemImage: "play.fill")
                    .font(.title3.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    // MARK: Sharing

    private var sharingCard: some View {
        VStack(spacing: 18) {
            NetworkStatus(address: sharing.network)

            if let link = sharing.link {
                QRCodeView(text: link)
                    .frame(width: 230, height: 230)
                    .padding(14)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityLabel("QR code for the sharing link")

                VStack(spacing: 6) {
                    Text("Or open this link")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(displayLink(link))
                        .font(.system(.body, design: .monospaced))
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                    Button {
                        UIPasteboard.general.string = link
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                    } label: {
                        Label(copied ? "Copied" : "Copy full link", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .font(.subheadline)
                }
            }

            if let pin = sharing.pin {
                VStack(spacing: 4) {
                    Text("PIN")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(pin.map(String.init).joined(separator: " "))
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .accessibilityLabel("PIN \(pin.map(String.init).joined(separator: " "))")
                    Text("Needed when someone types the link without the code at the end.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }

            Label("Keep AirShelf open. iPhones pause sharing when the app is in the background or the screen locks.",
                  systemImage: "iphone")
                .font(.footnote)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            NavigationLink(destination: DevicesView()) {
                HStack {
                    Image(systemName: "laptopcomputer.and.iphone")
                    Text("Connected devices")
                    Spacer()
                    Text("\(sharing.devices.count)")
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                }
                .padding(14)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)

            Button(role: .destructive) {
                Task { await sharing.stop() }
            } label: {
                Label("Stop Sharing", systemImage: "stop.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    /// The link without the long token, which is easier to read out.
    private func displayLink(_ link: String) -> String {
        guard let url = URL(string: link), let host = url.host else { return link }
        return "http://\(host):\(url.port ?? settings.port)"
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

private struct NetworkStatus: View {
    let address: LocalAddress?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(address == nil ? Color.orange : Color.green)
            Text(text)
                .font(.subheadline)
            Spacer()
        }
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var icon: String {
        switch address?.kind {
        case .hotspot?: return "personalhotspot"
        case .wifi?: return "wifi"
        default: return "exclamationmark.circle"
        }
    }

    private var text: String {
        switch address?.kind {
        case .hotspot?: return "Sharing over Personal Hotspot (\(address!.ip))"
        case .wifi?: return "Sharing over Wi-Fi (\(address!.ip))"
        case .other?: return "Sharing on \(address!.ip)"
        case nil: return "Waiting for a device to join your hotspot. The link uses the usual hotspot address."
        }
    }
}

private struct HotspotHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Before you start", systemImage: "personalhotspot")
                .font(.headline)
            Text("1. Open Settings › Personal Hotspot and turn on **Allow Others to Join**.\n2. On the other device, join your iPhone's Wi-Fi.\n3. Tap Start Sharing and scan the QR code.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Text("Already on the same Wi-Fi network? That works too, no hotspot needed.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button {
                // iOS has no public link to the Personal Hotspot page; this opens the Settings app.
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            } label: {
                Label("Open Settings", systemImage: "gear")
            }
            .font(.subheadline)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct NoticeCard: View {
    let text: String
    let systemImage: String
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage)
            Text(text)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let action {
                Button(action: action) { Image(systemName: "arrow.up.forward.app") }
                    .accessibilityLabel("Open")
            }
        }
        .padding(12)
        .background(Color.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
