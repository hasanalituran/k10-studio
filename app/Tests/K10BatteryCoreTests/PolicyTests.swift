import XCTest
@testable import K10BatteryCore

final class DisconnectNotificationPolicyTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testDisabledByDefault() {
        var policy = DisconnectNotificationPolicy()
        XCTAssertFalse(policy.enabled)
        policy.deviceAttached()
        policy.deviceDetached(at: t0)
        XCTAssertFalse(policy.tick(at: t0.addingTimeInterval(600)))
    }

    func testNotifiesOnceAfterDelay() {
        var policy = DisconnectNotificationPolicy(enabled: true, delay: 60)
        policy.deviceAttached()
        policy.deviceDetached(at: t0)
        XCTAssertFalse(policy.tick(at: t0.addingTimeInterval(59)))
        XCTAssertTrue(policy.tick(at: t0.addingTimeInterval(60)))
        XCTAssertFalse(policy.tick(at: t0.addingTimeInterval(61)))
        XCTAssertFalse(policy.tick(at: t0.addingTimeInterval(600)))
    }

    func testShortDetachLikeRefreshRebootNeverNotifies() {
        var policy = DisconnectNotificationPolicy(enabled: true, delay: 60)
        policy.deviceAttached()
        policy.deviceDetached(at: t0)
        XCTAssertFalse(policy.tick(at: t0.addingTimeInterval(5)))
        policy.deviceAttached()
        XCTAssertFalse(policy.tick(at: t0.addingTimeInterval(120)))
        // A later real disconnect notifies again.
        policy.deviceDetached(at: t0.addingTimeInterval(200))
        XCTAssertFalse(policy.tick(at: t0.addingTimeInterval(259)))
        XCTAssertTrue(policy.tick(at: t0.addingTimeInterval(260)))
    }

    func testAttachResetsNotificationForNextEpisode() {
        var policy = DisconnectNotificationPolicy(enabled: true, delay: 60)
        policy.deviceAttached()
        policy.deviceDetached(at: t0)
        XCTAssertTrue(policy.tick(at: t0.addingTimeInterval(60)))
        policy.deviceAttached()
        policy.deviceDetached(at: t0.addingTimeInterval(120))
        XCTAssertFalse(policy.tick(at: t0.addingTimeInterval(150)))
        XCTAssertTrue(policy.tick(at: t0.addingTimeInterval(180)))
    }

    func testDetachWithoutPriorAttachNeverNotifies() {
        var policy = DisconnectNotificationPolicy(enabled: true, delay: 60)
        policy.deviceDetached(at: t0)
        XCTAssertFalse(policy.tick(at: t0.addingTimeInterval(600)))
        XCTAssertFalse(policy.wasEverConnected)
    }

    func testEnablingWhileAlreadyDisconnectedUsesFreshGracePeriod() {
        var policy = DisconnectNotificationPolicy(enabled: false, delay: 60)
        policy.deviceAttached()
        policy.deviceDetached(at: t0)
        policy.setEnabled(true, at: t0.addingTimeInterval(600))
        XCTAssertFalse(policy.tick(at: t0.addingTimeInterval(600)))
        XCTAssertFalse(policy.tick(at: t0.addingTimeInterval(659)))
        XCTAssertTrue(policy.tick(at: t0.addingTimeInterval(660)))
    }

    func testDisablingSuppressesNotification() {
        var policy = DisconnectNotificationPolicy(enabled: true, delay: 60)
        policy.deviceAttached()
        policy.deviceDetached(at: t0)
        policy.setEnabled(false, at: t0.addingTimeInterval(30))
        XCTAssertFalse(policy.tick(at: t0.addingTimeInterval(120)))
        policy.setEnabled(true, at: t0.addingTimeInterval(130))
        // Re-enabling while already beyond the delay starts a fresh grace period.
        XCTAssertFalse(policy.tick(at: t0.addingTimeInterval(130)))
        XCTAssertTrue(policy.tick(at: t0.addingTimeInterval(190)))
    }
}

