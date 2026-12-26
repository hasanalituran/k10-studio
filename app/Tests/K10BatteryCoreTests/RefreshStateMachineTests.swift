import XCTest
@testable import K10BatteryCore

final class RefreshStateMachineTests: XCTestCase {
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

    /// Drive a manual refresh onto the legacy B2 30 path: live read fails, command is sent.
    @discardableResult
    private func startLegacyRefresh(_ m: inout RefreshStateMachine, at start: Date) -> Date {
        XCTAssertEqual(m.requestRefresh(.manual, at: start), [.readLiveBattery])
        let failAt = start.addingTimeInterval(0.1)
        XCTAssertEqual(m.liveReadFailed(at: failAt), [.sendRefreshCommand])
        XCTAssertEqual(m.phase, .awaitingAck(deadline: failAt.addingTimeInterval(3)))
        return failAt
    }

    func testAttachTriesLiveReadWithoutSendingRefreshCommand() {
        var m = RefreshStateMachine(now: t0)
        XCTAssertEqual(m.deviceAttached(at: t0), [.readLiveBattery])
        XCTAssertEqual(m.phase, .awaitingLiveRead(deadline: t0.addingTimeInterval(3), fallback: .readBattery))
        XCTAssertTrue(m.connected)
        XCTAssertFalse(m.verified)

        let readAt = t0.addingTimeInterval(0.05)
        XCTAssertEqual(m.liveReadSucceeded(75, at: readAt), [.publishPowerSource(percent: 75)])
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

    func testAttachLiveReadFailureFallsBackToPlainStoredReportRead() {
        var m = RefreshStateMachine(now: t0)
        XCTAssertEqual(m.deviceAttached(at: t0), [.readLiveBattery])
        let failAt = t0.addingTimeInterval(0.4)
        XCTAssertEqual(m.liveReadFailed(at: failAt), [.readBattery])
        XCTAssertEqual(m.phase, .awaitingRead(nextAttemptAt: failAt, attemptsLeft: 5))
        let readAt = failAt.addingTimeInterval(0.05)
        XCTAssertEqual(m.batteryReadSucceeded(74, at: readAt), [.publishPowerSource(percent: 74)])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.verified)
        XCTAssertNil(m.lastRefreshAt)
    }

