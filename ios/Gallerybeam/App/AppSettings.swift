import Foundation
import SwiftUI

/// User settings, stored in UserDefaults. Changes apply the next time sharing starts.
final class AppSettings: ObservableObject {
    private let defaults: UserDefaults

    @Published var port: Int { didSet { defaults.set(port, forKey: Keys.port) } }
    /// Minutes without any request before sharing stops. 0 = never.
    @Published var idleTimeoutMinutes: Int { didSet { defaults.set(idleTimeoutMinutes, forKey: Keys.idle) } }
    @Published var thumbnailQuality: ThumbnailQuality { didSet { defaults.set(thumbnailQuality.rawValue, forKey: Keys.quality) } }
    @Published var autoConvert: Bool { didSet { defaults.set(autoConvert, forKey: Keys.convert) } }
    @Published var includeHidden: Bool { didSet { defaults.set(includeHidden, forKey: Keys.hidden) } }
    @Published var hasOnboarded: Bool { didSet { defaults.set(hasOnboarded, forKey: Keys.onboarded) } }
    @Published var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) } }
    /// Keep the server running after leaving the app (see BackgroundKeeper). Off by default.
    @Published var keepSharingInBackground: Bool { didSet { defaults.set(keepSharingInBackground, forKey: Keys.background) } }

    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var label: String {
            switch self {
            case .system: return "System"
            case .light: return "Light"
            case .dark: return "Dark"
            }
        }
        /// nil follows the system setting.
        var colorScheme: ColorScheme? {
            switch self {
            case .system: return nil
            case .light: return .light
            case .dark: return .dark
            }
        }
    }

    enum ThumbnailQuality: String, CaseIterable, Identifiable {
        case low, medium, high
        var id: String { rawValue }
        var label: String {
            switch self {
            case .low: return "Low (faster)"
            case .medium: return "Medium"
            case .high: return "High"
            }
        }
        var jpegQuality: Double {
            switch self {
            case .low: return 0.55
            case .medium: return 0.72
            case .high: return 0.88
            }
        }
    }

    private enum Keys {
        static let port = "port"
        static let idle = "idleTimeoutMinutes"
        static let quality = "thumbnailQuality"
        static let convert = "autoConvert"
        static let hidden = "includeHidden"
        static let onboarded = "hasOnboarded"
        static let appearance = "appearance"
        static let background = "keepSharingInBackground"
    }

    /// The standard web port, so nobody has to type one. Falls back to 8080 if unavailable.
    static let defaultPort = 80
    static let idleChoices = [0, 10, 30, 60, 120]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Keys.port: Self.defaultPort,
            Keys.idle: 30,
            Keys.quality: ThumbnailQuality.medium.rawValue,
            Keys.convert: true,
            Keys.hidden: false,
            Keys.onboarded: false,
            Keys.appearance: Appearance.system.rawValue,
            Keys.background: false,
        ])
        let p = defaults.integer(forKey: Keys.port)
        port = (1...65535).contains(p) ? p : Self.defaultPort
        idleTimeoutMinutes = max(0, defaults.integer(forKey: Keys.idle))
        thumbnailQuality = ThumbnailQuality(rawValue: defaults.string(forKey: Keys.quality) ?? "") ?? .medium
        autoConvert = defaults.bool(forKey: Keys.convert)
        includeHidden = defaults.bool(forKey: Keys.hidden)
        hasOnboarded = defaults.bool(forKey: Keys.onboarded)
        appearance = Appearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        keepSharingInBackground = defaults.bool(forKey: Keys.background)
    }
}
