import Foundation

/// Decides when a "keyboard disconnected" notification should fire. Off by default. A short
/// detach (battery refresh reboot is ~6 s, Keep Awake restart is ~10 s) must never notify,
/// so a disconnect only counts once the keyboard has stayed gone for `delay`. One
/// notification per disconnect episode; reattaching resets it.
public struct DisconnectNotificationPolicy: Equatable {
    public var enabled: Bool
    public let delay: TimeInterval
    public private(set) var wasEverConnected: Bool
    public private(set) var disconnectedAt: Date?
    public private(set) var notifiedCurrentEpisode: Bool

    public init(enabled: Bool = false, delay: TimeInterval = 60) {
        self.enabled = enabled
        self.delay = delay
        self.wasEverConnected = false
        self.disconnectedAt = nil
        self.notifiedCurrentEpisode = false
    }

    public mutating func setEnabled(_ value: Bool, at now: Date) {
        guard value != enabled else { return }
        enabled = value
        if value, let disconnectedAt, now >= disconnectedAt.addingTimeInterval(delay) {
            // Enabling while already disconnected long ago: start a fresh grace period so a
            // preference change never fires a stale notification.
            self.disconnectedAt = now
            notifiedCurrentEpisode = false
        }
    }

    public mutating func deviceAttached() {
        wasEverConnected = true
        disconnectedAt = nil
        notifiedCurrentEpisode = false
    }

    public mutating func deviceDetached(at now: Date) {
        guard wasEverConnected, disconnectedAt == nil else { return }
        disconnectedAt = now
        notifiedCurrentEpisode = false
    }

    /// Call every tick. Returns true on the tick when the notification should be posted.
    public mutating func tick(at now: Date) -> Bool {
        guard enabled, !notifiedCurrentEpisode, let disconnectedAt else { return false }
        guard now >= disconnectedAt.addingTimeInterval(delay) else { return false }
        notifiedCurrentEpisode = true
        return true
    }
}
