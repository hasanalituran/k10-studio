import XCTest
import K10BatteryCore
@testable import K10Battery

final class AppDelegatePersistenceTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        suiteName = "K10BatteryTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testLoadDecodesSmallBlob() throws {
        let history = BatteryHistory(samples: [
            BatteryHistorySample(date: Date(timeIntervalSinceReferenceDate: 0), percent: 50),
        ])
        defaults.set(try JSONEncoder().encode(history), forKey: "history")
        XCTAssertEqual(AppDelegate.load(BatteryHistory.self, key: "history", defaults: defaults), history)
    }

    func testLoadRejectsOversizedBlob() {
        defaults.set(Data(count: AppConfig.maxStoredJSONBytes + 1), forKey: "history")
        XCTAssertNil(AppDelegate.load(BatteryHistory.self, key: "history", defaults: defaults))
    }

    func testLoadRejectsCorruptBlob() {
        defaults.set(Data("not json".utf8), forKey: "history")
        XCTAssertNil(AppDelegate.load(BatteryHistory.self, key: "history", defaults: defaults))
    }
}
