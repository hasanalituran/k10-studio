import XCTest
import K10BatteryCore
@testable import K10Battery

final class LightingStudioModelTests: XCTestCase {
    func testModelLoadsStartersWithFakes() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        XCTAssertEqual(model.library.themes.map(\.name), ["Yellow", "Warm White", "Ocean", "Sunset", "Off"])
        XCTAssertEqual(model.selectedTheme?.name, "Yellow")
        XCTAssertFalse(model.usbReady)
    }

    func testApplyDoesNothingWhenUSBNotPresent() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel(usbPresent: false)
        model.applySelected()
        XCTAssertEqual(harness.writer.applyCount, 0)
        XCTAssertFalse(model.isApplying)
        XCTAssertNil(model.lastResult)
    }

    func testApplySendsSelectedThemeAndReportsSuccess() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel(usbPresent: true)
        XCTAssertTrue(model.usbReady)
        model.applySelected()
        XCTAssertTrue(model.isApplying)
        XCTAssertEqual(harness.writer.applyCount, 1)
        XCTAssertEqual(harness.writer.lastTheme?.id, model.selectedTheme?.id)
        XCTAssertEqual(harness.writer.lastTheme?.name, "Yellow")
        harness.writer.completeLast(with: .success(()))
        XCTAssertFalse(model.isApplying)
        XCTAssertEqual(model.lastResult, .applied)
    }

    func testApplyIgnoredWhileInFlightThenWorksAgain() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel(usbPresent: true)
        model.applySelected()
        model.applySelected()
        XCTAssertEqual(harness.writer.applyCount, 1)
        XCTAssertTrue(model.isApplying)
        harness.writer.completeLast(with: .success(()))
        XCTAssertFalse(model.isApplying)
        model.applySelected()
        XCTAssertEqual(harness.writer.applyCount, 2)
        XCTAssertTrue(model.isApplying)
    }

    func testApplyFailureSurfacesMessageResetsAndAllowsRetry() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel(usbPresent: true)
        model.applySelected()
        harness.writer.completeLast(with: .failure(.deviceUnavailable))
        XCTAssertFalse(model.isApplying)
        XCTAssertEqual(model.lastResult, .failed(HFDWriteError.deviceUnavailable.message))
        model.applySelected()
        XCTAssertEqual(harness.writer.applyCount, 2)
        XCTAssertTrue(model.isApplying)
        XCTAssertNil(model.lastResult)
        harness.writer.completeLast(with: .success(()))
        XCTAssertEqual(model.lastResult, .applied)
    }

    func testApplyDoesNothingWithoutSelection() throws {
        let harness = StudioTestHarness()
        var library = ThemeLibrary.starters()
        library.selectedID = UUID()
        let model = try harness.makeModel(usbPresent: true, seed: library)
        XCTAssertNil(model.selectedTheme)
        model.applySelected()
        XCTAssertEqual(harness.writer.applyCount, 0)
        XCTAssertFalse(model.isApplying)
        XCTAssertNil(model.lastResult)
    }

    func testMonitorDrivesUSBReady() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel(usbPresent: false)
        XCTAssertFalse(model.usbReady)
        harness.monitor.setPresent(true)
        XCTAssertTrue(model.usbReady)
        harness.monitor.setPresent(false)
        XCTAssertFalse(model.usbReady)
    }
}
