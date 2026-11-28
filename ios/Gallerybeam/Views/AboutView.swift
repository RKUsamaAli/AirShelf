import SwiftUI

struct AboutView: View {
    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(v) (\(b))"
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    AppMark(size: 56)
                    VStack(alignment: .leading) {
                        Text("Gallerybeam").font(.title2.bold())
                        Text("Version \(version)").foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }
            Section {
                Label("Free for everyone. No accounts, no ads, no size limits.", systemImage: "gift")
                Label("No data leaves your network. There is no Gallerybeam server; your iPhone is the server.", systemImage: "lock.shield")
                Label("Read-only. Browsers can view and download, never change or delete.", systemImage: "eye")
            }
            Section(header: Text("How it works")) {
                Text("While sharing, Gallerybeam runs a small web server on your iPhone. Devices on your Personal Hotspot or Wi-Fi open the link and browse your library in their browser. Each session gets a new random link and PIN.")
                    .font(.subheadline)
            }
        }
        .navigationTitle("About")
    }
}
