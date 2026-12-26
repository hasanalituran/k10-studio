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
    public var liveReadTimeout: TimeInterval = 3

    public init() {}

    public static let defaultLiveRefreshInterval: TimeInterval = 60
    public static let lowBatteryLiveRefreshInterval: TimeInterval = 30
    public static let lowBatteryThreshold = 20

    /// Periodic live-read interval: slower normally, faster near the low-battery threshold.
    public static func liveRefreshInterval(for percent: Int?) -> TimeInterval {
        guard let percent, percent <= lowBatteryThreshold else { return defaultLiveRefreshInterval }
        return lowBatteryLiveRefreshInterval
    }
}

public enum RefreshTrigger {
    /// User clicked Refresh Now. Never gated by backoff; falls back to B2 30 if needed.
    case manual
    /// The user has been completely idle (no keyboard or mouse input) long enough.
    /// Falls back to B2 30 if the live read is unavailable.
    case idle
    /// Periodic / menu-open live refresh. Harmless zero-drop live read only: never falls
    /// back to B2 30 (so it can run while the user is typing).
    case auto
}

public enum RefreshEffect: Equatable {
    /// Fast zero-drop read of the live percentage through the vendor maintenance memory read.
    case readLiveBattery
    /// Legacy hard refresh: `B2 30` module reboot, detach, reconnect, then read.
    case sendRefreshCommand
    case readBattery
    case publishPowerSource(percent: Int)
    case withdrawPowerSource
}

/// What to do when the fast live read fails or times out.
public enum LiveReadFallback: Equatable {
    /// Retry with the verified `B2 30` module refresh (manual / idle refresh).
    case refreshCommand
    /// Fall back to the plain `GetReport(3)` read (connect path; never sends `B2 30`).
    case readBattery
    /// Quietly do nothing (periodic / menu-open live refresh; never sends `B2 30`).
    case none
}

public enum RefreshPhase: Equatable {
    case idle
    case awaitingLiveRead(deadline: Date, fallback: LiveReadFallback)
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
    /// Last moment the keyboard was connected/seen (attach, detach, activity or read).
    public private(set) var lastSeenAt: Date?
    /// Capability/freshness of the zero-drop live path on this connection.
    public private(set) var liveRefreshStatus: LiveRefreshStatus = .unknown
    /// True when the last verified value came from the live path; false from fallback report.
    public private(set) var lastReadWasLive: Bool?
    public private(set) var lastLiveReadAt: Date?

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

    /// Seeds the persisted last-connected time on launch when no device event has happened yet.
    public mutating func seedLastSeen(at date: Date) {
        guard lastSeenAt == nil else { return }
        lastSeenAt = date
    }

    public mutating func noteActivity(at now: Date) {
        lastActivityAt = now
        lastSeenAt = now
    }

    /// True while the keyboard is expected to be awake (inside its 10-minute auto-sleep window).
    public func isKeyboardAwake(at now: Date) -> Bool {
        let reference = [lastActivityAt, lastAttachAt].compactMap { $0 }.max()
        guard let reference else { return false }
        return now <= reference.addingTimeInterval(config.awakeWindow)
    }

    /// Connecting tries the fast live read first (zero drop). If that fails it falls back to
    /// the plain stored battery report read (never `B2 30`). An attach that completes a
    /// pending refresh reads the battery report once the module is back.
    public mutating func deviceAttached(at now: Date) -> [RefreshEffect] {
        connected = true
        graceDeadline = nil
        lastAttachAt = now
        lastSeenAt = now
        switch phase {
        case .awaitingReconnect, .pendingReconnect:
            return startRead(at: now)
        case .idle:
            verified = false
            refreshPending = false
            liveRefreshStatus = .unknown
            lastReadWasLive = nil
            phase = .awaitingLiveRead(
                deadline: now.addingTimeInterval(config.liveReadTimeout),
                fallback: .readBattery
            )
            return [.readLiveBattery]
        case .awaitingLiveRead, .awaitingAck, .awaitingRead:
            return []
        }
    }

