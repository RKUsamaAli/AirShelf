import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var sharing: SharingController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    AppMark(size: 64)
                    Text("AirShelf")
                        .font(.largeTitle.bold())
                    Text("Show your photos and videos on any screen nearby, in a web browser. No internet, no cloud, no accounts.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 40)

                VStack(alignment: .leading, spacing: 20) {
                    Step(icon: "personalhotspot", title: "Turn on Personal Hotspot",
                         text: "Other devices join your iPhone's Wi-Fi. Being on the same Wi-Fi network works too.")
                    Step(icon: "play.circle", title: "Tap Start Sharing",
                         text: "AirShelf shows a QR code, a link and a PIN.")
                    Step(icon: "qrcode.viewfinder", title: "Open it on the other device",
                         text: "Scan the QR code or type the link. Photos open full size and videos stream with seeking.")
                    Step(icon: "lock.shield", title: "Private by design",
                         text: "Nothing leaves your local network. Every session has a new link and PIN, and only works while AirShelf is open.")
                }

                VStack(spacing: 12) {
                    Button {
                        Task {
                            await sharing.requestPhotoAccess()
                            settings.hasOnboarded = true
                        }
                    } label: {
                        Text("Allow Photo Access")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Text("AirShelf only reads your library. It never changes or uploads anything.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 48)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct Step: View {
    let icon: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary)
            }
        }
    }
}

/// The app's mark: three shelves.
struct AppMark: View {
    var size: CGFloat = 44

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
            .fill(Color.accentColor)
            .frame(width: size, height: size)
            .overlay(
                VStack(spacing: size * 0.09) {
                    Capsule().frame(width: size * 0.32, height: size * 0.08)
                    Capsule().frame(width: size * 0.45, height: size * 0.08)
                    Capsule().frame(width: size * 0.58, height: size * 0.08)
                }
                .foregroundColor(.white)
            )
            .accessibilityHidden(true)
    }
}
