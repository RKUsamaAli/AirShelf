import SwiftUI
import UIKit

/// A TV connected with AirPlay Screen Mirroring or an HDMI cable.
///
/// Instead of mirroring the phone's screen, Gallerybeam shows the photo you're
/// viewing full screen on the TV (the phone stays your remote). Videos use
/// AirPlay video playback instead (see `Playback`).
@MainActor
final class ExternalDisplay: ObservableObject {
    static let shared = ExternalDisplay()

    @Published private(set) var isConnected = false
    /// The photo to show on the TV; nil shows a waiting screen.
    @Published var image: UIImage?

    fileprivate func connected(_ on: Bool) {
        isConnected = on
        if !on { image = nil }
    }
}

/// Hands TV scenes to `ExternalSceneDelegate`. Everything else stays with SwiftUI.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        if Self.isExternal(session.role) { config.delegateClass = ExternalSceneDelegate.self }
        return config
    }

    static func isExternal(_ role: UISceneSession.Role) -> Bool {
        if #available(iOS 16.0, *) { return role == .windowExternalDisplayNonInteractive }
        return role == .windowExternalDisplay
    }
}

@MainActor
final class ExternalSceneDelegate: NSObject, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: windowScene)
        let host = UIHostingController(rootView: ExternalDisplayView(display: .shared))
        host.view.backgroundColor = .black
        w.rootViewController = host
        w.isHidden = false
        window = w
        ExternalDisplay.shared.connected(true)
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        window = nil
        ExternalDisplay.shared.connected(false)
    }
}

/// What the TV shows.
struct ExternalDisplayView: View {
    @ObservedObject var display: ExternalDisplay

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image = display.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .id(ObjectIdentifier(image))
            } else {
                VStack(spacing: 18) {
                    AppMark(size: 96)
                    (Text("Gallery").foregroundColor(.white) + Text("beam").foregroundColor(Color("BrandViolet")))
                        .font(.system(size: 44, weight: .bold))
                    Text("Open a photo in Gallerybeam on your iPhone to show it here.")
                        .font(.title3)
                        .foregroundColor(.white.opacity(0.7))
                }
            }
        }
        .animation(.easeInOut(duration: 0.35), value: display.image.map(ObjectIdentifier.init))
    }
}
