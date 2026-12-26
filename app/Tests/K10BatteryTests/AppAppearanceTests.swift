import XCTest
import AppKit
import SwiftUI
import K10BatteryCore
@testable import K10Battery

final class AppAppearanceTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        suiteName = "K10BatteryTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testDefaultIsDark() {
        XCTAssertEqual(AppAppearance.load(from: defaults), .dark)
        XCTAssertEqual(AppAppearance.allCases.map(\.title), ["System", "Light", "Dark"])
    }

    func testRoundTripEachCase() {
        for value in AppAppearance.allCases {
            value.save(to: defaults)
            XCTAssertEqual(AppAppearance.load(from: defaults), value)
        }
    }

    func testUnknownValueFallsBackToDark() {
        defaults.set("sepia", forKey: AppConfig.DefaultsKey.appearance)
        XCTAssertEqual(AppAppearance.load(from: defaults), .dark)
    }

    func testSystemClearsAppearanceAndOthersResolve() {
        XCTAssertNil(AppAppearance.system.nsAppearance)
        XCTAssertEqual(AppAppearance.dark.nsAppearance?.name, .darkAqua)
        XCTAssertEqual(AppAppearance.light.nsAppearance?.name, .aqua)
    }

    private func resolved(_ color: Color, appearance: NSAppearance.Name) -> [CGFloat] {
        var result: [CGFloat] = []
        NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
            let ns = NSColor(color).usingColorSpace(.sRGB) ?? .black
            result = [ns.redComponent, ns.greenComponent, ns.blueComponent, ns.alphaComponent]
        }
        return result
    }

    func testThemeTokensResolveDifferentlyForLightAndDark() {
        let lightBg = resolved(StudioTheme.windowBackground, appearance: .aqua)
        let darkBg = resolved(StudioTheme.windowBackground, appearance: .darkAqua)
        XCTAssertGreaterThan(lightBg[0], 0.9)
        XCTAssertLessThan(darkBg[0], 0.1)

        let lightText = resolved(StudioTheme.text, appearance: .aqua)
        let darkText = resolved(StudioTheme.text, appearance: .darkAqua)
        XCTAssertLessThan(lightText[0], 0.2)
        XCTAssertGreaterThan(darkText[0], 0.9)

        let lightStroke = resolved(StudioTheme.stroke, appearance: .aqua)
        let darkStroke = resolved(StudioTheme.stroke, appearance: .darkAqua)
        XCTAssertGreaterThan(darkStroke[0], lightStroke[0], "dark veil is white, light veil is black")
    }

    func testSettingsStoreSyncsAppearance() {
        let store = SettingsStore(
            notificationsEnabled: true,
            disconnectNotificationsEnabled: false,
            menuBarDisplayMode: .iconAndPercent,
            autoSleep: AutoSleepViewState(
                setting: .twentyMinutes,
                isBusy: false,
                canChange: true,
                pendingVerification: false
            ),
            appearance: .dark
        )
        XCTAssertEqual(store.appearance, .dark)
        var received: AppAppearance?
        store.onAppearanceChange = { received = $0 }
        store.appearance = .light
        store.onAppearanceChange?(store.appearance)
        XCTAssertEqual(received, .light)
        store.sync(
            notificationsEnabled: true,
            disconnectNotificationsEnabled: false,
            menuBarDisplayMode: .iconAndPercent,
            autoSleep: store.autoSleep,
            appearance: .system
        )
        XCTAssertEqual(store.appearance, .system)
    }
}
