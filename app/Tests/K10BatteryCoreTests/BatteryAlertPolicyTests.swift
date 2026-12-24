import XCTest
@testable import K10BatteryCore

final class BatteryAlertPolicyTests: XCTestCase {
    func testHealthyBatteryNeverAlerts() {
        var policy = BatteryAlertPolicy()
        for percent in [100, 80, 50, 30, 21] {
            XCTAssertEqual(policy.observe(percent: percent), [])
        }
        XCTAssertFalse(policy.lowFired)
        XCTAssertFalse(policy.criticalFired)
    }

    func testLowAlertFiresOnce() {
        var policy = BatteryAlertPolicy()
        XCTAssertEqual(policy.observe(percent: 20), [.low])
        XCTAssertEqual(policy.observe(percent: 19), [])
        XCTAssertEqual(policy.observe(percent: 18), [])
        XCTAssertEqual(policy.observe(percent: 20), [])
        XCTAssertTrue(policy.lowFired)
        XCTAssertFalse(policy.criticalFired)
    }

    func testCriticalAlertFiresOnceAfterLow() {
        var policy = BatteryAlertPolicy()
        XCTAssertEqual(policy.observe(percent: 20), [.low])
        XCTAssertEqual(policy.observe(percent: 11), [])
        XCTAssertEqual(policy.observe(percent: 10), [.critical])
        XCTAssertEqual(policy.observe(percent: 9), [])
        XCTAssertEqual(policy.observe(percent: 5), [])
    }

    func testJumpStraightToCriticalOnlyEmitsCritical() {
        var policy = BatteryAlertPolicy()
        XCTAssertEqual(policy.observe(percent: 8), [.critical])
        XCTAssertTrue(policy.lowFired)
        XCTAssertTrue(policy.criticalFired)
        // Recovery to 22% is below the low hysteresis point (25%), so low stays fired...
        XCTAssertEqual(policy.observe(percent: 22), [])
        XCTAssertEqual(policy.observe(percent: 18), [])
        // ...but 22% is above the critical re-arm point (15%), so a new drop to 10% fires critical again.
        XCTAssertEqual(policy.observe(percent: 10), [.critical])
        // Low never re-armed (no 25% reading), so 20% stays silent.
        XCTAssertEqual(policy.observe(percent: 20), [])
    }

    func testLowReArmsOnlyAfterFivePointHysteresis() {
        var policy = BatteryAlertPolicy()
        XCTAssertEqual(policy.observe(percent: 20), [.low])
        XCTAssertEqual(policy.observe(percent: 24), [])
        XCTAssertEqual(policy.observe(percent: 20), [])
        XCTAssertEqual(policy.observe(percent: 25), [])
        XCTAssertEqual(policy.observe(percent: 20), [.low])
    }

    func testCriticalReArmsOnlyAfterFivePointHysteresis() {
        var policy = BatteryAlertPolicy()
        XCTAssertEqual(policy.observe(percent: 10), [.critical])
        XCTAssertEqual(policy.observe(percent: 14), [])
        XCTAssertEqual(policy.observe(percent: 10), [])
        XCTAssertEqual(policy.observe(percent: 15), [])
        // Critical is armed again; 16..20 still caps at low (which is still fired from the jump).
        XCTAssertEqual(policy.observe(percent: 10), [.critical])
    }

    func testRecoveryToFullReArmsBothAlerts() {
        var policy = BatteryAlertPolicy()
        XCTAssertEqual(policy.observe(percent: 19), [.low])
        XCTAssertEqual(policy.observe(percent: 10), [.critical])
        XCTAssertEqual(policy.observe(percent: 25), [])   // low re-arms, critical already re-armed at 15
        XCTAssertEqual(policy.observe(percent: 20), [.low])
        XCTAssertEqual(policy.observe(percent: 15), [])
        XCTAssertEqual(policy.observe(percent: 10), [.critical])
    }

    func testFiredStateSurvivesRestartViaCodable() throws {
        var policy = BatteryAlertPolicy()
        XCTAssertEqual(policy.observe(percent: 19), [.low])
        let data = try JSONEncoder().encode(policy)
        let restored = try JSONDecoder().decode(BatteryAlertPolicy.self, from: data)
        XCTAssertEqual(restored, policy)
        var reloaded = restored
        XCTAssertEqual(reloaded.observe(percent: 15), [])
        XCTAssertEqual(reloaded.observe(percent: 10), [.critical])
    }

    func testResetReArmsEverything() {
        var policy = BatteryAlertPolicy()
        XCTAssertEqual(policy.observe(percent: 9), [.critical])
        policy.reset()
        XCTAssertEqual(policy.observe(percent: 20), [.low])
    }

    func testOutOfRangePercentIsClamped() {
        var policy = BatteryAlertPolicy()
        XCTAssertEqual(policy.observe(percent: -5), [.critical])
        var high = BatteryAlertPolicy()
        XCTAssertEqual(high.observe(percent: 250), [])
    }

    func testAlertContent() {
        let low = BatteryAlertKind.low.content(percent: 19)
        XCTAssertEqual(low.identifier, "k10-battery-alert")
        XCTAssertEqual(low.title, "K10 battery is low")
        XCTAssertTrue(low.body.contains("19%"))
        let critical = BatteryAlertKind.critical.content(percent: 9)
        XCTAssertEqual(critical.identifier, "k10-battery-alert")
        XCTAssertEqual(critical.title, "K10 battery is critically low")
        XCTAssertTrue(critical.body.contains("9%"))
    }
}
