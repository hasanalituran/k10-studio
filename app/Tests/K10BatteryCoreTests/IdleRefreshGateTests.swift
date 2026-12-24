import XCTest
@testable import K10BatteryCore

final class IdleRefreshGateTests: XCTestCase {
    func testNeverTriggersWithoutIdleMeasurement() {
        var g = IdleRefreshGate(idleThreshold: 300)
        XCTAssertFalse(g.update(systemIdle: nil, away: false))
        XCTAssertFalse(g.didAttempt)
    }

    func testTriggersOnceAfterIdleThreshold() {
        var g = IdleRefreshGate(idleThreshold: 300)
        XCTAssertFalse(g.update(systemIdle: 299.9, away: false))
        XCTAssertTrue(g.update(systemIdle: 300, away: false))
        g.markAttempted()
        XCTAssertTrue(g.didAttempt)
        XCTAssertFalse(g.update(systemIdle: 301, away: false))
        XCTAssertFalse(g.update(systemIdle: 900, away: false))
    }

    func testInputResetsTheGate() {
        var g = IdleRefreshGate(idleThreshold: 300)
        XCTAssertTrue(g.update(systemIdle: 300, away: false))
        g.markAttempted()
        XCTAssertFalse(g.update(systemIdle: 5, away: false))   // user typed / moved mouse
        XCTAssertFalse(g.didAttempt)
        XCTAssertFalse(g.update(systemIdle: 299, away: false))
        XCTAssertTrue(g.update(systemIdle: 300, away: false))
    }

    func testAwayResetsAndBlocksTheGate() {
        var g = IdleRefreshGate(idleThreshold: 300)
        XCTAssertFalse(g.update(systemIdle: 400, away: true))
        XCTAssertFalse(g.didAttempt)
        XCTAssertTrue(g.update(systemIdle: 400, away: false))
        g.markAttempted()
        XCTAssertFalse(g.update(systemIdle: 500, away: true))
        XCTAssertFalse(g.didAttempt)
        XCTAssertTrue(g.update(systemIdle: 500, away: false))
    }

    func testUnmarkedAttemptKeepsSignallingUntilMarked() {
        var g = IdleRefreshGate(idleThreshold: 300)
        XCTAssertTrue(g.update(systemIdle: 300, away: false))
        XCTAssertTrue(g.update(systemIdle: 301, away: false))
        g.markAttempted()
        XCTAssertFalse(g.update(systemIdle: 302, away: false))
    }

    func testManualRefreshWhileIdleConsumesTheIdlePeriod() {
        var g = IdleRefreshGate(idleThreshold: 300)
        // A manual refresh marks the gate while the system is already idle.
        g.markAttempted()
        XCTAssertFalse(g.update(systemIdle: 350, away: false))
        XCTAssertFalse(g.update(systemIdle: 351, away: false))
        // Real input ends the idle period; the next idle period may trigger again.
        XCTAssertFalse(g.update(systemIdle: 5, away: false))
        XCTAssertTrue(g.update(systemIdle: 300, away: false))
    }

    func testAdaptiveThresholdSelection() {
        XCTAssertEqual(IdleRefreshGate.adaptiveThreshold(lastKnownPercent: 100), 300)
        XCTAssertEqual(IdleRefreshGate.adaptiveThreshold(lastKnownPercent: 26), 300)
        XCTAssertEqual(IdleRefreshGate.adaptiveThreshold(lastKnownPercent: 25), 120)
        XCTAssertEqual(IdleRefreshGate.adaptiveThreshold(lastKnownPercent: 20), 120)
        XCTAssertEqual(IdleRefreshGate.adaptiveThreshold(lastKnownPercent: 0), 120)
        XCTAssertEqual(IdleRefreshGate.adaptiveThreshold(lastKnownPercent: nil), 300)
    }

    func testAdaptiveThresholdTriggersAfterTwoMinutesWhenLow() {
        var g = IdleRefreshGate()
        let low = IdleRefreshGate.adaptiveThreshold(lastKnownPercent: 18)
        XCTAssertFalse(g.update(systemIdle: 119, away: false, threshold: low))
        XCTAssertTrue(g.update(systemIdle: 120, away: false, threshold: low))
        g.markAttempted()
        XCTAssertFalse(g.update(systemIdle: 130, away: false, threshold: low))
        // Input resets the gate; the next low-battery idle period may trigger again.
        XCTAssertFalse(g.update(systemIdle: 3, away: false, threshold: low))
        XCTAssertTrue(g.update(systemIdle: 120, away: false, threshold: low))
    }

    func testThresholdChangeMidIdlePeriod() {
        var g = IdleRefreshGate()
        // At 125 s idle the normal 5-minute threshold is not met yet.
        XCTAssertFalse(g.update(systemIdle: 125, away: false, threshold: 300))
        // A refresh reports 24% while the user is still idle: the gate is still unmarked and
        // now the 2-minute threshold is satisfied, so the low-battery idle refresh may fire.
        XCTAssertTrue(g.update(systemIdle: 125, away: false, threshold: 120))
    }

    func testAdaptiveThresholdStillBlockedWhileAway() {
        var g = IdleRefreshGate()
        XCTAssertFalse(g.update(systemIdle: 500, away: true, threshold: 120))
        XCTAssertFalse(g.didAttempt)
        XCTAssertTrue(g.update(systemIdle: 500, away: false, threshold: 120))
    }
}
