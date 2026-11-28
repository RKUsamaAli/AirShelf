import SwiftUI

@main
struct AirShelfApp: App {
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

    var body: some View {
        if settings.hasOnboarded {
            HomeView()
        } else {
            OnboardingView()
        }
    }
}
