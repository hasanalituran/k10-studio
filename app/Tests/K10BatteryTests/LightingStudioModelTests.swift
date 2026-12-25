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
}
