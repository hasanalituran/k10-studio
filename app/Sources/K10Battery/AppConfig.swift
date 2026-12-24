import Foundation

enum AppConfig {
    static let bundleIdentifier = "dev.hasanalituran.k10battery"
    static let logSubsystem = "dev.hasanalituran.k10battery"
    static let inputMonitoringSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
    )!
    /// System-wide HID idle time required before an automatic refresh. Must stay below the
    /// keyboard's auto-sleep onset (manual: 10 min) so the module can auto-reattach.
    static let idleRefreshDelay: TimeInterval = 300

    enum DefaultsKey {
        static let lastPercent = "lastPercent"
        static let lastUpdated = "lastUpdated"
    }
}
