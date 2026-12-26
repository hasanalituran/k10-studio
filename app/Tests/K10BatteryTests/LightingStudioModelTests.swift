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

    func testAppliedResultClearsAfterDelay() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel(usbPresent: true, resultDismissDelay: 0.08)
        model.applySelected()
        harness.writer.completeLast(with: .success(()))
        XCTAssertEqual(model.lastResult, .applied)
        let expectation = expectation(description: "result clears")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)
        XCTAssertNil(model.lastResult)
        XCTAssertFalse(model.isApplying)
    }

    func testFailedResultClearsAfterDelay() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel(usbPresent: true, resultDismissDelay: 0.05)
        model.applySelected()
        harness.writer.completeLast(with: .failure(.deviceUnavailable))
        XCTAssertEqual(model.lastResult, .failed(HFDWriteError.deviceUnavailable.message))
        let expectation = expectation(description: "failure clears")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)
        XCTAssertNil(model.lastResult)
        XCTAssertFalse(model.isApplying)
    }

    func testEditingOrSelectingClearsResultImmediately() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel(usbPresent: true)
        model.applySelected()
        harness.writer.completeLast(with: .success(()))
        XCTAssertEqual(model.lastResult, .applied)
        model.updateSelected { $0.name = "Edited" }
        XCTAssertNil(model.lastResult)

        model.applySelected()
        harness.writer.completeLast(with: .success(()))
        XCTAssertEqual(model.lastResult, .applied)
        let ocean = try XCTUnwrap(model.library.themes.first { $0.name == "Ocean" })
        model.selectTheme(ocean.id)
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
