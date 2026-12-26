import XCTest
import K10BatteryCore
@testable import K10Battery

final class AppDelegateCapabilityTests: XCTestCase {
    func testLiveFailureClassificationDistinguishesUnsupportedAndTemporary() {
        let cases: [(BatteryLiveReader.Failure, LiveReadFailureKind)] = [
            (.guardRejected(.versionMismatch), .unsupported),
            (.versionQueryFailed, .unsupported),
            (.unsupportedDevice, .unsupported),
            (.ambiguousDevice, .unsupported),
            (.deviceUnavailable, .temporary),
            (.readFailed, .temporary),
            (.busy, .temporary),
        ]
        for (failure, expectedKind) in cases {
            let (kind, reason) = AppDelegate.liveFailureClassification(failure)
            XCTAssertEqual(kind, expectedKind, "\(failure)")
            XCTAssertEqual(reason, failure.message, "\(failure)")
        }
    }

    func testHistoryViewStateUsesPostDiscontinuitySamplesForDrain() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var history = BatteryHistory()
        history.record(percent: 70, at: t0)
        history.record(percent: 100, at: t0.addingTimeInterval(60))
        history.record(percent: 69, at: t0.addingTimeInterval(4000))
        history.record(percent: 65, at: t0.addingTimeInterval(8000))
        let now = t0.addingTimeInterval(8000)

        let state = AppDelegate.makeHistoryViewState(history: history, now: now)
        XCTAssertEqual(state.sampleCount, 3)
        XCTAssertEqual(state.points.count, 3)
        XCTAssertNotNil(state.summary)
        XCTAssertTrue(state.summary?.contains("%/h") == true)
    }
}
