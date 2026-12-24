import XCTest
import CoreFoundation
@testable import K10BatteryCore

final class PowerSourceDetailsTests: XCTestCase {
    private let serial = "DC:2C:26:D1:3C:D6"

    func testClampsCapacityAboveAndBelowRange() {
        XCTAssertEqual(PowerSourceDetails.make(percent: 120, serial: serial)["Current Capacity"] as? Int, 100)
        XCTAssertEqual(PowerSourceDetails.make(percent: -5, serial: serial)["Current Capacity"] as? Int, 0)
        XCTAssertEqual(PowerSourceDetails.make(percent: 57, serial: serial)["Current Capacity"] as? Int, 57)
    }

    func testRequiredAccessoryFields() {
        let details = PowerSourceDetails.make(percent: 57, serial: serial)
        XCTAssertEqual(details["Name"] as? String, "Keychron K10")
        XCTAssertEqual(details["Type"] as? String, "Accessory Source")
        XCTAssertEqual(details["Accessory Category"] as? String, "Keyboard")
        XCTAssertEqual(details["Accessory Identifier"] as? String, serial)
        XCTAssertEqual(details["Max Capacity"] as? Int, 100)
        XCTAssertEqual(details["Power Source State"] as? String, "Battery Power")
        XCTAssertEqual(details["Transport Type"] as? String, "Bluetooth")
        XCTAssertEqual(details["Vendor ID"] as? Int, 1452)
        XCTAssertEqual(details["Product ID"] as? Int, 591)
        XCTAssertEqual(details["Vendor ID Source"] as? Int, 2)
        XCTAssertEqual(details["Low Warn Level"] as? Int, 15)
    }

    func testChargingAndPresentAreRealCFBooleans() {
        let details = PowerSourceDetails.make(percent: 57, serial: serial)
        let charging = details["Is Charging"] as AnyObject
        let present = details["Is Present"] as AnyObject
        XCTAssertEqual(CFGetTypeID(charging), CFBooleanGetTypeID())
        XCTAssertEqual(CFGetTypeID(present), CFBooleanGetTypeID())
        XCTAssertEqual(charging as? Bool, false)
        XCTAssertEqual(present as? Bool, true)
    }

    func testRejectedBatteryBytesNeverReachTheBuilder() {
        let bytes: [UInt8] = [0x03, 0x65]
        let details = BatteryReportParser.parseGetReport(bytes).map {
            PowerSourceDetails.make(percent: $0, serial: serial)
        }
        XCTAssertNil(details)
    }
}
