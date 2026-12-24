import XCTest
@testable import K10BatteryCore

final class RefreshStateMachineTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func verifiedSession(at base: Date, percent: Int = 80) -> RefreshStateMachine {
        var m = RefreshStateMachine(now: base)
        XCTAssertEqual(m.deviceAttached(at: base), [.sendRefreshCommand])
        XCTAssertEqual(m.refreshAckReceived(at: base.addingTimeInterval(0.1)), [])
        XCTAssertEqual(m.deviceDetached(at: base.addingTimeInterval(0.2)), [])
        XCTAssertEqual(m.deviceAttached(at: base.addingTimeInterval(0.3)), [.readBattery])
        XCTAssertEqual(m.batteryReadSucceeded(percent, at: base.addingTimeInterval(0.4)), [.publishPowerSource(percent: percent)])
        return m
    }

    func testAttachAckDetachAttachReadHappyPath() {
        var m = RefreshStateMachine(now: t0)
        XCTAssertEqual(m.deviceAttached(at: t0), [.sendRefreshCommand])
        XCTAssertEqual(m.phase, .awaitingAck(deadline: t0.addingTimeInterval(3)))
        XCTAssertTrue(m.connected)
        XCTAssertFalse(m.verified)
        XCTAssertNil(m.percent)

        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(1)), [])
        let ackAt = t0.addingTimeInterval(0.1)
        XCTAssertEqual(m.refreshAckReceived(at: ackAt), [])
        XCTAssertEqual(m.phase, .awaitingReconnect(deadline: ackAt.addingTimeInterval(20)))

        XCTAssertEqual(m.deviceDetached(at: t0.addingTimeInterval(5.7)), [])
        XCTAssertEqual(m.phase, .pendingReconnect)
        XCTAssertFalse(m.verified)

        let attachAt = t0.addingTimeInterval(6.1)
        XCTAssertEqual(m.deviceAttached(at: attachAt), [.readBattery])
        XCTAssertEqual(m.phase, .awaitingRead(nextAttemptAt: attachAt, attemptsLeft: 5))

        let readAt = t0.addingTimeInterval(6.2)
        XCTAssertEqual(m.batteryReadSucceeded(75, at: readAt), [.publishPowerSource(percent: 75)])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.connected)
        XCTAssertTrue(m.verified)
        XCTAssertEqual(m.percent, 75)
        XCTAssertEqual(m.updatedAt, readAt)
        XCTAssertEqual(m.lastRefreshAt, readAt)
        XCTAssertFalse(m.failure)

        let snap = m.snapshot(now: t0.addingTimeInterval(7), permissionGranted: true)
        XCTAssertEqual(snap.percent, 75)
        XCTAssertTrue(snap.verified)
        XCTAssertTrue(snap.connected)
        XCTAssertFalse(snap.isRefreshing)
        XCTAssertEqual(snap.updatedAt, readAt)
    }

    func testSendFailure() {
        var m = RefreshStateMachine(now: t0)
        _ = m.deviceAttached(at: t0)
        XCTAssertEqual(m.refreshCommandFailed(at: t0.addingTimeInterval(0.2)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.failure)
        XCTAssertEqual(m.lastFailureAt, t0.addingTimeInterval(0.2))
        XCTAssertTrue(m.connected)
        XCTAssertFalse(m.verified)
    }

    func testAckTimeout() {
        var m = RefreshStateMachine(now: t0)
        _ = m.deviceAttached(at: t0)
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(2.9)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(3.0)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.failure)
        XCTAssertEqual(m.lastFailureAt, t0.addingTimeInterval(3.0))
    }

    func testReadRetriesThenFailure() {
        var m = RefreshStateMachine(now: t0)
        _ = m.deviceAttached(at: t0)
        _ = m.refreshAckReceived(at: t0.addingTimeInterval(0.1))
        _ = m.deviceDetached(at: t0.addingTimeInterval(5.7))
        let attachAt = t0.addingTimeInterval(6.1)
        _ = m.deviceAttached(at: attachAt)

        var now = attachAt
        for remaining in stride(from: 4, through: 1, by: -1) {
            XCTAssertEqual(m.batteryReadFailed(at: now), [])
            guard case .awaitingRead(let nextAt, let left) = m.phase else {
                return XCTFail("expected awaitingRead, got \(m.phase)")
            }
            XCTAssertEqual(left, remaining)
            XCTAssertEqual(nextAt, now.addingTimeInterval(1))
            XCTAssertEqual(m.tick(at: now.addingTimeInterval(0.5)), [])
            XCTAssertEqual(m.tick(at: now.addingTimeInterval(1)), [.readBattery])
            now = now.addingTimeInterval(1)
        }
        XCTAssertEqual(m.batteryReadFailed(at: now), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.failure)
        XCTAssertEqual(m.lastFailureAt, now)
        XCTAssertFalse(m.verified)
        XCTAssertNil(m.percent)
    }

    func testDetachGraceWithdrawsOnceAndQuitWithdraws() {
        var m = RefreshStateMachine(now: t0)
        _ = m.deviceAttached(at: t0)
        _ = m.refreshAckReceived(at: t0.addingTimeInterval(0.1))
        _ = m.deviceDetached(at: t0.addingTimeInterval(1))
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(10.9)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(11)), [.withdrawPowerSource])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(12)), [])
        XCTAssertEqual(m.quit(), [.withdrawPowerSource])
    }

    func testReattachWithinGraceCancelsWithdrawalAndCompletesPendingRefresh() {
        var m = RefreshStateMachine(now: t0)
        _ = m.deviceAttached(at: t0)
        _ = m.refreshAckReceived(at: t0.addingTimeInterval(0.1))
        _ = m.deviceDetached(at: t0.addingTimeInterval(1))
        XCTAssertEqual(m.deviceAttached(at: t0.addingTimeInterval(5)), [.readBattery])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(11)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(20)), [])
    }

    func testDetachDuringAwaitingAckWaitsForReconnectAndReads() {
        var m = RefreshStateMachine(now: t0)
        _ = m.deviceAttached(at: t0)
        XCTAssertEqual(m.deviceDetached(at: t0.addingTimeInterval(0.05)), [])
        XCTAssertEqual(m.phase, .pendingReconnect)
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(30)), [.withdrawPowerSource])
        XCTAssertEqual(m.deviceAttached(at: t0.addingTimeInterval(60)), [.readBattery])
    }

    func testReadTimeoutIsTreatedAsFailedAttempt() {
        var m = RefreshStateMachine(now: t0)
        _ = m.deviceAttached(at: t0)
        _ = m.refreshAckReceived(at: t0.addingTimeInterval(0.1))
        _ = m.deviceDetached(at: t0.addingTimeInterval(5.7))
        let attachAt = t0.addingTimeInterval(6.1)
        _ = m.deviceAttached(at: attachAt)
        XCTAssertEqual(m.tick(at: attachAt.addingTimeInterval(14.9)), [])
        XCTAssertEqual(m.tick(at: attachAt.addingTimeInterval(15.0)), [])
        guard case .awaitingRead(let nextAt, let left) = m.phase else {
            return XCTFail("expected retry awaitingRead, got \(m.phase)")
        }
        XCTAssertEqual(left, 4)
        XCTAssertEqual(nextAt, attachAt.addingTimeInterval(16.0))
    }

    func testAutoRefreshNeedsIdleAwakeIntervalAndNotInFlight() {
        var m = verifiedSession(at: t0)
        XCTAssertEqual(m.lastRefreshAt, t0.addingTimeInterval(0.4))
        m.noteActivity(at: t0.addingTimeInterval(10))

        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(65)), [])   // idle 55 s
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(71)), [])   // interval not reached
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(301)), [.sendRefreshCommand])
        XCTAssertEqual(m.phase, .awaitingAck(deadline: t0.addingTimeInterval(304)))
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(302)), [])   // in flight

        _ = m.refreshAckReceived(at: t0.addingTimeInterval(301.1))
        _ = m.deviceDetached(at: t0.addingTimeInterval(301.2))
        _ = m.deviceAttached(at: t0.addingTimeInterval(301.3))
        XCTAssertEqual(m.batteryReadSucceeded(79, at: t0.addingTimeInterval(301.4)), [.publishPowerSource(percent: 79)])
        XCTAssertEqual(m.lastRefreshAt, t0.addingTimeInterval(301.4))

        // Activity resets the idle window: 59 s later is too soon, 61 s is fine once the interval elapses.
        m.noteActivity(at: t0.addingTimeInterval(400))
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(459)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(461)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(601.5)), [.sendRefreshCommand])
    }

    func testAutoRefreshSuppressedOutsideAwakeWindow() {
        var m = verifiedSession(at: t0)
        m.noteActivity(at: t0.addingTimeInterval(10))
        // Interval is long elapsed, idle > 60 s, but keyboard presumed asleep (> 480 s since activity).
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(491)), [])
        XCTAssertEqual(m.phase, .idle)
    }

    func testAutoRefreshSuppressedWhileDisconnected() {
        var m = verifiedSession(at: t0)
        m.noteActivity(at: t0.addingTimeInterval(10))
        _ = m.deviceDetached(at: t0.addingTimeInterval(100))
        let effects = m.tick(at: t0.addingTimeInterval(310))
        XCTAssertEqual(effects, [.withdrawPowerSource])
        XCTAssertFalse(effects.contains(.sendRefreshCommand))
    }

    func testFailureBackoffBlocksAutoButNotManualLaunch() {
        var m = verifiedSession(at: t0)
        m.noteActivity(at: t0.addingTimeInterval(340))
        XCTAssertEqual(m.requestRefresh(.manual, at: t0.addingTimeInterval(350)), [.sendRefreshCommand])
        XCTAssertEqual(m.refreshCommandFailed(at: t0.addingTimeInterval(350.5)), [])
        XCTAssertTrue(m.failure)

        // Within 120 s backoff: auto is suppressed even though idle/awake/interval are satisfied.
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(411)), [])

        // Manual is not blocked by backoff and clears the failure.
        XCTAssertEqual(m.requestRefresh(.manual, at: t0.addingTimeInterval(360)), [.sendRefreshCommand])
        XCTAssertFalse(m.failure)

        // Simulate another failure and confirm auto resumes after the backoff.
        XCTAssertEqual(m.refreshCommandFailed(at: t0.addingTimeInterval(360.5)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(460)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(481)), [.sendRefreshCommand])

        // Launch trigger is not gated by backoff either.
        var m2 = verifiedSession(at: t0)
        _ = m2.requestRefresh(.manual, at: t0.addingTimeInterval(350))
        _ = m2.refreshCommandFailed(at: t0.addingTimeInterval(350.5))
        XCTAssertEqual(m2.requestRefresh(.launch, at: t0.addingTimeInterval(351)), [.sendRefreshCommand])
    }

    func testManualRequiresConnectionAndNoRefreshInFlight() {
        var m = RefreshStateMachine(now: t0)
        XCTAssertEqual(m.requestRefresh(.manual, at: t0), [])
        _ = m.deviceAttached(at: t0)
        XCTAssertEqual(m.requestRefresh(.manual, at: t0.addingTimeInterval(0.5)), [])
        XCTAssertEqual(m.requestRefresh(.auto, at: t0.addingTimeInterval(0.5)), [])
    }

    func testSeedLastKnownShowsDimmedUnverifiedValue() {
        var m = RefreshStateMachine(now: t0)
        m.seedLastKnown(percent: 42, at: t0.addingTimeInterval(-300))
        let snap = m.snapshot(now: t0, permissionGranted: true)
        XCTAssertEqual(snap.percent, 42)
        XCTAssertEqual(snap.updatedAt, t0.addingTimeInterval(-300))
        XCTAssertFalse(snap.verified)
        XCTAssertFalse(snap.connected)
        XCTAssertFalse(snap.isRefreshing)
        XCTAssertFalse(snap.failure)

        _ = m.deviceAttached(at: t0)
        let attached = m.snapshot(now: t0, permissionGranted: true)
        XCTAssertTrue(attached.connected)
        XCTAssertTrue(attached.isRefreshing)
        XCTAssertFalse(attached.verified)
        XCTAssertEqual(attached.percent, 42)
    }
}
