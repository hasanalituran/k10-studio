import XCTest
@testable import K10BatteryCore

final class LastSeenTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testLastSeenTracksAttachDetachReadAndActivity() {
        var machine = RefreshStateMachine(now: t0)
        XCTAssertNil(machine.lastSeenAt)

        let attached = t0.addingTimeInterval(10)
        _ = machine.deviceAttached(at: attached)
        XCTAssertEqual(machine.lastSeenAt, attached)

        let read = attached.addingTimeInterval(1)
        _ = machine.liveReadSucceeded(80, at: read)
        XCTAssertEqual(machine.lastSeenAt, read)
        XCTAssertEqual(machine.updatedAt, read)

        let detached = attached.addingTimeInterval(3600)
        _ = machine.deviceDetached(at: detached)
        XCTAssertEqual(machine.lastSeenAt, detached)
        XCTAssertEqual(machine.updatedAt, read)

        let snapshot = machine.snapshot(now: detached.addingTimeInterval(900), permissionGranted: true)
        XCTAssertEqual(snapshot.lastSeenAt, detached)
        XCTAssertFalse(snapshot.connected)

        let activity = detached.addingTimeInterval(1000)
        machine.noteActivity(at: activity)
        XCTAssertEqual(machine.lastSeenAt, activity)
    }

    func testSeedLastSeenKeepsPersistedConnectionTime() {
        var machine = RefreshStateMachine(now: t0)
        let persisted = t0.addingTimeInterval(-900)
        machine.seedLastSeen(at: persisted)
        XCTAssertEqual(machine.lastSeenAt, persisted)
        let snapshot = machine.snapshot(now: t0, permissionGranted: true)
        XCTAssertEqual(snapshot.lastSeenAt, persisted)

        // Seeding again never moves an already-known seen time.
        machine.seedLastSeen(at: t0)
        XCTAssertEqual(machine.lastSeenAt, persisted)
    }

    func testDetachTimeWinsOverOlderBatteryRead() {
        var machine = RefreshStateMachine(now: t0)
        _ = machine.deviceAttached(at: t0)
        _ = machine.liveReadSucceeded(90, at: t0.addingTimeInterval(1))
        let detach = t0.addingTimeInterval(10_800)
        _ = machine.deviceDetached(at: detach)
        let snapshot = machine.snapshot(now: detach.addingTimeInterval(900), permissionGranted: true)
        XCTAssertEqual(snapshot.updatedAt, t0.addingTimeInterval(1))
        XCTAssertEqual(snapshot.lastSeenAt, detach)
        XCTAssertEqual(
            BatteryPresentation.menu(snapshot, now: detach.addingTimeInterval(900)).detailLine,
            "Last seen: 90%, 15 min ago"
        )
    }
}
