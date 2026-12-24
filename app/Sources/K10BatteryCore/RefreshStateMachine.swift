import Foundation

public struct RefreshConfig: Equatable {
    public var awakeWindow: TimeInterval = 480
    public var ackTimeout: TimeInterval = 3
    public var attachTimeout: TimeInterval = 20
    public var readRetryLimit: Int = 5
    public var readRetryDelay: TimeInterval = 1
    public var readTimeout: TimeInterval = 15
    public var failureBackoff: TimeInterval = 120
    public var detachGrace: TimeInterval = 10

    public init() {}
}

public enum RefreshTrigger {
    /// User clicked Refresh Now. Never gated by backoff.
    case manual
    /// The user has been completely idle (no keyboard or mouse input) long enough.
    case idle
}

public enum RefreshEffect: Equatable {
    case sendRefreshCommand
    case readBattery
    case publishPowerSource(percent: Int)
    case withdrawPowerSource
}

public enum RefreshPhase: Equatable {
    case idle
    case awaitingAck(deadline: Date)
    case awaitingReconnect(deadline: Date)
    case pendingReconnect
    case awaitingRead(nextAttemptAt: Date, attemptsLeft: Int)
}

public struct RefreshStateMachine {
    public let config: RefreshConfig
    public private(set) var phase: RefreshPhase = .idle
    public private(set) var connected = false
    public private(set) var percent: Int?
    public private(set) var updatedAt: Date?
    public private(set) var verified = false
    public private(set) var failure = false
    public private(set) var lastRefreshAt: Date?
    public private(set) var lastActivityAt: Date?
    public private(set) var lastAttachAt: Date?
    public private(set) var lastFailureAt: Date?

    private var graceDeadline: Date?
    private var readOutstanding = false
    private var readDeadline: Date?
    private var refreshPending = false

    public init(now: Date, config: RefreshConfig = RefreshConfig()) {
        self.config = config
    }

    public mutating func seedLastKnown(percent: Int, at date: Date) {
        guard self.percent == nil else { return }
        self.percent = min(100, max(0, percent))
        self.updatedAt = date
    }

    public mutating func noteActivity(at now: Date) {
        lastActivityAt = now
    }

    /// True while the keyboard is expected to be awake (inside its 10-minute auto-sleep window).
    public func isKeyboardAwake(at now: Date) -> Bool {
        let reference = [lastActivityAt, lastAttachAt].compactMap { $0 }.max()
        guard let reference else { return false }
        return now <= reference.addingTimeInterval(config.awakeWindow)
    }

    /// Connecting reads the stored battery value (fresh when the keyboard just powered on)
    /// without sending a refresh command. An attach that completes a pending refresh reads too.
    public mutating func deviceAttached(at now: Date) -> [RefreshEffect] {
        connected = true
        graceDeadline = nil
        lastAttachAt = now
        switch phase {
        case .awaitingReconnect, .pendingReconnect:
            return startRead(at: now)
        case .idle:
            verified = false
            refreshPending = false
            return startRead(at: now)
        case .awaitingAck, .awaitingRead:
            return []
        }
    }

    public mutating func deviceDetached(at now: Date) -> [RefreshEffect] {
        connected = false
        verified = false
        readOutstanding = false
        readDeadline = nil
        switch phase {
        case .idle:
            refreshPending = false
        case .awaitingAck, .awaitingReconnect, .pendingReconnect, .awaitingRead:
            phase = .pendingReconnect
        }
        graceDeadline = now.addingTimeInterval(config.detachGrace)
        return []
    }

    @discardableResult
    public mutating func requestRefresh(_ trigger: RefreshTrigger, at now: Date) -> [RefreshEffect] {
        guard connected, case .idle = phase else { return [] }
        if trigger == .idle,
           let lastFailureAt,
           now < lastFailureAt.addingTimeInterval(config.failureBackoff) {
            return []
        }
        failure = false
        refreshPending = true
        phase = .awaitingAck(deadline: now.addingTimeInterval(config.ackTimeout))
        return [.sendRefreshCommand]
    }

