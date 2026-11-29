import SwiftUI

@main
struct GallerybeamApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var settings: AppSettings
    @StateObject private var store: ConnectionStore
    @StateObject private var sharing: SharingController
    @StateObject private var wifi = WiFiDetails()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let settings = AppSettings()
        #if DEBUG
        let store = ConnectionStore(persist: DemoScreen.requested == nil)
        #else
        let store = ConnectionStore()
        #endif
        _settings = StateObject(wrappedValue: settings)
        _store = StateObject(wrappedValue: store)
        _sharing = StateObject(wrappedValue: SharingController(settings: settings, store: store))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(store)
                .environmentObject(sharing)
                .environmentObject(wifi)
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
            MainTabs()
        } else {
            OnboardingView()
        }
    }
}

/// Share (status and connections), Library (pick what to share), Settings.
struct MainTabs: View {
    @State var tab: Tab = .share

    enum Tab: Hashable { case share, library, settings }

    var body: some View {
        TabView(selection: $tab) {
            HomeView()
                .tabItem { Label("Share", systemImage: "dot.radiowaves.left.and.right") }
                .tag(Tab.share)
            LibraryView()
                .tabItem { Label("Library", systemImage: "photo.on.rectangle") }
                .tag(Tab.library)
            NavigationView { SettingsView() }
                .navigationViewStyle(.stack)
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
    }
}

#if DEBUG
/// Screens for App Store-style screenshots, picked with a launch argument:
/// `-demoScreen sharing` (and `-appearance dark`). Debug builds only.
enum DemoScreen: String {
    case onboarding, wifi, home, sharing, connection, library, devices, settings, about

    static var requested: DemoScreen? {
        UserDefaults.standard.string(forKey: "demoScreen").flatMap(DemoScreen.init(rawValue:))
    }
}

private struct DemoRoot: View {
    let screen: DemoScreen
    @EnvironmentObject private var sharing: SharingController

    var body: some View {
        content
            .onAppear { sharing.loadDemo(sharing: [.sharing, .connection, .devices].contains(screen)) }
    }

    @ViewBuilder private var content: some View {
        switch screen {
        case .onboarding: OnboardingView()
        case .wifi: NavigationView { WiFiSetupView(onFinish: {}, isOnboarding: true) }.navigationViewStyle(.stack)
        case .home, .sharing: MainTabs(tab: .share)
        case .library: MainTabs(tab: .library)
        case .settings: MainTabs(tab: .settings)
        case .connection: NavigationView { ConnectionDetailView(connectionID: "ali") }.navigationViewStyle(.stack)
        case .devices: NavigationView { DevicesView() }.navigationViewStyle(.stack)
        case .about: NavigationView { AboutView() }.navigationViewStyle(.stack)
        }
    }
}
#endif
