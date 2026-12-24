import XCTest
@testable import K10BatteryCore

final class RefreshStateMachineTests: XCTestCase {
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

    func testAttachReadsWithoutSendingRefreshCommand() {
        var m = RefreshStateMachine(now: t0)
        XCTAssertEqual(m.deviceAttached(at: t0), [.readBattery])
        XCTAssertEqual(m.phase, .awaitingRead(nextAttemptAt: t0, attemptsLeft: 5))
        XCTAssertTrue(m.connected)
        XCTAssertFalse(m.verified)

        let readAt = t0.addingTimeInterval(0.05)
        XCTAssertEqual(m.batteryReadSucceeded(75, at: readAt), [.publishPowerSource(percent: 75)])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.connected)
        XCTAssertTrue(m.verified)
        XCTAssertEqual(m.percent, 75)
        XCTAssertEqual(m.updatedAt, readAt)
        XCTAssertNil(m.lastRefreshAt)

        let snap = m.snapshot(now: t0.addingTimeInterval(1), permissionGranted: true)
        XCTAssertEqual(snap.percent, 75)
        XCTAssertTrue(snap.verified)
        XCTAssertTrue(snap.connected)
        XCTAssertFalse(snap.isRefreshing)
    }

    func testManualRefreshHappyPath() {
        var m = verifiedSession(at: t0)
        XCTAssertNil(m.lastRefreshAt)
        let start = t0.addingTimeInterval(10)
        XCTAssertEqual(m.requestRefresh(.manual, at: start), [.sendRefreshCommand])
        XCTAssertEqual(m.phase, .awaitingAck(deadline: start.addingTimeInterval(3)))
        XCTAssertEqual(m.tick(at: start.addingTimeInterval(1)), [])

        let ackAt = start.addingTimeInterval(0.1)
        XCTAssertEqual(m.refreshAckReceived(at: ackAt), [])
        XCTAssertEqual(m.phase, .awaitingReconnect(deadline: ackAt.addingTimeInterval(20)))

        XCTAssertEqual(m.deviceDetached(at: start.addingTimeInterval(5.7)), [])
        XCTAssertEqual(m.phase, .pendingReconnect)
        XCTAssertFalse(m.verified)

        let attachAt = start.addingTimeInterval(6.1)
        XCTAssertEqual(m.deviceAttached(at: attachAt), [.readBattery])
        XCTAssertEqual(m.phase, .awaitingRead(nextAttemptAt: attachAt, attemptsLeft: 5))

        let readAt = start.addingTimeInterval(6.2)
        XCTAssertEqual(m.batteryReadSucceeded(75, at: readAt), [.publishPowerSource(percent: 75)])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.verified)
        XCTAssertEqual(m.percent, 75)
        XCTAssertEqual(m.updatedAt, readAt)
        XCTAssertEqual(m.lastRefreshAt, readAt)
    }

    func testSendFailureKeepsLastVerifiedValue() {
        var m = verifiedSession(at: t0)
        XCTAssertEqual(m.requestRefresh(.manual, at: t0.addingTimeInterval(10)), [.sendRefreshCommand])
        XCTAssertEqual(m.refreshCommandFailed(at: t0.addingTimeInterval(10.2)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.failure)
        XCTAssertEqual(m.lastFailureAt, t0.addingTimeInterval(10.2))
        XCTAssertTrue(m.connected)
        XCTAssertTrue(m.verified)
        XCTAssertEqual(m.percent, 80)
    }

    func testAckTimeout() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(10))
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(12.9)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(13.0)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.failure)
        XCTAssertEqual(m.lastFailureAt, t0.addingTimeInterval(13.0))
        XCTAssertTrue(m.verified)
    }

    func testAckWithoutDetachTimesOutToFailureInsteadOfStuckPendingReconnect() {
        // Found by TearPBT: ack received, then no detach arrives within the 20 s window.
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(10))
        _ = m.refreshAckReceived(at: t0.addingTimeInterval(10.1))
        XCTAssertEqual(m.phase, .awaitingReconnect(deadline: t0.addingTimeInterval(30.1)))
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(30.1)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.connected)
        XCTAssertTrue(m.failure)
        XCTAssertEqual(m.lastFailureAt, t0.addingTimeInterval(30.1))
        XCTAssertTrue(m.verified)
        XCTAssertEqual(m.percent, 80)
        // Not stuck: manual refresh is available again.
        XCTAssertEqual(m.requestRefresh(.manual, at: t0.addingTimeInterval(31)), [.sendRefreshCommand])
    }

    func testReadRetriesThenFailure() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(10))
        _ = m.refreshAckReceived(at: t0.addingTimeInterval(10.1))
        _ = m.deviceDetached(at: t0.addingTimeInterval(15.7))
        let attachAt = t0.addingTimeInterval(16.1)
        XCTAssertEqual(m.deviceAttached(at: attachAt), [.readBattery])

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
        XCTAssertEqual(m.percent, 80)
    }

    func testDetachGraceWithdrawsOnceAndQuitWithdraws() {
        var m = verifiedSession(at: t0)
        XCTAssertEqual(m.deviceDetached(at: t0.addingTimeInterval(1)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(10.9)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(11)), [.withdrawPowerSource])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(12)), [])
        XCTAssertEqual(m.quit(), [.withdrawPowerSource])
    }

    func testReattachWithinGraceCancelsWithdrawalAndCompletesPendingRefresh() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        _ = m.refreshAckReceived(at: t0.addingTimeInterval(1.1))
        _ = m.deviceDetached(at: t0.addingTimeInterval(2))
        XCTAssertEqual(m.deviceAttached(at: t0.addingTimeInterval(5)), [.readBattery])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(12)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(20)), [])
    }

    func testDetachDuringAwaitingAckWaitsForReconnectAndReads() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        XCTAssertEqual(m.deviceDetached(at: t0.addingTimeInterval(1.05)), [])
        XCTAssertEqual(m.phase, .pendingReconnect)
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(30)), [.withdrawPowerSource])
        XCTAssertEqual(m.deviceAttached(at: t0.addingTimeInterval(60)), [.readBattery])
    }

    func testReadTimeoutIsTreatedAsFailedAttempt() {
        var m = RefreshStateMachine(now: t0)
        _ = m.deviceAttached(at: t0)
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(14.9)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(15.0)), [])
        guard case .awaitingRead(let nextAt, let left) = m.phase else {
            return XCTFail("expected retry awaitingRead, got \(m.phase)")
        }
        XCTAssertEqual(left, 4)
        XCTAssertEqual(nextAt, t0.addingTimeInterval(16.0))
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(16.0)), [.readBattery])
    }

    func testAwayRefreshRespectsFailureBackoffButManualNeverDoes() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(10))
        _ = m.refreshCommandFailed(at: t0.addingTimeInterval(10.5))
        XCTAssertTrue(m.failure)

        // 119.5 s after the failure: backoff blocks the idle trigger.
        XCTAssertEqual(m.requestRefresh(.idle, at: t0.addingTimeInterval(130)), [])
        // Manual is never blocked by backoff and clears the failure.
        XCTAssertEqual(m.requestRefresh(.manual, at: t0.addingTimeInterval(131)), [.sendRefreshCommand])
        XCTAssertFalse(m.failure)

        _ = m.refreshCommandFailed(at: t0.addingTimeInterval(131.5))
        XCTAssertEqual(m.requestRefresh(.idle, at: t0.addingTimeInterval(250)), [])
        XCTAssertEqual(m.requestRefresh(.idle, at: t0.addingTimeInterval(252)), [.sendRefreshCommand])
    }

    func testRefreshRequiresConnectionAndNoRefreshInFlight() {
        var m = RefreshStateMachine(now: t0)
        XCTAssertEqual(m.requestRefresh(.manual, at: t0), [])
        XCTAssertEqual(m.requestRefresh(.idle, at: t0), [])

        _ = m.deviceAttached(at: t0)   // plain attach read pending
        XCTAssertEqual(m.requestRefresh(.manual, at: t0.addingTimeInterval(0.1)), [])
        XCTAssertEqual(m.requestRefresh(.idle, at: t0.addingTimeInterval(0.1)), [])

        _ = m.batteryReadSucceeded(80, at: t0.addingTimeInterval(0.2))
        XCTAssertEqual(m.requestRefresh(.manual, at: t0.addingTimeInterval(0.3)), [.sendRefreshCommand])
        XCTAssertEqual(m.requestRefresh(.manual, at: t0.addingTimeInterval(0.4)), [])
        XCTAssertEqual(m.requestRefresh(.idle, at: t0.addingTimeInterval(0.4)), [])
    }

    func testTicksNeverStartARefreshOnTheirOwn() {
        var m = verifiedSession(at: t0)
        m.noteActivity(at: t0.addingTimeInterval(10))
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(301)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(1000)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(100_000)), [])
        XCTAssertEqual(m.phase, .idle)
    }

    func testKeyboardAwakeWindowFromAttachAndActivity() {
        var m = RefreshStateMachine(now: t0)
        XCTAssertFalse(m.isKeyboardAwake(at: t0))
        _ = m.deviceAttached(at: t0)
        XCTAssertTrue(m.isKeyboardAwake(at: t0.addingTimeInterval(479)))
        XCTAssertFalse(m.isKeyboardAwake(at: t0.addingTimeInterval(481)))

        m.noteActivity(at: t0.addingTimeInterval(100))
        XCTAssertTrue(m.isKeyboardAwake(at: t0.addingTimeInterval(579)))
        XCTAssertFalse(m.isKeyboardAwake(at: t0.addingTimeInterval(581)))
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
