import XCTest
@testable import K10Battery

final class InputMonitoringControllerTests: XCTestCase {
    func testResetArgumentsTargetsListenEventForBundle() {
        XCTAssertEqual(
            InputMonitoringController.resetArguments,
            ["reset", "ListenEvent", "dev.hasanalituran.k10battery"]
        )
    }
}
