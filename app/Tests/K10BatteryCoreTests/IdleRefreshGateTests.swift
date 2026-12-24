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
}
