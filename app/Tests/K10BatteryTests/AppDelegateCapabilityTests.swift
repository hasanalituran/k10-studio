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

    func testDisplaySnapshotAppliesCableModeOnlyWhenDisconnected() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let disconnected = BatterySnapshot(
            permissionGranted: true,
            connected: false,
            percent: 42,
            updatedAt: now,
            verified: false
        )
        let cable = AppDelegate.displaySnapshot(disconnected, usbCablePresent: true, isAsleep: true)
        XCTAssertTrue(cable.isUSBCableMode)
        XCTAssertTrue(cable.isAsleep)

        let connected = BatterySnapshot(permissionGranted: true, connected: true, percent: 84, updatedAt: now, verified: true)
        XCTAssertFalse(AppDelegate.displaySnapshot(connected, usbCablePresent: true, isAsleep: false).isUSBCableMode)
        XCTAssertFalse(AppDelegate.displaySnapshot(disconnected, usbCablePresent: false, isAsleep: false).isUSBCableMode)
    }

    func testEffectiveAutoSleepStateRequiresVerifiedAndCableIsLive() {
        let cable = AppDelegate.effectiveAutoSleepState(
            usbCablePresent: true,
            connected: false,
            readStatus: .verified,
            cachedSetting: .twentyMinutes,
            isBusy: false,
            isRefreshing: false,
            queryInFlight: false,
            pendingVerification: false
        )
        XCTAssertEqual(cable.readStatus, .cableMode)
        XCTAssertNil(cable.setting)
        XCTAssertFalse(cable.canChange)
        XCTAssertFalse(cable.isKeepAwake)

        let unplugged = AppDelegate.effectiveAutoSleepState(
            usbCablePresent: false,
            connected: false,
            readStatus: .unknown,
            cachedSetting: .twentyMinutes,
            isBusy: false,
            isRefreshing: false,
            queryInFlight: false,
            pendingVerification: false
        )
        XCTAssertEqual(unplugged.readStatus, .unknown)
        XCTAssertNil(unplugged.setting)
        XCTAssertFalse(unplugged.canChange)

        let verified = AppDelegate.effectiveAutoSleepState(
            usbCablePresent: false,
            connected: true,
            readStatus: .verified,
            cachedSetting: .twentyMinutes,
            isBusy: false,
            isRefreshing: false,
            queryInFlight: false,
            pendingVerification: false
        )
        XCTAssertEqual(verified.readStatus, .verified)
        XCTAssertEqual(verified.setting, .twentyMinutes)
        XCTAssertTrue(verified.canChange)

        let unverifiedStatuses: [AutoSleepReadStatus] = [
            .unknown, .unsupported("Firmware mismatch"), .failed("Read failed"), .cableMode,
        ]
        for status in unverifiedStatuses {
            let state = AppDelegate.effectiveAutoSleepState(
                usbCablePresent: false,
                connected: true,
                readStatus: status,
                cachedSetting: .never,
                isBusy: false,
                isRefreshing: false,
                queryInFlight: false,
                pendingVerification: false
            )
            XCTAssertNil(state.setting, "\(status)")
            XCTAssertFalse(state.canChange, "\(status)")
            XCTAssertFalse(state.isKeepAwake, "\(status)")
            XCTAssertEqual(state.readStatus, status == .cableMode ? .unknown : status, "\(status)")
        }

        let busy = AppDelegate.effectiveAutoSleepState(
            usbCablePresent: false,
            connected: true,
            readStatus: .verified,
            cachedSetting: .twentyMinutes,
            isBusy: true,
            isRefreshing: false,
            queryInFlight: false,
            pendingVerification: false
        )
        XCTAssertFalse(busy.canChange)
    }
}
