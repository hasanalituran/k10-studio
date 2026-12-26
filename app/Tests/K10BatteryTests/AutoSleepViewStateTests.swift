import XCTest
@testable import K10Battery

final class AutoSleepViewStateTests: XCTestCase {
    func testUnknownDoesNotPresentCachedSettingAsCurrent() {
        let state = AutoSleepViewState(
            setting: .twentyMinutes,
            readStatus: .unknown
        )
        XCTAssertEqual(state.statusSymbol, "questionmark.circle")
        XCTAssertEqual(state.statusLine, "Auto-sleep: not checked yet")
        XCTAssertFalse(state.isKeepAwake)
    }

    func testVerifiedUsesCachedSetting() {
        let minutes = AutoSleepViewState(
            setting: .twentyMinutes,
            readStatus: .verified
        )
        XCTAssertEqual(minutes.statusSymbol, "moon.zzz")
        XCTAssertEqual(minutes.statusLine, "Auto-sleep: on — after 20 min")
        XCTAssertFalse(minutes.isKeepAwake)

        let keepAwake = AutoSleepViewState(
            setting: .never,
            readStatus: .verified
        )
        XCTAssertEqual(keepAwake.statusSymbol, "moon.zzz.fill")
        XCTAssertEqual(keepAwake.statusLine, "Keep Awake on — battery drains faster")
        XCTAssertTrue(keepAwake.isKeepAwake)
    }

    func testCableModeIsUnavailableAndNotKeepAwake() {
        let state = AutoSleepViewState(
            setting: .never,
            readStatus: .cableMode
        )
        XCTAssertEqual(state.statusSymbol, "cable.connector")
        XCTAssertEqual(state.statusLine, "Auto-sleep unavailable in USB cable mode")
        XCTAssertFalse(state.isKeepAwake)
    }

    func testUnsupportedFirmwareIsVisibleAndNotCachedSetting() {
        let state = AutoSleepViewState(
            setting: .never,
            readStatus: .unsupported("Firmware mismatch")
        )
        XCTAssertEqual(state.statusSymbol, "exclamationmark.triangle")
        XCTAssertEqual(state.statusLine, "Auto-sleep unsupported on this keyboard firmware")
        XCTAssertFalse(state.isKeepAwake)
    }

    func testFailedReadIsVisibleAndNotCachedSetting() {
        let state = AutoSleepViewState(
            setting: .twentyMinutes,
            readStatus: .failed("Read failed")
        )
        XCTAssertEqual(state.statusSymbol, "exclamationmark.circle")
        XCTAssertEqual(state.statusLine, "Couldn't read auto-sleep — reopen Settings to retry")
        XCTAssertFalse(state.isKeepAwake)
    }

    func testAutoSleepFailureClassification() {
        let unsupportedCases: [KeepAwakeController.Failure] = [
            .guardRejected(.versionMismatch),
            .versionQueryFailed,
            .unsupportedDevice,
        ]
        for failure in unsupportedCases {
            let status = AppDelegate.autoSleepFailureStatus(failure)
            guard case .unsupported(let reason) = status else {
                return XCTFail("expected unsupported for \(failure), got \(status)")
            }
            XCTAssertEqual(reason, failure.message)
        }
        let failedCases: [KeepAwakeController.Failure] = [
            .deviceUnavailable,
            .ambiguousDevice,
            .readFailed,
            .busy,
        ]
        for failure in failedCases {
            let status = AppDelegate.autoSleepFailureStatus(failure)
            guard case .failed(let reason) = status else {
                return XCTFail("expected failed for \(failure), got \(status)")
            }
            XCTAssertEqual(reason, failure.message)
        }
    }
}
