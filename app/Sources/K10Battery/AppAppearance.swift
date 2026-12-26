import AppKit
import Foundation

/// User-selectable appearance for K10 Studio windows, alerts and the status menu.
enum AppAppearance: String, CaseIterable, Equatable {
    case system
    case light
    case dark

    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    /// `nil` follows the macOS system appearance.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    static func load(from defaults: UserDefaults = .standard) -> AppAppearance {
        guard let raw = defaults.string(forKey: AppConfig.DefaultsKey.appearance),
              let value = AppAppearance(rawValue: raw) else {
            return .dark
        }
        return value
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: AppConfig.DefaultsKey.appearance)
    }
}
