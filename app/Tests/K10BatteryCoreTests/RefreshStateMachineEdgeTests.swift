import XCTest
@testable import K10BatteryCore

/// Edge cases and ignored-callback paths of the refresh state machine.
final class RefreshStateMachineEdgeTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func verifiedSession(at base: Date, percent: Int = 80) -> RefreshStateMachine {
        var m = RefreshStateMachine(now: base)
        XCTAssertEqual(m.deviceAttached(at: base), [.readBattery])
        XCTAssertEqual(
            m.batteryReadSucceeded(percent, at: base.addingTimeInterval(0.05)),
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
        XCTAssertEqual(m.phase, before.phase)
        XCTAssertEqual(m.percent, before.percent)
        XCTAssertEqual(m.verified, before.verified)
        XCTAssertEqual(m.failure, before.failure)
        XCTAssertEqual(m.lastRefreshAt, before.lastRefreshAt)
    }

    func testDuplicateAckIsIgnored() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        _ = m.refreshAckReceived(at: t0.addingTimeInterval(1.1))
        let deadline = t0.addingTimeInterval(21.1)
        XCTAssertEqual(m.phase, .awaitingReconnect(deadline: deadline))
        XCTAssertEqual(m.refreshAckReceived(at: t0.addingTimeInterval(2)), [])
        XCTAssertEqual(m.phase, .awaitingReconnect(deadline: deadline))
    }

    func testCommandFailedIsIgnoredOutsideAwaitingAck() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        _ = m.refreshAckReceived(at: t0.addingTimeInterval(1.1))
        XCTAssertEqual(m.refreshCommandFailed(at: t0.addingTimeInterval(1.2)), [])
        XCTAssertEqual(m.phase, .awaitingReconnect(deadline: t0.addingTimeInterval(21.1)))
        XCTAssertFalse(m.failure)
    }

    func testDuplicateAttachWhileReadingIsIgnored() {
        var m = RefreshStateMachine(now: t0)
        XCTAssertEqual(m.deviceAttached(at: t0), [.readBattery])
        XCTAssertEqual(m.deviceAttached(at: t0.addingTimeInterval(0.1)), [])
        XCTAssertEqual(m.phase, .awaitingRead(nextAttemptAt: t0, attemptsLeft: 5))
    }

    func testDetachDuringAttachReadWaitsForReattachAndReadsAgain() {
        var m = RefreshStateMachine(now: t0)
        _ = m.deviceAttached(at: t0)
        XCTAssertEqual(m.deviceDetached(at: t0.addingTimeInterval(1)), [])
        XCTAssertEqual(m.phase, .pendingReconnect)
        XCTAssertFalse(m.connected)
        XCTAssertEqual(m.batteryReadSucceeded(50, at: t0.addingTimeInterval(1.5)), [])
        XCTAssertEqual(m.deviceAttached(at: t0.addingTimeInterval(5)), [.readBattery])
        XCTAssertEqual(m.phase, .awaitingRead(nextAttemptAt: t0.addingTimeInterval(5), attemptsLeft: 5))
        XCTAssertEqual(m.batteryReadSucceeded(55, at: t0.addingTimeInterval(5.1)), [.publishPowerSource(percent: 55)])
        XCTAssertTrue(m.verified)
        XCTAssertNil(m.lastRefreshAt)
    }

    func testReadSuccessClampsOutOfRangeValues() {
        var high = RefreshStateMachine(now: t0)
        _ = high.deviceAttached(at: t0)
        XCTAssertEqual(high.batteryReadSucceeded(150, at: t0.addingTimeInterval(0.1)), [.publishPowerSource(percent: 100)])
        XCTAssertEqual(high.percent, 100)

        var low = RefreshStateMachine(now: t0)
        _ = low.deviceAttached(at: t0)
        XCTAssertEqual(low.batteryReadSucceeded(-5, at: t0.addingTimeInterval(0.1)), [.publishPowerSource(percent: 0)])
        XCTAssertEqual(low.percent, 0)
    }

    func testReconnectTimeoutWhileDisconnectedBecomesPendingReconnect() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(1))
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

    func testDetachInIdleThenAttachStartsPlainReadNotRefresh() {
        var m = verifiedSession(at: t0)
        XCTAssertEqual(m.deviceDetached(at: t0.addingTimeInterval(1)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertFalse(m.connected)
        XCTAssertFalse(m.verified)
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(11)), [.withdrawPowerSource])
        XCTAssertEqual(m.deviceAttached(at: t0.addingTimeInterval(20)), [.readBattery])
        XCTAssertEqual(m.phase, .awaitingRead(nextAttemptAt: t0.addingTimeInterval(20), attemptsLeft: 5))
    }

    func testAwayRefreshBlockedByBackoffButAllowedAfterIt() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        _ = m.refreshCommandFailed(at: t0.addingTimeInterval(1.5))
        XCTAssertEqual(m.requestRefresh(.idle, at: t0.addingTimeInterval(100)), [])
        XCTAssertEqual(m.requestRefresh(.idle, at: t0.addingTimeInterval(121.5)), [.sendRefreshCommand])
    }

    func testRefreshDeferredReturnsToIdleWithoutFailure() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        XCTAssertEqual(m.refreshDeferred(at: t0.addingTimeInterval(1.1)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertFalse(m.failure)
        XCTAssertNil(m.lastFailureAt)
        XCTAssertTrue(m.verified)
        XCTAssertEqual(m.percent, 80)
        // No backoff: an immediate manual retry is allowed.
        XCTAssertEqual(m.requestRefresh(.manual, at: t0.addingTimeInterval(1.2)), [.sendRefreshCommand])
    }

    func testRefreshDeferredDuringAttachReadReturnsToIdle() {
        var m = RefreshStateMachine(now: t0)
        _ = m.deviceAttached(at: t0)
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

        _ = m.batteryReadSucceeded(66, at: t0.addingTimeInterval(0.1))
        s = m.snapshot(now: t0.addingTimeInterval(1), permissionGranted: true)
        XCTAssertEqual(s.percent, 66)
        XCTAssertTrue(s.verified)
        XCTAssertFalse(s.isRefreshing)
        XCTAssertEqual(s.updatedAt, t0.addingTimeInterval(0.1))

        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(2))
        _ = m.refreshCommandFailed(at: t0.addingTimeInterval(2.1))
        s = m.snapshot(now: t0.addingTimeInterval(3), permissionGranted: true)
        XCTAssertTrue(s.failure)
        XCTAssertTrue(s.verified)
        XCTAssertEqual(s.percent, 66)
    }
}
