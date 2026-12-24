import Foundation

/// Decides when an idle refresh may be attempted. A refresh is only safe after the user has
/// been completely idle (no keyboard or mouse input system-wide) for `idleThreshold`, while
/// the session is not away/locked. Any input resets the gate so typing always defers it.
public struct IdleRefreshGate: Equatable {
    public let idleThreshold: TimeInterval
    public private(set) var didAttempt = false

    public init(idleThreshold: TimeInterval = 300) {
        self.idleThreshold = idleThreshold
    }

    /// Feed the current system-wide idle seconds and away flag. Returns true once per idle
    /// period once idle >= threshold while not away, until `markAttempted()` or input resets it.
    public mutating func update(systemIdle: TimeInterval?, away: Bool) -> Bool {
        guard !away, let idle = systemIdle, idle >= idleThreshold else {
            didAttempt = false
            return false
        }
        return !didAttempt
    }

    public mutating func markAttempted() {
        didAttempt = true
    }
}
