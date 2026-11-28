import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var sharing: SharingController
    @State private var portText = ""

    var body: some View {
        Form {
            if sharing.isSharing {
                Section {
                    Label("Changes apply the next time you start sharing.", systemImage: "info.circle")
                        .font(.footnote)
                }
            }

            Section(header: Text("Sharing"), footer: Text("Sharing stops by itself when no one has used it for this long.")) {
                HStack {
                    Text("Port")
                    Spacer()
                    TextField("8080", text: $portText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 90)
                        .onSubmit(commitPort)
                }
                Picker("Stop when idle", selection: $settings.idleTimeoutMinutes) {
                    ForEach(AppSettings.idleChoices, id: \.self) { m in
                        Text(m == 0 ? "Never" : "After \(m) min").tag(m)
                    }
                }
            }

            Section(header: Text("Library")) {
                Toggle("Include hidden album", isOn: $settings.includeHidden)
            }

            Section(header: Text("Quality"),
                    footer: Text("Converts HEIC photos to JPEG and HEVC videos to H.264 for browsers that can't show them (Chrome, Firefox, Windows). Safari gets the originals.")) {
                Picker("Thumbnails", selection: $settings.thumbnailQuality) {
                    ForEach(AppSettings.ThumbnailQuality.allCases) { q in Text(q.label).tag(q) }
                }
                Toggle("Convert formats automatically", isOn: $settings.autoConvert)
            }
        }
        .navigationTitle("Settings")
        .onAppear { portText = String(settings.port) }
        .onDisappear(perform: commitPort)
    }

    private func commitPort() {
        if let p = Int(portText), (1024...65535).contains(p) {
            settings.port = p
        } else {
            portText = String(settings.port)
        }
    }
}
