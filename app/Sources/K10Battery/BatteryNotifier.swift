import Foundation
import K10BatteryCore
import UserNotifications
import os

/// UserNotifications wrapper for low-battery and disconnect notifications. Notifications use
/// the default interruption level, so Focus modes are respected by the system.
final class BatteryNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let categoryIdentifier = "K10_BATTERY_ALERT"
    static let refreshActionIdentifier = "K10_REFRESH_NOW"
    static let disconnectIdentifier = "k10-disconnect-alert"

    var onRefreshNow: (() -> Void)?
    var onAuthorizationChange: ((Bool) -> Void)?

    private let log = Logger(subsystem: AppConfig.logSubsystem, category: "notifications")
    private let center = UNUserNotificationCenter.current()
    private(set) var isAuthorized = false

    func configure() {
        center.delegate = self
        let refresh = UNNotificationAction(identifier: Self.refreshActionIdentifier, title: "Refresh Now", options: [])
        let category = UNNotificationCategory(
            identifier: Self.categoryIdentifier,
            actions: [refresh],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }

    func refreshAuthorization() {
        center.getNotificationSettings { [weak self] settings in
            let granted = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            DispatchQueue.main.async {
                guard let self else { return }
                let changed = granted != self.isAuthorized
                self.isAuthorized = granted
                if changed { self.onAuthorizationChange?(granted) }
            }
        }
    }

    /// Asks for alert + sound permission the first time it is needed.
    func requestAuthorizationIfNeeded() {
        center.getNotificationSettings { [weak self] settings in
            guard let self else { return }
            switch settings.authorizationStatus {
            case .notDetermined:
                self.center.requestAuthorization(options: [.alert, .sound]) { granted, error in
                    DispatchQueue.main.async {
                        if let error {
                            self.log.error("notification authorization failed: \(error.localizedDescription, privacy: .public)")
                        }
                        let changed = granted != self.isAuthorized
                        self.isAuthorized = granted
                        if changed { self.onAuthorizationChange?(granted) }
                    }
                }
            default:
                self.refreshAuthorization()
            }
        }
    }

    func postBatteryAlert(_ alert: BatteryAlertKind, percent: Int) {
        let content = alert.content(percent: percent)
        let notification = UNMutableNotificationContent()
        notification.title = content.title
        notification.body = content.body
        notification.sound = .default
        notification.categoryIdentifier = Self.categoryIdentifier
        let request = UNNotificationRequest(identifier: content.identifier, content: notification, trigger: nil)
        center.add(request) { [weak self] error in
            if let error {
                self?.log.error("battery alert failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    static func disconnectBody(lastPercent: Int?, lastSeenAt: Date?, now: Date = Date()) -> String {
        guard let lastSeenAt else { return "The keyboard is no longer connected." }
        let relative = BatteryPresentation.relativeTime(from: lastSeenAt, to: now)
        if let lastPercent {
            return "Last seen at \(lastPercent)%, \(relative)."
        }
        return "Last seen \(relative)."
    }

    func postDisconnect(lastPercent: Int?, lastSeenAt: Date?) {
        let notification = UNMutableNotificationContent()
        notification.title = "Keychron K10 disconnected"
        notification.body = Self.disconnectBody(lastPercent: lastPercent, lastSeenAt: lastSeenAt)
        let request = UNNotificationRequest(identifier: Self.disconnectIdentifier, content: notification, trigger: nil)
        center.add(request) { [weak self] error in
            if let error {
                self?.log.error("disconnect alert failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func removeDisconnectNotification() {
        center.removeDeliveredNotifications(withIdentifiers: [Self.disconnectIdentifier])
        center.removePendingNotificationRequests(withIdentifiers: [Self.disconnectIdentifier])
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // Menu bar app: show banners even while the app is technically frontmost.
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let identifier = response.actionIdentifier
        if identifier == Self.refreshActionIdentifier || identifier == UNNotificationDefaultActionIdentifier {
            DispatchQueue.main.async { [weak self] in self?.onRefreshNow?() }
        }
        completionHandler()
    }
}
