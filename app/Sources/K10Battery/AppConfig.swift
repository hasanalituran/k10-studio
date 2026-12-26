import Foundation
import K10BatteryCore

enum AppConfig {
    static let bundleIdentifier = "dev.hasanalituran.k10battery"
    static let logSubsystem = "dev.hasanalituran.k10battery"
    static let inputMonitoringSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
    )!
    /// System-wide HID idle time required before an automatic refresh. Must stay below the
    /// keyboard's auto-sleep onset (manual: 10 min) so the module can auto-reattach.
    /// Low battery (25% or below) uses the shortened 2-minute threshold from IdleRefreshGate.
    static let idleRefreshDelay: TimeInterval = IdleRefreshGate.defaultIdleThreshold
    /// Grace period before a disconnect notification fires; absorbs refresh/Keep Awake restarts.
    static let disconnectNotificationDelay: TimeInterval = 60
    /// Periodic zero-drop live battery refresh interval while the keyboard is connected.
    static let autoRefreshInterval: TimeInterval = 60
    /// Largest UserDefaults JSON blob (battery history / alert policy) decoded at launch.
    static let maxStoredJSONBytes = 1_048_576

    enum DefaultsKey {
        static let lastPercent = "lastPercent"
        static let lastUpdated = "lastUpdated"
        static let lastSeen = "lastSeen"
        static let appearance = "appearance"
        static let lowBatteryNotifications = "lowBatteryNotificationsEnabled"
        static let disconnectNotifications = "disconnectNotificationsEnabled"
        static let menuBarDisplayMode = "menuBarDisplayMode"
        static let alertPolicy = "batteryAlertPolicy"
        static let history = "batteryHistory"
        static let keepAwakeAutoSleep = "keepAwakeAutoSleep"
        static let keepAwakeTimerMode = "keepAwakeTimerMode"
    }
}
