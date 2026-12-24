import XCTest
@testable import K10BatteryCore

final class BatteryReportParserTests: XCTestCase {
    func testGetReportWithReportIDPrefix() {
        XCTAssertEqual(
            BatteryReportParser.parseGetReport([0x03, 0x0a, 0xdc, 0x2c, 0x26, 0xd1, 0x3c, 0xd6]),
            10
        )
        XCTAssertEqual(BatteryReportParser.parseGetReport([0x03, 0x64]), 100)
    }

    func testGetReportBarePercent() {
        XCTAssertEqual(BatteryReportParser.parseGetReport([0x64]), 100)
    }

    func testGetReportRejectsOutOfRangeAndMalformed() {
        XCTAssertNil(BatteryReportParser.parseGetReport([0x03, 0x65]))
        XCTAssertNil(BatteryReportParser.parseGetReport([0x03]))
        XCTAssertNil(BatteryReportParser.parseGetReport([]))
    }

    func testInputReportOnlyAcceptsBatteryReportID() {
        XCTAssertEqual(BatteryReportParser.parseInputReport(reportID: 3, [0x0a]), 10)
        XCTAssertEqual(BatteryReportParser.parseInputReport(reportID: 3, [0x03, 0x0a]), 10)
        XCTAssertNil(BatteryReportParser.parseInputReport(reportID: 1, [0x0a]))
        XCTAssertNil(BatteryReportParser.parseInputReport(reportID: 3, [0x65]))
    }

    func testRefreshAckMatching() {
        let ack: [UInt8] = [0xB1, 0x30, 0x01] + [UInt8](repeating: 0, count: 39)
        XCTAssertTrue(BatteryReportParser.isRefreshAck(reportID: 0xB1, ack))
        XCTAssertFalse(BatteryReportParser.isRefreshAck(reportID: 0xB1, [0xB1, 0x30, 0x00]))
        XCTAssertFalse(BatteryReportParser.isRefreshAck(reportID: 0x11, ack))
        XCTAssertFalse(BatteryReportParser.isRefreshAck(reportID: 0xB1, [0xB1, 0x30]))
    }
}
