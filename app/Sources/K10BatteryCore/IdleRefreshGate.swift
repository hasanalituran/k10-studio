import Foundation

/// Decides when an idle refresh may be attempted. A refresh is only safe after the user has
/// been completely idle (no keyboard or mouse input system-wide) for the active threshold,
/// while the session is not away/locked. Any input resets the gate so typing always defers it.
public struct IdleRefreshGate: Equatable {
    /// Normal threshold: five minutes of system-wide HID idle.
    public static let defaultIdleThreshold: TimeInterval = 300
    /// Shortened threshold used while the last known battery is low (25% or below).
    public static let lowBatteryIdleThreshold: TimeInterval = 120
    /// Last known percent at or below which the shortened threshold applies.
    public static let lowBatteryThreshold = 25

    public let idleThreshold: TimeInterval
    public private(set) var didAttempt = false

    public init(idleThreshold: TimeInterval = IdleRefreshGate.defaultIdleThreshold) {
        self.idleThreshold = idleThreshold
    }

    /// Two minutes when the last known battery is low, five minutes otherwise.
    public static func adaptiveThreshold(lastKnownPercent: Int?) -> TimeInterval {
        if let percent = lastKnownPercent, percent <= lowBatteryThreshold {
            return lowBatteryIdleThreshold
        }
        return defaultIdleThreshold
    }

    /// Feed the current system-wide idle seconds and away flag. Returns true once per idle
    /// period once idle >= threshold while not away, until `markAttempted()` or input resets it.
    /// Pass `threshold` to use the adaptive threshold for this evaluation.
    public mutating func update(systemIdle: TimeInterval?, away: Bool, threshold: TimeInterval? = nil) -> Bool {
        let limit = threshold ?? idleThreshold
        guard !away, let idle = systemIdle, idle >= limit else {
            didAttempt = false
            return false
        }
        return !didAttempt
    }

    public mutating func markAttempted() {
        didAttempt = true
    }
}