    /// A refresh could not be sent for an environmental reason (for example HID writes are
    /// not permitted while the screen is locked, or the device vanished mid-call). Return to
    /// idle without marking a failure or starting the backoff.
    public mutating func refreshDeferred(at now: Date) -> [RefreshEffect] {
        switch phase {
        case .awaitingAck, .awaitingReconnect, .awaitingRead:
            phase = .idle
            refreshPending = false
            readOutstanding = false
            readDeadline = nil
            failure = false
        case .idle, .pendingReconnect:
            break
        }
        return []
    }

    public mutating func refreshCommandFailed(at now: Date) -> [RefreshEffect] {
        guard case .awaitingAck = phase else { return [] }
        failRefresh(at: now)
        return []
    }

    public mutating func refreshAckReceived(at now: Date) -> [RefreshEffect] {
        guard case .awaitingAck = phase else { return [] }
        phase = .awaitingReconnect(deadline: now.addingTimeInterval(config.attachTimeout))
        return []
    }

    public mutating func batteryReadSucceeded(_ percent: Int, at now: Date) -> [RefreshEffect] {
        guard case .awaitingRead = phase else { return [] }
        let clamped = min(100, max(0, percent))
        self.percent = clamped
        updatedAt = now
        verified = true
        failure = false
        lastFailureAt = nil
        if refreshPending {
            lastRefreshAt = now
            refreshPending = false
        }
        phase = .idle
        readOutstanding = false
        readDeadline = nil
        return [.publishPowerSource(percent: clamped)]
    }

    public mutating func batteryReadFailed(at now: Date) -> [RefreshEffect] {
        guard case .awaitingRead(_, let attemptsLeft) = phase else { return [] }
        readOutstanding = false
        readDeadline = nil
        if attemptsLeft <= 1 {
            failRefresh(at: now)
            return []
        }
        phase = .awaitingRead(
            nextAttemptAt: now.addingTimeInterval(config.readRetryDelay),
            attemptsLeft: attemptsLeft - 1
        )
        return []
    }

    public mutating func tick(at now: Date) -> [RefreshEffect] {
        var effects: [RefreshEffect] = []

        if !connected, let deadline = graceDeadline, now >= deadline {
            graceDeadline = nil
            effects.append(.withdrawPowerSource)
        }

        switch phase {
        case .awaitingAck(let deadline):
            if now >= deadline { failRefresh(at: now) }
        case .awaitingReconnect(let deadline):
            if now >= deadline {
                // While still connected, no detach ever arrived: the module did not reboot.
                // Treat it as a failed refresh instead of waiting forever for a reconnect.
                if connected {
                    failRefresh(at: now)
                } else {
                    phase = .pendingReconnect
                }
            }
        case .awaitingRead(let nextAttemptAt, _):
            if readOutstanding {
                if let readDeadline, now >= readDeadline {
                    _ = batteryReadFailed(at: now)
                }
            } else if now >= nextAttemptAt {
                readOutstanding = true
                readDeadline = now.addingTimeInterval(config.readTimeout)
                effects.append(.readBattery)
            }
        case .pendingReconnect, .idle:
            break
        }
        return effects
    }

    public mutating func quit() -> [RefreshEffect] {
        graceDeadline = nil
        return [.withdrawPowerSource]
    }

    public func snapshot(now: Date, permissionGranted: Bool, isAsleep: Bool = false) -> BatterySnapshot {
        BatterySnapshot(
            permissionGranted: permissionGranted,
            connected: connected,
            percent: percent,
            updatedAt: updatedAt,
            verified: verified,
            isRefreshing: phase != .idle,
            failure: failure,
            isAsleep: isAsleep
        )
    }

    private mutating func startRead(at now: Date) -> [RefreshEffect] {
        phase = .awaitingRead(nextAttemptAt: now, attemptsLeft: config.readRetryLimit)
        readOutstanding = true
        readDeadline = now.addingTimeInterval(config.readTimeout)
        return [.readBattery]
    }

    private mutating func failRefresh(at now: Date) {
        phase = .idle
        failure = true
        lastFailureAt = now
        refreshPending = false
        readOutstanding = false
        readDeadline = nil
    }
}