final class AsleepPolicyTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testDisconnectedState() {
        XCTAssertEqual(
            AsleepPolicy.state(connected: false, lastActivityAt: t0, lastAttachAt: t0, now: t0.addingTimeInterval(1000), autoSleepEnabled: true, timerMode: 0),
            .notConnected
        )
    }

    func testKeepAwakeMeansNeverAsleep() {
        XCTAssertEqual(
            AsleepPolicy.state(connected: true, lastActivityAt: t0, lastAttachAt: t0, now: t0.addingTimeInterval(10 * 3600), autoSleepEnabled: false, timerMode: 0),
            .awake
        )
    }

    func testNoReferenceIsUnknown() {
        XCTAssertEqual(
            AsleepPolicy.state(connected: true, lastActivityAt: nil, lastAttachAt: nil, now: t0, autoSleepEnabled: nil, timerMode: nil),
            .unknown
        )
    }

    func testDefaultTimeoutIsTenMinutesFromLatestReference() {
        let attach = t0
        let activity = t0.addingTimeInterval(120)
        XCTAssertEqual(
            AsleepPolicy.state(connected: true, lastActivityAt: activity, lastAttachAt: attach, now: activity.addingTimeInterval(599), autoSleepEnabled: true, timerMode: 0),
            .awake
        )
        XCTAssertEqual(
            AsleepPolicy.state(connected: true, lastActivityAt: activity, lastAttachAt: attach, now: activity.addingTimeInterval(600), autoSleepEnabled: true, timerMode: 0),
            .asleep(idle: 600)
        )
    }

    func testTimerModes() {
        XCTAssertEqual(AsleepPolicy.sleepTimeout(timerMode: 0), 600)
        XCTAssertEqual(AsleepPolicy.sleepTimeout(timerMode: 1), 1200)
        XCTAssertEqual(AsleepPolicy.sleepTimeout(timerMode: 2), 1800)
        XCTAssertEqual(AsleepPolicy.sleepTimeout(timerMode: 3), 600)
        XCTAssertEqual(AsleepPolicy.sleepTimeout(timerMode: nil), 600)
        // Unknown auto-sleep state falls back to the factory default (10 min).
        XCTAssertEqual(
            AsleepPolicy.state(connected: true, lastActivityAt: t0, lastAttachAt: t0, now: t0.addingTimeInterval(600), autoSleepEnabled: nil, timerMode: 1),
            .awake
        )
        XCTAssertEqual(
            AsleepPolicy.state(connected: true, lastActivityAt: t0, lastAttachAt: t0, now: t0.addingTimeInterval(1200), autoSleepEnabled: nil, timerMode: 1),
            .asleep(idle: 1200)
        )
    }
}

final class MenuBarDisplayModeTests: XCTestCase {
    func testDisplayModeFlags() {
        XCTAssertTrue(MenuBarDisplayMode.iconAndPercent.showsIcon)
        XCTAssertTrue(MenuBarDisplayMode.iconAndPercent.showsPercent)
        XCTAssertFalse(MenuBarDisplayMode.percentOnly.showsIcon)
        XCTAssertTrue(MenuBarDisplayMode.percentOnly.showsPercent)
        XCTAssertTrue(MenuBarDisplayMode.iconOnly.showsIcon)
        XCTAssertFalse(MenuBarDisplayMode.iconOnly.showsPercent)
        XCTAssertFalse(MenuBarDisplayMode.none.showsStatusItem)
        XCTAssertFalse(MenuBarDisplayMode.none.showsIcon)
        XCTAssertFalse(MenuBarDisplayMode.none.showsPercent)
        XCTAssertTrue(MenuBarDisplayMode.iconAndPercent.showsStatusItem)
        XCTAssertEqual(MenuBarDisplayMode.none.title, "None")
        XCTAssertEqual(Set(MenuBarDisplayMode.allCases).count, 4)
    }

    func testAsleepPresentationNote() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let snapshot = BatterySnapshot(
            permissionGranted: true,
            connected: true,
            percent: 71,
            updatedAt: now.addingTimeInterval(-60),
            verified: true,
            isAsleep: true
        )
        let p = BatteryPresentation.menu(snapshot, now: now)
        XCTAssertEqual(p.note, "Asleep — press a key to wake")
        XCTAssertEqual(p.title, "71%")
        XCTAssertFalse(p.isLow)
    }
}
