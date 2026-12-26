import XCTest
@testable import K10BatteryCore

final class BatteryPresentationTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func snapshot(
        permissionGranted: Bool = true,
        connected: Bool = true,
        percent: Int? = nil,
        updatedAt: Date? = nil,
        verified: Bool = true,
        isRefreshing: Bool = false,
        failure: Bool = false,
        lastSeenAt: Date? = nil,
        liveRefreshStatus: LiveRefreshStatus = .unknown,
        lastReadWasLive: Bool? = nil,
        isUSBCableMode: Bool = false
    ) -> BatterySnapshot {
        BatterySnapshot(
            permissionGranted: permissionGranted,
            connected: connected,
            percent: percent,
            updatedAt: updatedAt,
            verified: verified,
            isRefreshing: isRefreshing,
            failure: failure,
            lastSeenAt: lastSeenAt,
            liveRefreshStatus: liveRefreshStatus,
            lastReadWasLive: lastReadWasLive,
            isUSBCableMode: isUSBCableMode
        )
    }

    func testRelativeTime() {
        XCTAssertEqual(BatteryPresentation.relativeTime(from: now.addingTimeInterval(-5), to: now), "just now")
        XCTAssertEqual(BatteryPresentation.relativeTime(from: now.addingTimeInterval(-30), to: now), "30 sec ago")
        XCTAssertEqual(BatteryPresentation.relativeTime(from: now.addingTimeInterval(-120), to: now), "2 min ago")
        XCTAssertEqual(BatteryPresentation.relativeTime(from: now.addingTimeInterval(-7200), to: now), "2 hr ago")
        XCTAssertEqual(BatteryPresentation.relativeTime(from: now.addingTimeInterval(-172800), to: now), "2 d ago")
    }

    func testIconName() {
        XCTAssertEqual(BatteryPresentation.iconName(for: nil), "battery.0")
        XCTAssertEqual(BatteryPresentation.iconName(for: 10), "battery.0")
        XCTAssertEqual(BatteryPresentation.iconName(for: 20), "battery.25")
        XCTAssertEqual(BatteryPresentation.iconName(for: 50), "battery.50")
        XCTAssertEqual(BatteryPresentation.iconName(for: 75), "battery.75")
        XCTAssertEqual(BatteryPresentation.iconName(for: 100), "battery.100")
    }

    func testPermissionDenied() {
        let p = BatteryPresentation.menu(
            snapshot(permissionGranted: false, connected: true, percent: 80, updatedAt: now, verified: true),
            now: now
        )
        XCTAssertEqual(p.title, "—")
        XCTAssertEqual(p.iconName, "battery.0")
        XCTAssertFalse(p.isLow)
        XCTAssertTrue(p.isDimmed)
        XCTAssertEqual(p.statusLine, "Input Monitoring needed")
        XCTAssertNil(p.detailLine)
        XCTAssertNil(p.note)
    }

    func testVerifiedConnectedLowBattery() {
        let p = BatteryPresentation.menu(
            snapshot(percent: 10, updatedAt: now.addingTimeInterval(-120)),
            now: now
        )
        XCTAssertEqual(p.title, "10%")
        XCTAssertEqual(p.iconName, "battery.0")
        XCTAssertTrue(p.isLow)
        XCTAssertFalse(p.isDimmed)
        XCTAssertEqual(p.statusLine, "Keychron K10 — 10%")
        XCTAssertEqual(p.detailLine, "Updated: 2 min ago")
        XCTAssertEqual(p.caveat, BatteryPresentation.voltageEstimateCaveat)
        XCTAssertNil(p.note)
    }

    func testTwentyOnePercentIsNotLow() {
        let p = BatteryPresentation.menu(snapshot(percent: 21, updatedAt: now), now: now)
        XCTAssertFalse(p.isLow)
    }

    func testRefreshingAndFailureNotes() {
        let refreshing = BatteryPresentation.menu(
            snapshot(percent: 80, updatedAt: now, isRefreshing: true),
            now: now
        )
        XCTAssertNil(refreshing.note)
        XCTAssertEqual(refreshing.title, "80%")
        XCTAssertFalse(refreshing.isDimmed)
        XCTAssertEqual(refreshing.detailLine, "Updated: just now")
        XCTAssertEqual(refreshing.caveat, BatteryPresentation.voltageEstimateCaveat)

        let failed = BatteryPresentation.menu(
            snapshot(percent: 80, updatedAt: now, failure: true),
            now: now
        )
        XCTAssertEqual(failed.note, "Couldn't refresh — try Refresh Now")
        XCTAssertEqual(failed.title, "80%")
        XCTAssertEqual(failed.detailLine, "Updated: just now")
        XCTAssertEqual(failed.caveat, BatteryPresentation.voltageEstimateCaveat)
    }

    func testConnectedUnverifiedShowsDimmedLastKnown() {
        let reading = BatteryPresentation.menu(
            snapshot(percent: 42, updatedAt: now.addingTimeInterval(-300), verified: false),
            now: now
        )
        XCTAssertEqual(reading.title, "42%")
        XCTAssertEqual(reading.iconName, "battery.50")
        XCTAssertTrue(reading.isDimmed)
        XCTAssertFalse(reading.isLow)
        XCTAssertEqual(reading.statusLine, "Keychron K10 — reading battery…")
        XCTAssertEqual(reading.detailLine, "Last known: 42%, 5 min ago")
        XCTAssertEqual(reading.caveat, BatteryPresentation.voltageEstimateCaveat)

        let refreshing = BatteryPresentation.menu(
            snapshot(percent: 42, updatedAt: now.addingTimeInterval(-300), verified: false, isRefreshing: true),
            now: now
        )
        XCTAssertEqual(refreshing.statusLine, "Keychron K10 — refreshing…")
        XCTAssertNil(refreshing.note)
    }

    func testDisconnectedIsSilentEvenWhilePendingReconnect() {
        let p = BatteryPresentation.menu(
            snapshot(connected: false, percent: 42, updatedAt: now.addingTimeInterval(-10800), verified: false, isRefreshing: true),
            now: now
        )
        XCTAssertEqual(p.title, "42%")
        XCTAssertEqual(p.iconName, "battery.50")
        XCTAssertTrue(p.isDimmed)
        XCTAssertFalse(p.isLow)
        XCTAssertEqual(p.statusLine, "Keychron K10 — not connected")
        XCTAssertEqual(p.detailLine, "Last seen: 42%, 3 hr ago")
        XCTAssertNil(p.note)
    }

    func testDisconnectedUsesLastSeenConnectionTimeWhenAvailable() {
        let p = BatteryPresentation.menu(
            snapshot(
                connected: false,
                percent: 100,
                updatedAt: now.addingTimeInterval(-10800),
                verified: false,
                lastSeenAt: now.addingTimeInterval(-900)
            ),
            now: now
        )
        XCTAssertEqual(p.statusLine, "Keychron K10 — not connected")
        XCTAssertEqual(p.detailLine, "Last seen: 100%, 15 min ago")
    }

    func testDisconnectedShowsLastSeenTimeEvenWithoutKnownPercent() {
        let p = BatteryPresentation.menu(
            snapshot(
                connected: false,
                percent: nil,
                updatedAt: nil,
                verified: false,
                lastSeenAt: now.addingTimeInterval(-900)
            ),
            now: now
        )
        XCTAssertEqual(p.title, "—")
        XCTAssertEqual(p.statusLine, "Keychron K10 — not connected")
        XCTAssertEqual(p.detailLine, "Last seen: 15 min ago")
    }

    func testDisconnectedWithoutPercentFallsBackToUpdatedAt() {
        let p = BatteryPresentation.menu(
            snapshot(
                connected: false,
                percent: nil,
                updatedAt: now.addingTimeInterval(-900),
                verified: false
            ),
            now: now
        )
        XCTAssertEqual(p.detailLine, "Last seen: 15 min ago")
    }

    func testDisconnectedWithNoLastSeenHasNoDetail() {
        let p = BatteryPresentation.menu(
            snapshot(connected: false, percent: nil, updatedAt: nil, verified: false),
            now: now
        )
        XCTAssertNil(p.detailLine)
    }

    func testVerifiedShowsFreshnessAndVoltageEstimateCaveat() {
        let p = BatteryPresentation.menu(
            snapshot(percent: 84, updatedAt: now.addingTimeInterval(-120)),
            now: now
        )
        XCTAssertEqual(p.detailLine, "Updated: 2 min ago")
        XCTAssertEqual(p.caveat, "Voltage-based estimate — reads high while charging")
        XCTAssertNil(p.note)
    }

    func testLiveCapabilityNotes() {
        let unsupported = BatteryPresentation.menu(
            snapshot(
                percent: 80,
                updatedAt: now,
                liveRefreshStatus: .unsupported("Firmware mismatch"),
                lastReadWasLive: false
            ),
            now: now
        )
        XCTAssertEqual(unsupported.note, "Fast live refresh unsupported on this firmware — Refresh Now uses fallback")
        XCTAssertEqual(unsupported.detailLine, "Updated: just now")
        XCTAssertEqual(unsupported.caveat, BatteryPresentation.voltageEstimateCaveat)

        let failed = BatteryPresentation.menu(
            snapshot(percent: 80, updatedAt: now, liveRefreshStatus: .failed("Read failed")),
            now: now
        )
        XCTAssertEqual(failed.note, "Live refresh failed — showing last reading")

        let hardFailure = BatteryPresentation.menu(
            snapshot(
                percent: 80,
                updatedAt: now,
                failure: true,
                liveRefreshStatus: .unsupported("Firmware mismatch")
            ),
            now: now
        )
        XCTAssertEqual(hardFailure.note, "Couldn't refresh — try Refresh Now")
    }

    func testUSBCableModeShowsUnavailableStateAndLastKnownOnlyAsNote() {
        let p = BatteryPresentation.menu(
            snapshot(
                connected: false,
                percent: 42,
                updatedAt: now.addingTimeInterval(-10800),
                verified: false,
                lastSeenAt: now.addingTimeInterval(-10800),
                isUSBCableMode: true
            ),
            now: now
        )
        XCTAssertEqual(p.title, "—")
        XCTAssertEqual(p.iconName, "battery.0")
        XCTAssertTrue(p.isDimmed)
        XCTAssertFalse(p.isLow)
        XCTAssertEqual(p.statusLine, "Keychron K10 — USB cable mode")
        XCTAssertEqual(p.detailLine, "Battery level unavailable over USB")
        XCTAssertEqual(p.note, "Last known: 42%, 3 hr ago")
        XCTAssertNil(p.caveat)

        let noHistory = BatteryPresentation.menu(
            snapshot(connected: false, verified: false, isUSBCableMode: true),
            now: now
        )
        XCTAssertEqual(noHistory.statusLine, "Keychron K10 — USB cable mode")
        XCTAssertEqual(noHistory.detailLine, "Battery level unavailable over USB")
        XCTAssertNil(noHistory.note)
    }

    func testUSBCableModeLastKnownUsesReadingTimeNotLastSeenTime() {
        let p = BatteryPresentation.menu(
            snapshot(
                connected: false,
                percent: 42,
                updatedAt: now.addingTimeInterval(-10800),
                verified: false,
                lastSeenAt: now.addingTimeInterval(-5),
                isUSBCableMode: true
            ),
            now: now
        )
        XCTAssertEqual(p.title, "—")
        XCTAssertEqual(p.note, "Last known: 42%, 3 hr ago")

        let noReading = BatteryPresentation.menu(
            snapshot(
                connected: false,
                percent: nil,
                updatedAt: nil,
                verified: false,
                lastSeenAt: now.addingTimeInterval(-5),
                isUSBCableMode: true
            ),
            now: now
        )
        XCTAssertNil(noReading.note)
    }

    func testNonLiveVerifiedReadShowsFallbackNote() {
        let p = BatteryPresentation.menu(
            snapshot(
                percent: 80,
                updatedAt: now,
                liveRefreshStatus: .unknown,
                lastReadWasLive: false
            ),
            now: now
        )
        XCTAssertEqual(p.note, "Showing fallback reading — live refresh unavailable")
    }
}
