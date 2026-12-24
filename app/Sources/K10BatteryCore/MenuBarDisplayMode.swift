import Foundation

/// What the menu bar status item shows next to the menu bar.
public enum MenuBarDisplayMode: String, CaseIterable, Codable, Equatable {
    case iconAndPercent
    case percentOnly
    case iconOnly

    public var showsIcon: Bool { self != .percentOnly }
    public var showsPercent: Bool { self != .iconOnly }

    public var title: String {
        switch self {
        case .iconAndPercent: return "Icon + Percent"
        case .percentOnly: return "Percent Only"
        case .iconOnly: return "Icon Only"
        }
    }
}

/// Whether the keyboard is presumed asleep. The keyboard's Bluetooth link stays up while it
/// sleeps, so "asleep" is inferred from how long the keyboard has been idle relative to its
/// own auto-sleep timeout.
public enum KeyboardSleepState: Equatable {
    case awake
    case asleep(idle: TimeInterval)
    case notConnected
    case unknown

    public var isAsleep: Bool {
        if case .asleep = self { return true }
        return false
    }
}

public enum AsleepPolicy {
    public static let defaultSleepTimeout: TimeInterval = 10 * 60

    /// Auto-sleep timeout in seconds from the keyboard's stored timer mode
    /// (`0` → 10 min, `1` → 20 min, `2` → 30 min; anything else behaves as 10 min).
    public static func sleepTimeout(timerMode: UInt8?) -> TimeInterval {
        switch timerMode {
        case 1: return 20 * 60
        case 2: return 30 * 60
        default: return defaultSleepTimeout
        }
    }

    /// Infer the keyboard's sleep state. Keep Awake (`autoSleepEnabled == false`) means the
    /// keyboard never auto-sleeps. `nil` values fall back to the factory default (10 min).
    public static func state(
        connected: Bool,
        lastActivityAt: Date?,
        lastAttachAt: Date?,
        now: Date,
        autoSleepEnabled: Bool?,
        timerMode: UInt8?
    ) -> KeyboardSleepState {
        guard connected else { return .notConnected }
        if autoSleepEnabled == false { return .awake }
        let reference = [lastActivityAt, lastAttachAt].compactMap { $0 }.max()
        guard let reference else { return .unknown }
        let idle = max(0, now.timeIntervalSince(reference))
        let timeout = sleepTimeout(timerMode: timerMode)
        return idle >= timeout ? .asleep(idle: idle) : .awake
    }
}
