import Foundation

public enum BatteryReportParser {
    /// Parses bytes from `IOHIDDeviceGetReport(kIOHIDReportTypeInput, 3)`.
    /// The live keyboard returns `[0x03, percent, <6 bytes>…]`; a bare `[percent]` is also accepted.
    public static func parseGetReport(_ bytes: [UInt8]) -> Int? {
        if bytes.count >= 2, bytes[0] == 0x03 {
            return valid(bytes[1])
        }
        if bytes.count == 1, bytes[0] != 0x03 {
            return valid(bytes[0])
        }
        return nil
    }

    /// Parses an input-report callback payload for Battery Strength (report ID 3).
    public static func parseInputReport(reportID: UInt32, _ bytes: [UInt8]) -> Int? {
        guard reportID == 3 else { return nil }
        if bytes.count >= 2, bytes[0] == 0x03 {
            return valid(bytes[1])
        }
        if bytes.count >= 1, bytes[0] != 0x03 {
            return valid(bytes[0])
        }
        return nil
    }

    /// The module acknowledges the refresh command with `B1 30 01 …` (input report ID 0xB1).
    public static func isRefreshAck(reportID: UInt32, _ bytes: [UInt8]) -> Bool {
        reportID == 0xB1 && bytes.count >= 3 && bytes[1] == 0x30 && bytes[2] == 0x01
    }

    private static func valid(_ byte: UInt8) -> Int? {
        Int(byte) <= 100 ? Int(byte) : nil
    }
}
