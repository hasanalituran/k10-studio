import XCTest
import AppKit
import K10BatteryCore
@testable import K10Battery

final class SettingsWindowControllerTests: XCTestCase {
    private func makeStore() -> SettingsStore {
        SettingsStore(
            notificationsEnabled: true,
            disconnectNotificationsEnabled: false,
            menuBarDisplayMode: .iconAndPercent,
            autoSleep: AutoSleepViewState(
                setting: .twentyMinutes,
                isBusy: false,
                canChange: true,
                pendingVerification: false,
                readStatus: .verified
            ),
            appearance: .dark
        )
    }

    func testSettingsWindowClosesAndReopens() throws {
        let controller = SettingsWindowController(store: makeStore(), onDone: {})
        controller.present()
        let window = try XCTUnwrap(controller.window)
        XCTAssertTrue(window.isVisible)
        window.performClose(nil)
        XCTAssertFalse(window.isVisible)
        controller.present()
        XCTAssertTrue(window.isVisible)
    }
}
