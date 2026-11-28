import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var sharing: SharingController
    @EnvironmentObject private var wifi: WiFiDetails
    @State private var portText = ""
    @State private var editingWiFi = false

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(v) (\(b))"
    }

    var body: some View {
        Form {
            Section(header: Text("Appearance")) {
                Picker("Appearance", selection: $settings.appearance) {
                    ForEach(AppSettings.Appearance.allCases) { a in Text(a.label).tag(a) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section(header: Text("Wi-Fi QR code"),
                    footer: Text("Shows a “Join Wi-Fi” QR code before each connection's link, so guests join and open the gallery with two scans.")) {
                Button {
                    editingWiFi = true
                } label: {
                    HStack {
                        Text("Network").foregroundColor(.primary)
                        Spacer()
                        Text(wifi.isConfigured ? wifi.name : "Set up").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
            }

            Section(header: Text("Sharing"),
                    footer: Text(sharing.isSharing ? "Port and quality changes apply the next time you start sharing." : "Sharing stops by itself when no one has used it for this long.")) {
                HStack {
                    Text("Port")
                    Spacer()
                    TextField("80", text: $portText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(.secondary)
                        .frame(width: 90)
                        .onSubmit(commitPort)
                }
                Picker("Stop when idle", selection: $settings.idleTimeoutMinutes) {
                    ForEach(AppSettings.idleChoices, id: \.self) { m in
                        Text(m == 0 ? "Never" : "After \(m) min").tag(m)
                    }
                }
            }

            Section(header: Text("Background"),
                    footer: Text(settings.keepSharingInBackground
                                 ? "Sharing keeps running when you switch apps or lock the phone, until you stop it or it's idle. Uses more battery."
                                 : "When you switch apps, sharing continues for about 30 seconds, then pauses until you come back.")) {
                Toggle("Keep sharing in the background", isOn: $settings.keepSharingInBackground)
            }

            Section(header: Text("Photos and videos"),
                    footer: Text("Chrome, Firefox and Windows can't show HEIC photos or HEVC videos. Gallerybeam converts them for those browsers only; Safari gets the originals.")) {
                Picker("Thumbnail quality", selection: $settings.thumbnailQuality) {
                    ForEach(AppSettings.ThumbnailQuality.allCases) { q in Text(q.label).tag(q) }
                }
                Toggle("Convert for other browsers", isOn: $settings.autoConvert)
                Toggle("Include Hidden album", isOn: $settings.includeHidden)
            }

            Section {
                NavigationLink(destination: AboutView()) {
                    Label("About Gallerybeam", systemImage: "info.circle")
                }
                HStack {
                    Text("Version")
                    Spacer()
                    Text(version).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Settings")
        .sheet(isPresented: $editingWiFi) {
            NavigationView { WiFiSetupView(onFinish: { editingWiFi = false }) }
        }
        .onAppear { portText = String(settings.port) }
        .onDisappear(perform: commitPort)
    }

    private func commitPort() {
        if let p = Int(portText), (1...65535).contains(p) {
            settings.port = p
        } else {
            portText = String(settings.port)
        }
    }
}
