import SwiftUI

@main
struct GallerybeamApp: App {
    @StateObject private var settings: AppSettings
    @StateObject private var sharing: SharingController
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let settings = AppSettings()
        _settings = StateObject(wrappedValue: settings)
        _sharing = StateObject(wrappedValue: SharingController(settings: settings))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(sharing)
                .tint(Color("AccentColor"))
                .preferredColorScheme(settings.appearance.colorScheme)
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .background:
                sharing.didEnterBackground()
            case .active:
                Task { await sharing.didBecomeActive() }
            default:
                break
            }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var sharing: SharingController

    var body: some View {
        #if DEBUG
        if let screen = DemoScreen.requested {
            DemoRoot(screen: screen)
        } else {
            main
        }
        #else
        main
        #endif
    }

    @ViewBuilder private var main: some View {
        if settings.hasOnboarded {
            HomeView()
        } else {
            OnboardingView()
        }
    }
}

#if DEBUG
/// Screens for App Store-style screenshots, picked with a launch argument:
/// `-demoScreen sharing` (and `-appearance dark`). Debug builds only.
enum DemoScreen: String {
    case onboarding, home, sharing, devices, settings, about

    static var requested: DemoScreen? {
        UserDefaults.standard.string(forKey: "demoScreen").flatMap(DemoScreen.init(rawValue:))
    }
}

private struct DemoRoot: View {
    let screen: DemoScreen
    @EnvironmentObject private var sharing: SharingController

    var body: some View {
        content
            .onAppear { sharing.loadDemo(sharing: [.sharing, .devices].contains(screen)) }
    }

    @ViewBuilder private var content: some View {
        switch screen {
        case .onboarding: OnboardingView()
        case .home, .sharing: HomeView()
        case .devices: NavigationView { DevicesView() }.navigationViewStyle(.stack)
        case .settings: NavigationView { SettingsView() }.navigationViewStyle(.stack)
        case .about: NavigationView { AboutView() }.navigationViewStyle(.stack)
        }
    }
}
#endif
