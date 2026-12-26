import XCTest
@testable import K10Battery

final class BatteryNotifierTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testDisconnectBodyIncludesPercentAndLastSeen() {
        let body = BatteryNotifier.disconnectBody(
            lastPercent: 80,
            lastSeenAt: now.addingTimeInterval(-900),
            now: now
        )
        XCTAssertEqual(body, "Last seen at 80%, 15 min ago.")
    }

    func testDisconnectBodyShowsTimeWithoutPercent() {
        let body = BatteryNotifier.disconnectBody(
            lastPercent: nil,
            lastSeenAt: now.addingTimeInterval(-120),
            now: now
        )
        XCTAssertEqual(body, "Last seen 2 min ago.")
    }

    func testDisconnectBodyWithoutLastSeenFallsBack() {
        XCTAssertEqual(
            BatteryNotifier.disconnectBody(lastPercent: nil, lastSeenAt: nil, now: now),
            "The keyboard is no longer connected."
        )
    }
}