    func testAttachLiveReadTimeoutFallsBackToPlainRead() {
        var m = RefreshStateMachine(now: t0)
        _ = m.deviceAttached(at: t0)
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(2.9)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(3.0)), [.readBattery])
        XCTAssertEqual(m.phase, .awaitingRead(nextAttemptAt: t0.addingTimeInterval(3.0), attemptsLeft: 5))
        XCTAssertFalse(m.failure)
    }

    func testManualLiveRefreshHappyPath() {
        var m = verifiedSession(at: t0)
        XCTAssertNil(m.lastRefreshAt)
        let start = t0.addingTimeInterval(10)
        XCTAssertEqual(m.requestRefresh(.manual, at: start), [.readLiveBattery])
        XCTAssertEqual(m.phase, .awaitingLiveRead(deadline: start.addingTimeInterval(3), fallback: .refreshCommand))
        XCTAssertTrue(m.snapshot(now: start.addingTimeInterval(0.1), permissionGranted: true).isRefreshing)
        XCTAssertEqual(m.tick(at: start.addingTimeInterval(1)), [])

        let liveAt = start.addingTimeInterval(0.05)
        XCTAssertEqual(m.liveReadSucceeded(76, at: liveAt), [.publishPowerSource(percent: 76)])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.verified)
        XCTAssertFalse(m.failure)
        XCTAssertEqual(m.percent, 76)
        XCTAssertEqual(m.updatedAt, liveAt)
        XCTAssertEqual(m.lastRefreshAt, liveAt)
    }

    func testManualFallbackToLegacyRefreshHappyPath() {
        var m = verifiedSession(at: t0)
        let start = t0.addingTimeInterval(10)
        let failAt = startLegacyRefresh(&m, at: start)
        XCTAssertEqual(m.tick(at: failAt.addingTimeInterval(1)), [])

        let ackAt = failAt.addingTimeInterval(0.1)
        XCTAssertEqual(m.refreshAckReceived(at: ackAt), [])
        XCTAssertEqual(m.phase, .awaitingReconnect(deadline: ackAt.addingTimeInterval(20)))

        XCTAssertEqual(m.deviceDetached(at: failAt.addingTimeInterval(5.7)), [])
        XCTAssertEqual(m.phase, .pendingReconnect)
        XCTAssertFalse(m.verified)

        let attachAt = failAt.addingTimeInterval(6.1)
        XCTAssertEqual(m.deviceAttached(at: attachAt), [.readBattery])
        XCTAssertEqual(m.phase, .awaitingRead(nextAttemptAt: attachAt, attemptsLeft: 5))

        let readAt = failAt.addingTimeInterval(6.2)
        XCTAssertEqual(m.batteryReadSucceeded(75, at: readAt), [.publishPowerSource(percent: 75)])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.verified)
        XCTAssertEqual(m.percent, 75)
        XCTAssertEqual(m.updatedAt, readAt)
        XCTAssertEqual(m.lastRefreshAt, readAt)
    }

    func testSendFailureKeepsLastVerifiedValue() {
        var m = verifiedSession(at: t0)
        let start = t0.addingTimeInterval(10)
        let failAt = startLegacyRefresh(&m, at: start)
        XCTAssertEqual(m.refreshCommandFailed(at: failAt.addingTimeInterval(0.2)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.failure)
        XCTAssertEqual(m.lastFailureAt, failAt.addingTimeInterval(0.2))
        XCTAssertTrue(m.connected)
        XCTAssertTrue(m.verified)
        XCTAssertEqual(m.percent, 80)
    }

    func testAckTimeout() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(10))
        XCTAssertEqual(m.liveReadFailed(at: t0.addingTimeInterval(10.1)), [.sendRefreshCommand])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(13.0)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(13.1)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.failure)
        XCTAssertEqual(m.lastFailureAt, t0.addingTimeInterval(13.1))
        XCTAssertTrue(m.verified)
    }

    func testLiveReadTimeoutFallsBackToSendCommand() {
        var m = verifiedSession(at: t0)
        let start = t0.addingTimeInterval(10)
        XCTAssertEqual(m.requestRefresh(.manual, at: start), [.readLiveBattery])
        XCTAssertEqual(m.tick(at: start.addingTimeInterval(2.9)), [])
        XCTAssertEqual(m.tick(at: start.addingTimeInterval(3.0)), [.sendRefreshCommand])
        XCTAssertEqual(m.phase, .awaitingAck(deadline: start.addingTimeInterval(6.0)))
    }

    func testAckWithoutDetachTimesOutToFailureInsteadOfStuckPendingReconnect() {
        // Found by TearPBT: ack received, then no detach arrives within the 20 s window.
        var m = verifiedSession(at: t0)
        let start = t0.addingTimeInterval(10)
        let failAt = startLegacyRefresh(&m, at: start)
        let ackAt = failAt.addingTimeInterval(0.1)
        _ = m.refreshAckReceived(at: ackAt)
        XCTAssertEqual(m.phase, .awaitingReconnect(deadline: ackAt.addingTimeInterval(20)))
        XCTAssertEqual(m.tick(at: ackAt.addingTimeInterval(20)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.connected)
        XCTAssertTrue(m.failure)
        XCTAssertEqual(m.lastFailureAt, ackAt.addingTimeInterval(20))
        XCTAssertTrue(m.verified)
        XCTAssertEqual(m.percent, 80)
        // Not stuck: manual refresh is available again.
        let retry = ackAt.addingTimeInterval(21)
        XCTAssertEqual(m.requestRefresh(.manual, at: retry), [.readLiveBattery])
    }

    func testAutoRefreshLiveHappyPath() {
        var m = verifiedSession(at: t0)
        let start = t0.addingTimeInterval(10)
        XCTAssertEqual(m.requestRefresh(.auto, at: start), [.readLiveBattery])
        XCTAssertEqual(m.phase, .awaitingLiveRead(deadline: start.addingTimeInterval(3), fallback: .none))
        XCTAssertEqual(m.tick(at: start.addingTimeInterval(1)), [])
        let liveAt = start.addingTimeInterval(0.05)
        XCTAssertEqual(m.liveReadSucceeded(73, at: liveAt), [.publishPowerSource(percent: 73)])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertTrue(m.verified)
        XCTAssertFalse(m.failure)
        XCTAssertEqual(m.lastRefreshAt, liveAt)
    }

    func testAutoRefreshFailureIsQuietAndNeverSendsRefreshCommand() {
        var m = verifiedSession(at: t0)
        let start = t0.addingTimeInterval(10)
        XCTAssertEqual(m.requestRefresh(.auto, at: start), [.readLiveBattery])
        XCTAssertEqual(m.liveReadFailed(at: start.addingTimeInterval(0.05)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertFalse(m.failure)
        XCTAssertNil(m.lastFailureAt)
        XCTAssertTrue(m.verified)
        XCTAssertEqual(m.percent, 80)
        XCTAssertNil(m.lastRefreshAt)
        // No backoff: the next auto refresh is allowed immediately.
        XCTAssertEqual(m.requestRefresh(.auto, at: start.addingTimeInterval(0.1)), [.readLiveBattery])
    }

    func testAutoRefreshTimeoutIsQuiet() {
        var m = verifiedSession(at: t0)
        let start = t0.addingTimeInterval(10)
        XCTAssertEqual(m.requestRefresh(.auto, at: start), [.readLiveBattery])
        XCTAssertEqual(m.tick(at: start.addingTimeInterval(2.9)), [])
        XCTAssertEqual(m.tick(at: start.addingTimeInterval(3.0)), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertFalse(m.failure)
        XCTAssertEqual(m.percent, 80)
        XCTAssertTrue(m.verified)
    }

    func testAutoRefreshIgnoresFailureBackoffAndClearsFailure() {
        var m = verifiedSession(at: t0)
        let start = t0.addingTimeInterval(10)
        let failAt = startLegacyRefresh(&m, at: start)
        _ = m.refreshCommandFailed(at: failAt.addingTimeInterval(0.4))
        XCTAssertTrue(m.failure)
        // Idle is still blocked by backoff...
        XCTAssertEqual(m.requestRefresh(.idle, at: start.addingTimeInterval(1)), [])
        // ...but auto (live-only) is not blocked and clears the stale failure flag.
        XCTAssertEqual(m.requestRefresh(.auto, at: start.addingTimeInterval(1)), [.readLiveBattery])
        XCTAssertFalse(m.failure)
        XCTAssertEqual(m.phase, .awaitingLiveRead(deadline: start.addingTimeInterval(4), fallback: .none))
    }

    func testAutoRefreshRequiresConnectionAndIdlePhase() {
        var m = RefreshStateMachine(now: t0)
        XCTAssertEqual(m.requestRefresh(.auto, at: t0), [])
        _ = m.deviceAttached(at: t0)
        XCTAssertEqual(m.requestRefresh(.auto, at: t0.addingTimeInterval(0.1)), [])
        _ = m.liveReadSucceeded(80, at: t0.addingTimeInterval(0.2))
        XCTAssertEqual(m.requestRefresh(.auto, at: t0.addingTimeInterval(0.3)), [.readLiveBattery])
        XCTAssertEqual(m.requestRefresh(.auto, at: t0.addingTimeInterval(0.4)), [])
    }

    func testReadRetriesThenFailure() {
        var m = verifiedSession(at: t0)
        let start = t0.addingTimeInterval(10)
        let failAt = startLegacyRefresh(&m, at: start)
        let ackAt = failAt.addingTimeInterval(0.1)
        _ = m.refreshAckReceived(at: ackAt)
        _ = m.deviceDetached(at: failAt.addingTimeInterval(5.7))
        let attachAt = failAt.addingTimeInterval(6.1)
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
        _ = m.liveReadFailed(at: t0.addingTimeInterval(1.05))
        _ = m.refreshAckReceived(at: t0.addingTimeInterval(1.1))
        _ = m.deviceDetached(at: t0.addingTimeInterval(2))
        XCTAssertEqual(m.deviceAttached(at: t0.addingTimeInterval(5)), [.readBattery])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(12)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(20)), [])
    }

    func testDetachDuringAwaitingAckWaitsForReconnectAndReads() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        _ = m.liveReadFailed(at: t0.addingTimeInterval(1.05))
        XCTAssertEqual(m.deviceDetached(at: t0.addingTimeInterval(1.1)), [])
        XCTAssertEqual(m.phase, .pendingReconnect)
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(30)), [.withdrawPowerSource])
        XCTAssertEqual(m.deviceAttached(at: t0.addingTimeInterval(60)), [.readBattery])
    }

    func testDetachDuringLiveReadWaitsForReconnectAndReads() {
        var m = verifiedSession(at: t0)
        _ = m.requestRefresh(.manual, at: t0.addingTimeInterval(1))
        XCTAssertEqual(m.phase, .awaitingLiveRead(deadline: t0.addingTimeInterval(4), fallback: .refreshCommand))
        XCTAssertEqual(m.deviceDetached(at: t0.addingTimeInterval(1.1)), [])
        XCTAssertEqual(m.phase, .pendingReconnect)
        // A stray live-read callback arriving after the detach is ignored.
        XCTAssertEqual(m.liveReadSucceeded(50, at: t0.addingTimeInterval(1.2)), [])
        XCTAssertEqual(m.liveReadFailed(at: t0.addingTimeInterval(1.2)), [])
        XCTAssertEqual(m.phase, .pendingReconnect)
        XCTAssertEqual(m.deviceAttached(at: t0.addingTimeInterval(5)), [.readBattery])
    }

    func testReadTimeoutIsTreatedAsFailedAttempt() {
        var m = RefreshStateMachine(now: t0)
        _ = m.deviceAttached(at: t0)
        _ = m.liveReadFailed(at: t0.addingTimeInterval(0.1))
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(15.0)), [])
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(15.1)), [])
        guard case .awaitingRead(let nextAt, let left) = m.phase else {
            return XCTFail("expected retry awaitingRead, got \(m.phase)")
        }
        XCTAssertEqual(left, 4)
        XCTAssertEqual(nextAt, t0.addingTimeInterval(16.1))
        XCTAssertEqual(m.tick(at: t0.addingTimeInterval(16.1)), [.readBattery])
    }

    func testAwayRefreshRespectsFailureBackoffButManualNeverDoes() {
        var m = verifiedSession(at: t0)
        let start = t0.addingTimeInterval(10)
        let failAt = startLegacyRefresh(&m, at: start)
        _ = m.refreshCommandFailed(at: failAt.addingTimeInterval(0.4))
        XCTAssertTrue(m.failure)

        // 119.5 s after the failure: backoff blocks the idle trigger.
        XCTAssertEqual(m.requestRefresh(.idle, at: t0.addingTimeInterval(130)), [])
        // Manual is never blocked by backoff and clears the failure.
        XCTAssertEqual(m.requestRefresh(.manual, at: t0.addingTimeInterval(131)), [.readLiveBattery])
        XCTAssertFalse(m.failure)

        _ = m.liveReadFailed(at: t0.addingTimeInterval(131.1))
        _ = m.refreshCommandFailed(at: t0.addingTimeInterval(131.5))
        XCTAssertEqual(m.requestRefresh(.idle, at: t0.addingTimeInterval(250)), [])
        XCTAssertEqual(m.requestRefresh(.idle, at: t0.addingTimeInterval(252)), [.readLiveBattery])
    }

    func testRefreshRequiresConnectionAndNoRefreshInFlight() {
        var m = RefreshStateMachine(now: t0)
        XCTAssertEqual(m.requestRefresh(.manual, at: t0), [])
        XCTAssertEqual(m.requestRefresh(.idle, at: t0), [])

        _ = m.deviceAttached(at: t0)   // connect live read pending
        XCTAssertEqual(m.requestRefresh(.manual, at: t0.addingTimeInterval(0.1)), [])
        XCTAssertEqual(m.requestRefresh(.idle, at: t0.addingTimeInterval(0.1)), [])

        _ = m.liveReadSucceeded(80, at: t0.addingTimeInterval(0.2))
        XCTAssertEqual(m.requestRefresh(.manual, at: t0.addingTimeInterval(0.3)), [.readLiveBattery])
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

    func testAttachAndLiveSuccessExposeLiveCapability() {
        var m = RefreshStateMachine(now: t0)
        XCTAssertEqual(m.liveRefreshStatus, .unknown)
        XCTAssertNil(m.lastReadWasLive)
        XCTAssertEqual(m.deviceAttached(at: t0), [.readLiveBattery])
        XCTAssertEqual(m.liveRefreshStatus, .unknown)
        let readAt = t0.addingTimeInterval(0.05)
        XCTAssertEqual(m.liveReadSucceeded(75, at: readAt), [.publishPowerSource(percent: 75)])
        XCTAssertEqual(m.liveRefreshStatus, .live)
        XCTAssertEqual(m.lastReadWasLive, true)
        XCTAssertEqual(m.lastLiveReadAt, readAt)
    }

    func testAutoUnsupportedLiveFailureIsQuietAndRecordsCapability() {
        var m = verifiedSession(at: t0)
        let start = t0.addingTimeInterval(10)
        XCTAssertEqual(m.requestRefresh(.auto, at: start), [.readLiveBattery])
        XCTAssertEqual(
            m.liveReadFailed(at: start.addingTimeInterval(0.05), kind: .unsupported, reason: "Firmware mismatch"),
            []
        )
        XCTAssertEqual(m.phase, .idle)
        XCTAssertEqual(m.liveRefreshStatus, .unsupported("Firmware mismatch"))
        XCTAssertFalse(m.failure)
        XCTAssertTrue(m.verified)
        XCTAssertEqual(m.percent, 80)
    }

    func testAutoTemporaryLiveFailureRecordsFailedStatus() {
        var m = verifiedSession(at: t0)
        let start = t0.addingTimeInterval(10)
        _ = m.requestRefresh(.auto, at: start)
        XCTAssertEqual(
            m.liveReadFailed(at: start.addingTimeInterval(0.05), kind: .temporary, reason: "Read failed"),
            []
        )
        XCTAssertEqual(m.liveRefreshStatus, .failed("Read failed"))
        XCTAssertFalse(m.failure)
    }

    func testFallbackReadKeepsLiveFailureStatusAndMarksNonLiveRead() {
        var m = RefreshStateMachine(now: t0)
        XCTAssertEqual(m.deviceAttached(at: t0), [.readLiveBattery])
        XCTAssertEqual(
            m.liveReadFailed(at: t0.addingTimeInterval(0.05), kind: .unsupported, reason: "Firmware mismatch"),
            [.readBattery]
        )
        XCTAssertEqual(m.batteryReadSucceeded(74, at: t0.addingTimeInterval(0.1)), [.publishPowerSource(percent: 74)])
        XCTAssertEqual(m.lastReadWasLive, false)
        XCTAssertEqual(m.liveRefreshStatus, .unsupported("Firmware mismatch"))
        XCTAssertTrue(m.verified)
    }

    func testManualUnsupportedLiveFailureStillFallsBackToRefreshCommand() {
        var m = verifiedSession(at: t0)
        let start = t0.addingTimeInterval(10)
        XCTAssertEqual(m.requestRefresh(.manual, at: start), [.readLiveBattery])
        let failAt = start.addingTimeInterval(0.05)
        XCTAssertEqual(
            m.liveReadFailed(at: failAt, kind: .unsupported, reason: "Firmware mismatch"),
            [.sendRefreshCommand]
        )
        XCTAssertEqual(m.liveRefreshStatus, .unsupported("Firmware mismatch"))
        XCTAssertEqual(m.phase, .awaitingAck(deadline: failAt.addingTimeInterval(3)))
        XCTAssertEqual(m.refreshCommandFailed(at: failAt.addingTimeInterval(0.2)), [])
        XCTAssertTrue(m.failure)
        XCTAssertEqual(m.liveRefreshStatus, .unsupported("Firmware mismatch"))
    }

    func testLiveRefreshIntervalShortensAtLowBattery() {
        XCTAssertEqual(RefreshConfig.liveRefreshInterval(for: nil), 60)
        XCTAssertEqual(RefreshConfig.liveRefreshInterval(for: 21), 60)
        XCTAssertEqual(RefreshConfig.liveRefreshInterval(for: 20), 30)
        XCTAssertEqual(RefreshConfig.liveRefreshInterval(for: 0), 30)
    }

    func testFallbackReadAfterDetachDoesNotRetainLiveCapability() {
        var m = verifiedSession(at: t0)
        XCTAssertEqual(m.liveRefreshStatus, .live)
        let start = t0.addingTimeInterval(10)
        XCTAssertEqual(m.requestRefresh(.auto, at: start), [.readLiveBattery])
        XCTAssertEqual(m.deviceDetached(at: start.addingTimeInterval(0.1)), [])
        XCTAssertEqual(m.phase, .pendingReconnect)

        let attachAt = start.addingTimeInterval(5)
        XCTAssertEqual(m.deviceAttached(at: attachAt), [.readBattery])
        XCTAssertEqual(m.liveRefreshStatus, .unknown)
        XCTAssertNil(m.lastReadWasLive)

        let readAt = attachAt.addingTimeInterval(0.05)
        XCTAssertEqual(m.batteryReadSucceeded(75, at: readAt), [.publishPowerSource(percent: 75)])
        XCTAssertEqual(m.lastReadWasLive, false)
        XCTAssertEqual(m.liveRefreshStatus, .unknown)
    }
}
