import XCTest
import AppKit
import K10BatteryCore
@testable import K10Battery

final class StatusMenuControllerTests: XCTestCase {
    private func context(
        percent: Int,
        now: Date,
        permissionGranted: Bool = true
    ) -> StatusMenuController.MenuContext {
        let snapshot = BatterySnapshot(
            permissionGranted: permissionGranted,
            connected: true,
            percent: percent,
            updatedAt: now,
            verified: true
        )
        return StatusMenuController.MenuContext(
            presentation: BatteryPresentation.menu(snapshot, now: now),
            canRefresh: true,
            permissionGranted: permissionGranted,
            loginEnabled: false,
            displayMode: .iconAndPercent,
            autoSleep: AutoSleepViewState(
                setting: .tenMinutes,
                canChange: true,
                readStatus: .verified
            ),
            history: HistoryViewState(),
            tooltip: "Keychron K10 — \(percent)%"
        )
    }

    func testOpenMenuRebuildsWhenContextUpdates() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let controller = StatusMenuController(
            onRefresh: {}, onToggleLogin: {}, onOpenInputMonitoring: {},
            onResetInputMonitoring: {}, onMenuWillOpen: {}, onOpenLightingStudio: {},
            onOpenSettings: {}, onQuit: {}
        )
        let mirror = Mirror(reflecting: controller)
        let item = try XCTUnwrap(mirror.children.first { $0.label == "item" }?.value as? NSStatusItem)
        let menu = try XCTUnwrap(item.menu)

        controller.update(context(percent: 84, now: now))
        XCTAssertTrue(menu.items.isEmpty, "closed menu is not rebuilt on update")

        controller.menuWillOpen(menu)
        XCTAssertEqual(menu.items.first?.title, "Keychron K10 — 84%")

        controller.update(context(percent: 75, now: now))
        XCTAssertEqual(menu.items.first?.title, "Keychron K10 — 75%")

        controller.menuDidClose(menu)
        controller.update(context(percent: 60, now: now))
        XCTAssertEqual(menu.items.first?.title, "Keychron K10 — 75%")

        controller.menuWillOpen(menu)
        XCTAssertEqual(menu.items.first?.title, "Keychron K10 — 60%")
    }

    func testMissingPermissionShowsGrantAndResetActions() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var resetInvoked = false
        let controller = StatusMenuController(
            onRefresh: {}, onToggleLogin: {}, onOpenInputMonitoring: {},
            onResetInputMonitoring: { resetInvoked = true }, onMenuWillOpen: {},
            onOpenLightingStudio: {}, onOpenSettings: {}, onQuit: {}
        )
        let mirror = Mirror(reflecting: controller)
        let item = try XCTUnwrap(mirror.children.first { $0.label == "item" }?.value as? NSStatusItem)
        let menu = try XCTUnwrap(item.menu)

        controller.update(context(percent: 42, now: now, permissionGranted: false))
        controller.menuWillOpen(menu)

        let titles = menu.items.map(\.title)
        XCTAssertTrue(titles.contains("Grant Input Monitoring…"))
        XCTAssertTrue(titles.contains("Reset Input Monitoring Permission…"))

        let resetIndex = try XCTUnwrap(menu.items.firstIndex { $0.title == "Reset Input Monitoring Permission…" })
        let resetItem = menu.items[resetIndex]
        _ = resetItem.target?.perform(resetItem.action, with: resetItem)
        XCTAssertTrue(resetInvoked)
    }
}