    public mutating func deviceDetached(at now: Date) -> [RefreshEffect] {
        connected = false
        verified = false
        lastSeenAt = now
        readOutstanding = false
        readDeadline = nil
        switch phase {
        case .idle:
            refreshPending = false
        case .awaitingLiveRead, .awaitingAck, .awaitingReconnect, .pendingReconnect, .awaitingRead:
            phase = .pendingReconnect
        }
        graceDeadline = now.addingTimeInterval(config.detachGrace)
        return []
    }

    /// Fast live read first. On failure/timeout the caller reports `liveReadFailed`: manual
    /// and idle refresh fall back to the verified `B2 30` path; `auto` (periodic / menu-open)
    /// fails quietly and never sends `B2 30`.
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
        phase = .awaitingLiveRead(
            deadline: now.addingTimeInterval(config.liveReadTimeout),
            fallback: trigger == .auto ? .none : .refreshCommand
        )
        return [.readLiveBattery]
    }

    /// The fast live read succeeded (no reboot, no Bluetooth drop).
    public mutating func liveReadSucceeded(_ percent: Int, at now: Date) -> [RefreshEffect] {
        guard case .awaitingLiveRead = phase else { return [] }
        liveRefreshStatus = .live
        lastLiveReadAt = now
        lastReadWasLive = true
        return finishReadSuccess(percent, at: now)
    }

    /// The fast live read failed or produced a guard mismatch. Falls back according to the
    /// phase's fallback: a `B2 30` refresh command, the plain stored-report read, or quietly
    /// nothing (`auto` trigger: keep the last verified value, no failure, no backoff).
    public mutating func liveReadFailed(
        at now: Date,
        kind: LiveReadFailureKind = .temporary,
        reason: String = "Live read failed"
    ) -> [RefreshEffect] {
        if case .awaitingLiveRead = phase {
            liveRefreshStatus = kind == .unsupported ? .unsupported(reason) : .failed(reason)
        }
        switch phase {
        case .awaitingLiveRead(_, .refreshCommand):
            phase = .awaitingAck(deadline: now.addingTimeInterval(config.ackTimeout))
            return [.sendRefreshCommand]
        case .awaitingLiveRead(_, .readBattery):
            return startRead(at: now)
        case .awaitingLiveRead(_, .none):
            phase = .idle
            refreshPending = false
            readOutstanding = false
            readDeadline = nil
            failure = false
            return []
        default:
            return []
        }
    }

    /// A refresh could not be sent for an environmental reason (for example HID writes are
    /// not permitted while the screen is locked, or the device vanished mid-call). Return to
    /// idle without marking a failure or starting the backoff.
    public mutating func refreshDeferred(at now: Date) -> [RefreshEffect] {
        switch phase {
        case .awaitingLiveRead, .awaitingAck, .awaitingReconnect, .awaitingRead:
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
        lastReadWasLive = false
        return finishReadSuccess(percent, at: now)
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
        case .awaitingLiveRead(let deadline, _):
            if now >= deadline {
                // Fast live read did not answer in time: fall back.
                effects.append(contentsOf: liveReadFailed(at: now, reason: "Live battery read timed out"))
            }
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
            isAsleep: isAsleep,
            lastSeenAt: lastSeenAt,
            liveRefreshStatus: liveRefreshStatus,
            lastReadWasLive: lastReadWasLive
        )
    }

    private mutating func startRead(at now: Date) -> [RefreshEffect] {
        if liveRefreshStatus == .live {
            liveRefreshStatus = .unknown
        }
        lastReadWasLive = nil
        phase = .awaitingRead(nextAttemptAt: now, attemptsLeft: config.readRetryLimit)
        readOutstanding = true
        readDeadline = now.addingTimeInterval(config.readTimeout)
        return [.readBattery]
    }

    private mutating func finishReadSuccess(_ percent: Int, at now: Date) -> [RefreshEffect] {
        let clamped = min(100, max(0, percent))
        self.percent = clamped
        updatedAt = now
        lastSeenAt = now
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

    private mutating func failRefresh(at now: Date) {
        phase = .idle
        failure = true
        lastFailureAt = now
        refreshPending = false
        readOutstanding = false
        readDeadline = nil
    }
}
