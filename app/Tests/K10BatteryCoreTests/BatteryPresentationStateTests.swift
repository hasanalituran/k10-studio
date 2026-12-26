import XCTest
@testable import K10BatteryCore

/// Exhaustive presentation coverage: every named UI state plus every combination of the
/// snapshot flags. This is the source of truth for `docs/states.md`.
final class BatteryPresentationStateTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func snap(
        permission: Bool = true,
        connected: Bool = true,
        percent: Int? = nil,
        age: TimeInterval? = nil,
        verified: Bool = false,
        refreshing: Bool = false,
        failure: Bool = false,
        lastSeenAge: TimeInterval? = nil,
        cableMode: Bool = false,
        liveStatus: LiveRefreshStatus = .unknown
    ) -> BatterySnapshot {
        BatterySnapshot(
            permissionGranted: permission,
            connected: connected,
            percent: percent,
            updatedAt: age.map { now.addingTimeInterval(-$0) },
            verified: verified,
            isRefreshing: refreshing,
            failure: failure,
            lastSeenAt: lastSeenAge.map { now.addingTimeInterval(-$0) },
            liveRefreshStatus: liveStatus,
            isUSBCableMode: cableMode
        )
    }

    private func expect(
        _ snapshot: BatterySnapshot,
        title: String,
        icon: String,
        low: Bool,
        dimmed: Bool,
        status: String,
        detail: String?,
        note: String?,
        caveat: String? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let p = BatteryPresentation.menu(snapshot, now: now)
        XCTAssertEqual(p.title, title, "title", file: file, line: line)
        XCTAssertEqual(p.iconName, icon, "icon", file: file, line: line)
        XCTAssertEqual(p.isLow, low, "isLow", file: file, line: line)
        XCTAssertEqual(p.isDimmed, dimmed, "isDimmed", file: file, line: line)
        XCTAssertEqual(p.statusLine, status, "statusLine", file: file, line: line)
        XCTAssertEqual(p.detailLine, detail, "detailLine", file: file, line: line)
        XCTAssertEqual(p.note, note, "note", file: file, line: line)
        XCTAssertEqual(p.caveat, caveat, "caveat", file: file, line: line)
    }

    func testNamedStatePermissionMissing() {
        expect(
            snap(permission: false, connected: false),
            title: "—", icon: "battery.0", low: false, dimmed: true,
            status: "Input Monitoring needed", detail: nil, note: nil
        )
    }

    func testNamedStateDisconnectedNeverSeen() {
        expect(
            snap(connected: false),
            title: "—", icon: "battery.0", low: false, dimmed: true,
            status: "Keychron K10 — not connected", detail: nil, note: nil
        )
    }

    func testNamedStateDisconnectedLastKnown() {
        expect(
            snap(connected: false, percent: 42, age: 10_800, verified: false),
            title: "42%", icon: "battery.50", low: false, dimmed: true,
            status: "Keychron K10 — not connected",
            detail: "Last seen: 42%, 3 hr ago", note: nil
        )
    }

    func testNamedStatePendingReconnectIsSilent() {
        let pending = snap(connected: false, percent: 42, age: 10_800, refreshing: true)
        expect(
            pending,
            title: "42%", icon: "battery.50", low: false, dimmed: true,
            status: "Keychron K10 — not connected",
            detail: "Last seen: 42%, 3 hr ago", note: nil
        )
    }

    func testNamedStateConnectedReadingOnAttach() {
        expect(
            snap(percent: nil, verified: false, refreshing: true),
            title: "—", icon: "battery.0", low: false, dimmed: true,
            status: "Keychron K10 — refreshing…", detail: nil, note: nil
        )
    }

    func testNamedStateConnectedReadingWithLastKnown() {
        expect(
            snap(percent: 42, age: 300, verified: false, refreshing: true),
            title: "42%", icon: "battery.50", low: false, dimmed: true,
            status: "Keychron K10 — refreshing…",
            detail: "Last known: 42%, 5 min ago", note: nil,
            caveat: BatteryPresentation.voltageEstimateCaveat
        )
    }

    func testNamedStateConnectedReadFailedWithoutValue() {
        expect(
            snap(percent: nil, verified: false, failure: true),
            title: "—", icon: "battery.0", low: false, dimmed: true,
            status: "Keychron K10 — couldn't refresh", detail: nil,
            note: "Press Refresh Now to retry"
        )
    }

    func testNamedStateConnectedReadFailedWithLastKnown() {
        expect(
            snap(percent: 42, age: 300, verified: false, failure: true),
            title: "42%", icon: "battery.50", low: false, dimmed: true,
            status: "Keychron K10 — couldn't refresh",
            detail: "Last known: 42%, 5 min ago", note: "Press Refresh Now to retry",
            caveat: BatteryPresentation.voltageEstimateCaveat
        )
    }

    func testNamedStateConnectedVerifiedIdle() {
        expect(
            snap(percent: 84, age: 120, verified: true),
            title: "84%", icon: "battery.75", low: false, dimmed: false,
            status: "Keychron K10 — 84%", detail: "Updated: 2 min ago", note: nil,
            caveat: BatteryPresentation.voltageEstimateCaveat
        )
    }

    func testNamedStateConnectedVerifiedLowBattery() {
        expect(
            snap(percent: 10, age: 5, verified: true),
            title: "10%", icon: "battery.0", low: true, dimmed: false,
            status: "Keychron K10 — 10%", detail: "Updated: just now", note: nil,
            caveat: BatteryPresentation.voltageEstimateCaveat
        )
    }

    func testNamedStateConnectedVerifiedRefreshing() {
        expect(
            snap(percent: 84, age: 120, verified: true, refreshing: true),
            title: "84%", icon: "battery.75", low: false, dimmed: false,
            status: "Keychron K10 — 84%", detail: "Updated: 2 min ago",
            note: nil, caveat: BatteryPresentation.voltageEstimateCaveat
        )
    }

    func testNamedStateConnectedVerifiedRefreshFailed() {
        expect(
            snap(percent: 84, age: 120, verified: true, failure: true),
            title: "84%", icon: "battery.75", low: false, dimmed: false,
            status: "Keychron K10 — 84%", detail: "Updated: 2 min ago",
            note: "Couldn't refresh — try Refresh Now",
            caveat: BatteryPresentation.voltageEstimateCaveat
        )
    }

    func testNamedStateRefreshingShowsNoFailureNote() {
        expect(
            snap(percent: 84, age: 120, verified: true, refreshing: true, failure: true),
            title: "84%", icon: "battery.75", low: false, dimmed: false,
            status: "Keychron K10 — 84%", detail: "Updated: 2 min ago",
            note: nil, caveat: BatteryPresentation.voltageEstimateCaveat
        )
    }

    func testIconThresholds() {
        let cases: [(Int?, String)] = [
            (nil, "battery.0"), (0, "battery.0"), (12, "battery.0"), (13, "battery.25"),
            (37, "battery.25"), (38, "battery.50"), (62, "battery.50"), (63, "battery.75"),
            (87, "battery.75"), (88, "battery.100"), (100, "battery.100"),
        ]
        for (percent, expected) in cases {
            XCTAssertEqual(BatteryPresentation.iconName(for: percent), expected, "icon for \(String(describing: percent))")
        }
    }

    func testRelativeTimeBoundaries() {
        let cases: [(TimeInterval, String)] = [
            (-5, "just now"), (0, "just now"), (9, "just now"), (10, "10 sec ago"),
            (59, "59 sec ago"), (60, "1 min ago"), (119, "1 min ago"), (120, "2 min ago"),
            (3599, "59 min ago"), (3600, "1 hr ago"), (86_399, "23 hr ago"),
            (86_400, "1 d ago"), (172_800, "2 d ago"),
        ]
        for (age, expected) in cases {
            XCTAssertEqual(
                BatteryPresentation.relativeTime(from: now.addingTimeInterval(-age), to: now),
                expected,
                "relative time for age \(age)"
            )
        }
    }

    func testExhaustiveSnapshotCombinationsRespectInvariants() {
        let percents: [Int?] = [nil, 0, 10, 20, 21, 50, 75, 100]
        let ages: [TimeInterval?] = [nil, 120]
        let icons: Set<String> = ["battery.0", "battery.25", "battery.50", "battery.75", "battery.100"]
        var checked = 0

        for permission in [true, false] {
            for connected in [true, false] {
                for verified in [true, false] {
                    for refreshing in [true, false] {
                        for failure in [true, false] {
                            for percent in percents {
                                for age in ages {
                                    let s = snap(
                                        permission: permission, connected: connected, percent: percent,
                                        age: age, verified: verified, refreshing: refreshing, failure: failure
                                    )
                                    let p = BatteryPresentation.menu(s, now: now)
                                    checked += 1

                                    XCTAssertFalse(p.title.isEmpty)
                                    XCTAssertFalse(p.statusLine.isEmpty)
                                    XCTAssertTrue(icons.contains(p.iconName), "unexpected icon \(p.iconName)")
                                    XCTAssertFalse(p.title.contains("%%"))

                                    if !permission {
                                        XCTAssertEqual(p.title, "—")
                                        XCTAssertEqual(p.statusLine, "Input Monitoring needed")
                                        XCTAssertTrue(p.isDimmed)
                                        XCTAssertFalse(p.isLow)
                                        XCTAssertNil(p.detailLine)
                                        XCTAssertNil(p.note)
                                        continue
                                    }
                                    if !connected {
                                        XCTAssertEqual(p.statusLine, "Keychron K10 — not connected")
                                        XCTAssertTrue(p.isDimmed)
                                        XCTAssertFalse(p.isLow)
                                        XCTAssertNil(p.note)
                                        continue
                                    }
                                    if verified, let percent, let age {
                                        XCTAssertEqual(p.title, "\(percent)%")
                                        XCTAssertEqual(p.isLow, percent <= 20)
                                        XCTAssertFalse(p.isDimmed)
                                        XCTAssertEqual(p.statusLine, "Keychron K10 — \(percent)%")
                                        XCTAssertEqual(p.detailLine, "Updated: \(BatteryPresentation.relativeTime(from: now.addingTimeInterval(-age), to: now))")
                                        XCTAssertEqual(p.caveat, BatteryPresentation.voltageEstimateCaveat)
                                        if refreshing {
                                            XCTAssertNil(p.note)
                                        } else if failure {
                                            XCTAssertEqual(p.note, "Couldn't refresh — try Refresh Now")
                                        } else {
                                            XCTAssertNil(p.note)
                                        }
                                    } else {
                                        XCTAssertTrue(p.isDimmed)
                                        XCTAssertFalse(p.isLow)
                                        XCTAssertEqual(p.caveat, percent == nil ? nil : BatteryPresentation.voltageEstimateCaveat)
                                        if refreshing {
                                            XCTAssertNil(p.note)
                                            XCTAssertEqual(p.statusLine, "Keychron K10 — refreshing…")
                                        } else if failure {
                                            XCTAssertEqual(p.note, "Press Refresh Now to retry")
                                            XCTAssertEqual(p.statusLine, "Keychron K10 — couldn't refresh")
                                        } else {
                                            XCTAssertEqual(p.statusLine, "Keychron K10 — reading battery…")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        XCTAssertEqual(checked, 2 * 2 * 2 * 2 * 2 * percents.count * ages.count)
    }
}
