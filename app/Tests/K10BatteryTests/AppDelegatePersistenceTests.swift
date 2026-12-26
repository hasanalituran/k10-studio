import XCTest
import K10BatteryCore
@testable import K10Battery

final class AppDelegatePersistenceTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        suiteName = "K10BatteryTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testLoadDecodesSmallBlob() throws {
        let history = BatteryHistory(samples: [
            BatteryHistorySample(date: Date(timeIntervalSinceReferenceDate: 0), percent: 50),
        ])
        defaults.set(try JSONEncoder().encode(history), forKey: "history")
        XCTAssertEqual(AppDelegate.load(BatteryHistory.self, key: "history", defaults: defaults), history)
    }

    func testLoadRejectsOversizedBlob() {
        defaults.set(Data(count: AppConfig.maxStoredJSONBytes + 1), forKey: "history")
        XCTAssertNil(AppDelegate.load(BatteryHistory.self, key: "history", defaults: defaults))
    }

    func testLoadRejectsCorruptBlob() {
        defaults.set(Data("not json".utf8), forKey: "history")
        XCTAssertNil(AppDelegate.load(BatteryHistory.self, key: "history", defaults: defaults))
    }

    func testSeedStateRestoresLastKnownAndLastSeen() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let updated = now.addingTimeInterval(-10_800)
        let lastSeen = now.addingTimeInterval(-900)
        defaults.set(72, forKey: AppConfig.DefaultsKey.lastPercent)
        defaults.set(updated, forKey: AppConfig.DefaultsKey.lastUpdated)
        defaults.set(lastSeen, forKey: AppConfig.DefaultsKey.lastSeen)

        var state = RefreshStateMachine(now: now)
        AppDelegate.seedState(&state, from: defaults)
        let snapshot = state.snapshot(now: now, permissionGranted: true)
        XCTAssertEqual(snapshot.percent, 72)
        XCTAssertEqual(snapshot.updatedAt, updated)
        XCTAssertEqual(snapshot.lastSeenAt, lastSeen)
        XCTAssertEqual(
            BatteryPresentation.menu(snapshot, now: now).detailLine,
            "Last seen: 72%, 15 min ago"
        )
    }

    func testSeedStateMigratesLegacyLastUpdatedToLastSeen() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let updated = now.addingTimeInterval(-10_800)
        defaults.set(64, forKey: AppConfig.DefaultsKey.lastPercent)
        defaults.set(updated, forKey: AppConfig.DefaultsKey.lastUpdated)

        var state = RefreshStateMachine(now: now)
        AppDelegate.seedState(&state, from: defaults)
        XCTAssertEqual(state.lastSeenAt, updated)
        XCTAssertEqual(state.updatedAt, updated)
    }

    func testSeedStatePrefersNewerLastUpdatedWhenDowngradedThenUpgraded() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let olderSeen = now.addingTimeInterval(-10_800)
        let newerRead = now.addingTimeInterval(-600)
        defaults.set(55, forKey: AppConfig.DefaultsKey.lastPercent)
        defaults.set(newerRead, forKey: AppConfig.DefaultsKey.lastUpdated)
        defaults.set(olderSeen, forKey: AppConfig.DefaultsKey.lastSeen)

        var state = RefreshStateMachine(now: now)
        AppDelegate.seedState(&state, from: defaults)
        XCTAssertEqual(state.lastSeenAt, newerRead)
    }

    func testPersistLastKnownWritesPairedPercentUpdatedAtAndLastSeen() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var state = RefreshStateMachine(now: t0)
        _ = state.deviceAttached(at: t0)
        let readAt = t0.addingTimeInterval(2)
        _ = state.liveReadSucceeded(83, at: readAt)
        AppDelegate.persistLastKnown(from: state, to: defaults)
        XCTAssertEqual(defaults.integer(forKey: AppConfig.DefaultsKey.lastPercent), 83)
        XCTAssertEqual(defaults.object(forKey: AppConfig.DefaultsKey.lastUpdated) as? Date, readAt)
        XCTAssertEqual(defaults.object(forKey: AppConfig.DefaultsKey.lastSeen) as? Date, readAt)

        let detachAt = t0.addingTimeInterval(900)
        _ = state.deviceDetached(at: detachAt)
        AppDelegate.persistLastKnown(from: state, to: defaults)
        XCTAssertEqual(defaults.integer(forKey: AppConfig.DefaultsKey.lastPercent), 83)
        XCTAssertEqual(defaults.object(forKey: AppConfig.DefaultsKey.lastUpdated) as? Date, readAt)
        XCTAssertEqual(defaults.object(forKey: AppConfig.DefaultsKey.lastSeen) as? Date, detachAt)
    }

    func testActivityPersistThrottleLimitsWritesAndResets() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var throttle = ActivityPersistThrottle(interval: 30)
        XCTAssertTrue(throttle.shouldPersist(at: t0))
        XCTAssertFalse(throttle.shouldPersist(at: t0.addingTimeInterval(10)))
        XCTAssertFalse(throttle.shouldPersist(at: t0.addingTimeInterval(29)))
        XCTAssertTrue(throttle.shouldPersist(at: t0.addingTimeInterval(30)))
        throttle.reset()
        XCTAssertTrue(throttle.shouldPersist(at: t0.addingTimeInterval(31)))
    }

    func testSeedStateIgnoresMissingOrCorruptValues() {
        defaults.set("not a date", forKey: AppConfig.DefaultsKey.lastUpdated)
        defaults.set("not a date", forKey: AppConfig.DefaultsKey.lastSeen)

        var state = RefreshStateMachine(now: Date())
        AppDelegate.seedState(&state, from: defaults)
        let snapshot = state.snapshot(now: Date(), permissionGranted: true)
        XCTAssertNil(snapshot.percent)
        XCTAssertNil(snapshot.updatedAt)
        XCTAssertNil(snapshot.lastSeenAt)
    }
}
