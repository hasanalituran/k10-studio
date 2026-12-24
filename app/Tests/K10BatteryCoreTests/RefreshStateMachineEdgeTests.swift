import XCTest
@testable import K10BatteryCore

/// Edge cases and ignored-callback paths of the refresh state machine.
final class RefreshStateMachineEdgeTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func verifiedSession(at base: Date, percent: Int = 80) -> RefreshStateMachine {
        var m = RefreshStateMachine(now: base)
        XCTAssertEqual(m.deviceAttached(at: base), [.readLiveBattery])
        XCTAssertEqual(
            m.liveReadSucceeded(percent, at: base.addingTimeInterval(0.05)),
            [.publishPowerSource(percent: percent)]
        )
        return m
    }

    func testUnexpectedCallbacksAreIgnoredWhenIdle() {
        var m = verifiedSession(at: t0)
        let before = m
        XCTAssertEqual(m.refreshAckReceived(at: t0.addingTimeInterval(1)), [])
        XCTAssertEqual(m.refreshCommandFailed(at: t0.addingTimeInterval(1)), [])
        XCTAssertEqual(m.batteryReadSucceeded(10, at: t0.addingTimeInterval(1)), [])
        XCTAssertEqual(m.batteryReadFailed(at: t0.addingTimeInterval(1)), [])
        XCTAssertEqual(m.liveReadSucceeded(10, at: t0.addingTimeInterval(1)), [])
        XCTAssertEqual(m.liveReadFailed(at: t0.addingTimeInterval(1)), [])
        XCTAssertEqual(m.phase, before.phase)
        XCTAssertEqual(m.percent, before.percent)
        XCTAssertEqual(m.verified, before.verified)
        XCTAssertEqual(m.failure, before.failure)
        XCTAssertEqual(m.lastRefreshAt, before.lastRefreshAt)
    }

    func testStrayReadCallbacksIgnoredOutsideTheirPhase() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        // awaitingLiveRead: stored-report callbacks are ignored.
        XCTAssertEqual(m.batteryReadSucceeded(10, at: t0.addingTimeInterval(1.05)), [])
        XCTAssertEqual(m.batteryReadFailed(at: t0.addingTimeInterval(1.05)), [])
        XCTAssertEqual(m.phase, .awaitingLiveRead(deadline: t0.addingTimeInterval(4), fallback: .refreshCommand))

        // awaitingAck: live callbacks are ignored.
        _ = m.liveReadFailed(at: t0.addingTimeInterval(1.1))
        XCTAssertEqual(m.phase, .awaitingAck(deadline: t0.addingTimeInterval(4.1)))
        XCTAssertEqual(m.liveReadSucceeded(50, at: t0.addingTimeInterval(1.2)), [])
        XCTAssertEqual(m.liveReadFailed(at: t0.addingTimeInterval(1.2)), [])
        XCTAssertEqual(m.phase, .awaitingAck(deadline: t0.addingTimeInterval(4.1)))
        XCTAssertEqual(m.percent, 80)
    }

    func testDuplicateAckIsIgnored() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        _ = m.liveReadFailed(at: t0.addingTimeInterval(1.05))
        _ = m.refreshAckReceived(at: t0.addingTimeInterval(1.1))
        let deadline = t0.addingTimeInterval(21.1)
        XCTAssertEqual(m.phase, .awaitingReconnect(deadline: deadline))
        XCTAssertEqual(m.refreshAckReceived(at: t0.addingTimeInterval(2)), [])
        XCTAssertEqual(m.phase, .awaitingReconnect(deadline: deadline))
    }

    func testCommandFailedIsIgnoredOutsideAwaitingAck() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        // Still in awaitingLiveRead: a legacy command failure is ignored.
        XCTAssertEqual(m.refreshCommandFailed(at: t0.addingTimeInterval(1.02)), [])
        XCTAssertEqual(m.phase, .awaitingLiveRead(deadline: t0.addingTimeInterval(4), fallback: .refreshCommand))
        _ = m.liveReadFailed(at: t0.addingTimeInterval(1.05))
        _ = m.refreshAckReceived(at: t0.addingTimeInterval(1.1))
        XCTAssertEqual(m.refreshCommandFailed(at: t0.addingTimeInterval(1.2)), [])
        XCTAssertEqual(m.phase, .awaitingReconnect(deadline: t0.addingTimeInterval(21.1)))
        XCTAssertFalse(m.failure)
    }

    func testDuplicateAttachWhileReadingIsIgnored() {
        var m = RefreshStateMachine(now: t0)
        XCTAssertEqual(m.deviceAttached(at: t0), [.readLiveBattery])
        XCTAssertEqual(m.deviceAttached(at: t0.addingTimeInterval(0.1)), [])
        XCTAssertEqual(m.phase, .awaitingLiveRead(deadline: t0.addingTimeInterval(3), fallback: .readBattery))

        _ = m.liveReadFailed(at: t0.addingTimeInterval(0.2))
        XCTAssertEqual(m.phase, .awaitingRead(nextAttemptAt: t0.addingTimeInterval(0.2), attemptsLeft: 5))
        XCTAssertEqual(m.deviceAttached(at: t0.addingTimeInterval(0.3)), [])
        XCTAssertEqual(m.phase, .awaitingRead(nextAttemptAt: t0.addingTimeInterval(0.2), attemptsLeft: 5))
    }

    func testDetachDuringAttachReadWaitsForReattachAndReadsAgain() {
        var m = RefreshStateMachine(now: t0)
        _ = m.deviceAttached(at: t0)
        XCTAssertEqual(m.deviceDetached(at: t0.addingTimeInterval(1)), [])
        XCTAssertEqual(m.phase, .pendingReconnect)
        XCTAssertFalse(m.connected)
        XCTAssertEqual(m.liveReadSucceeded(50, at: t0.addingTimeInterval(1.5)), [])
        XCTAssertEqual(m.deviceAttached(at: t0.addingTimeInterval(5)), [.readBattery])
        XCTAssertEqual(m.phase, .awaitingRead(nextAttemptAt: t0.addingTimeInterval(5), attemptsLeft: 5))
        XCTAssertEqual(m.batteryReadSucceeded(55, at: t0.addingTimeInterval(5.1)), [.publishPowerSource(percent: 55)])
        XCTAssertTrue(m.verified)
        XCTAssertNil(m.lastRefreshAt)
    }

    func testReadSuccessClampsOutOfRangeValues() {
        var high = RefreshStateMachine(now: t0)
        _ = high.deviceAttached(at: t0)
        XCTAssertEqual(high.liveReadSucceeded(150, at: t0.addingTimeInterval(0.1)), [.publishPowerSource(percent: 100)])
        XCTAssertEqual(high.percent, 100)

        var low = RefreshStateMachine(now: t0)
        _ = low.deviceAttached(at: t0)
        XCTAssertEqual(low.liveReadSucceeded(-5, at: t0.addingTimeInterval(0.1)), [.publishPowerSource(percent: 0)])
        XCTAssertEqual(low.percent, 0)

        var storedHigh = RefreshStateMachine(now: t0)
        _ = storedHigh.deviceAttached(at: t0)
        _ = storedHigh.liveReadFailed(at: t0.addingTimeInterval(0.1))
        XCTAssertEqual(storedHigh.batteryReadSucceeded(150, at: t0.addingTimeInterval(0.2)), [.publishPowerSource(percent: 100)])
        XCTAssertEqual(storedHigh.percent, 100)
    }

    func testReconnectTimeoutWhileDisconnectedBecomesPendingReconnect() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        _ = m.liveReadFailed(at: t0.addingTimeInterval(1.05))
        _ = m.refreshAckReceived(at: t0.addingTimeInterval(1.1))
        _ = m.deviceDetached(at: t0.addingTimeInterval(2))
        XCTAssertEqual(m.phase, .pendingReconnect)
        // The 10 s grace expires while detached; the pending refresh still waits for the next attach.
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(12)), [.withdrawPowerSource])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(100)), [])
        XCTAssertEqual(m.phase, .pendingReconnect)
        XCTAssertEqual(m.deviceAttached(at: t0.addingTimeInterval(101)), [.readBattery])
        XCTAssertEqual(m.batteryReadSucceeded(77, at: t0.addingTimeInterval(101.1)), [.publishPowerSource(percent: 77)])
        XCTAssertEqual(m.lastRefreshAt, t0.addingTimeInterval(101.1))
    }

    func testDetachInIdleThenAttachTriesLiveReadThenFallsBackToStoredReport() {
        var m = verifiedSession(at: t0)
        XCTAssertEqual(m.deviceDetached(at: t0.addingTimeInterval(1)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertFalse(m.connected)
        XCTAssertFalse(m.verified)
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(11)), [.withdrawPowerSource])
        let attachAt = t0.addingTimeInterval(20)
        XCTAssertEqual(m.deviceAttached(at: attachAt), [.readLiveBattery])
        XCTAssertEqual(m.phase, .awaitingLiveRead(deadline: attachAt.addingTimeInterval(3), fallback: .readBattery))
        XCTAssertEqual(m.liveReadFailed(at: attachAt.addingTimeInterval(0.3)), [.readBattery])
        XCTAssertEqual(m.phase, .awaitingRead(nextAttemptAt: attachAt.addingTimeInterval(0.3), attemptsLeft: 5))
    }

    func testAwayRefreshBlockedByBackoffButAllowedAfterIt() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        _ = m.liveReadFailed(at: t0.addingTimeInterval(1.05))
        _ = m.refreshCommandFailed(at: t0.addingTimeInterval(1.5))
        XCTAssertEqual(m.requestRefresh(.idle, at: t0.addingTimeInterval(100)), [])
        XCTAssertEqual(m.requestRefresh(.idle, at: t0.addingTimeInterval(121.5)), [.readLiveBattery])
    }

    func testRefreshDeferredReturnsToIdleWithoutFailure() {
        // Deferred during the live-read phase.
        var live = verifiedSession(at: t0)
        _ = live.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        XCTAssertEqual(live.refreshDeferred(at: t0.addingTimeInterval(1.1)), [])
        XCTAssertEqual(live.phase, .idle)
        XCTAssertFalse(live.failure)
        XCTAssertNil(live.lastFailureAt)
        XCTAssertTrue(live.verified)
        XCTAssertEqual(live.percent, 80)
        // No backoff: an immediate manual retry is allowed.
        XCTAssertEqual(live.requestRefresh(.manual, at: t0.addingTimeInterval(1.2)), [.readLiveBattery])

        // Deferred during the legacy command phase.
        var legacy = verifiedSession(at: t0)
        _ = legacy.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        _ = legacy.liveReadFailed(at: t0.addingTimeInterval(1.05))
        XCTAssertEqual(legacy.phase, .awaitingAck(deadline: t0.addingTimeInterval(4.05)))
        XCTAssertEqual(legacy.refreshDeferred(at: t0.addingTimeInterval(1.1)), [])
        XCTAssertEqual(legacy.phase, .idle)
        XCTAssertFalse(legacy.failure)
        XCTAssertNil(legacy.lastFailureAt)
        XCTAssertTrue(legacy.verified)
        XCTAssertEqual(legacy.percent, 80)
    }

    func testRefreshDeferredDuringAttachReadReturnsToIdle() {
        var m = RefreshStateMachine(now: t0)
        _ = m.deviceAttached(at: t0)
        XCTAssertEqual(m.phase, .awaitingLiveRead(deadline: t0.addingTimeInterval(3), fallback: .readBattery))
        XCTAssertEqual(m.refreshDeferred(at: t0.addingTimeInterval(0.1)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertFalse(m.failure)
        XCTAssertFalse(m.verified)
        XCTAssertTrue(m.connected)
    }

    func testRefreshDeferredIsNoOpWhenIdle() {
        var m = verifiedSession(at: t0)
        XCTAssertEqual(m.refreshDeferred(at: t0.addingTimeInterval(1)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.verified)
        XCTAssertFalse(m.failure)
    }

    func testSnapshotReflectsPhasePermissionAndFailure() {
        var m = RefreshStateMachine(now: t0)
        var s = m.snapshot(now: t0, permissionGranted: false)
        XCTAssertFalse(s.permissionGranted)
        XCTAssertFalse(s.connected)
        XCTAssertFalse(s.isRefreshing)
        XCTAssertFalse(s.failure)

        _ = m.deviceAttached(at: t0)
        s = m.snapshot(now: t0, permissionGranted: true)
        XCTAssertTrue(s.connected)
        XCTAssertTrue(s.isRefreshing)
        XCTAssertFalse(s.verified)

        _ = m.liveReadSucceeded(66, at: t0.addingTimeInterval(0.1))
        s = m.snapshot(now: t0.addingTimeInterval(1), permissionGranted: true)
        XCTAssertEqual(s.percent, 66)
        XCTAssertTrue(s.verified)
        XCTAssertFalse(s.isRefreshing)
        XCTAssertEqual(s.updatedAt, t0.addingTimeInterval(0.1))

        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(2))
        s = m.snapshot(now: t0.addingTimeInterval(2.05), permissionGranted: true)
        XCTAssertTrue(s.isRefreshing)
        _ = m.liveReadFailed(at: t0.addingTimeInterval(2.1))
        _ = m.refreshCommandFailed(at: t0.addingTimeInterval(2.2))
        s = m.snapshot(now: t0.addingTimeInterval(3), permissionGranted: true)
        XCTAssertTrue(s.failure)
        XCTAssertTrue(s.verified)
        XCTAssertEqual(s.percent, 66)
    }
}
