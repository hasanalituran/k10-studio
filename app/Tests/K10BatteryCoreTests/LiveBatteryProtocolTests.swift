import XCTest
@testable import K10BatteryCore

/// Live-captured read-only snapshot (2026-12-25) used as the golden fixture for the live
/// battery guards. All values come from real feature 0x71/0x72 reads on the keyboard.
enum LiveBatteryGolden {
    static func input() -> LiveBatteryGuardInput {
        LiveBatteryGuardInput(
            versionReply: KeepAwake.expectedVersionReply + [UInt8](repeating: 0, count: 28),
            appObjectPointer: [0x6C, 0xC8, 0x20, 0x00],   // 0x20c86c
            appObject: [
                0x5C, 0x8D, 0x20, 0x00, 0x45, 0x54, 0x55, 0x4D, 0xE8, 0x0E, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00,
                0xF4, 0x3B, 0x20, 0x00, 0x01, 0x00, 0x00, 0x00, 0x13, 0x00, 0x00, 0x00, 0x13, 0x00, 0x00, 0x00,
            ],
            batteryPointer: [0x34, 0xCA, 0x20, 0x00],     // 0x20ca34
            batteryObject: [
                0xF4, 0xC2, 0x04, 0x00,                   // ROM vtable 0x0004c2f4
                0x03, 0x45, 0xDC, 0x2C, 0x26, 0xD1, 0x3C, 0xD6, // cached HID report 3 (69%)
                0x00, 0x00, 0x00, 0x00,
                0xA8, 0xCA, 0x20, 0x00,
                0x44, 0x01, 0x32, 0xFB,                   // live percent 0x44 = 68%
                0xBC, 0x06, 0x00, 0x00, 0xC2, 0x06, 0x00, 0x00,
            ],
            converterPointer: [0xD8, 0xCA, 0x20, 0x00],   // 0x20cad8
            converterVtable: [0x28, 0xBD, 0x04, 0x00],    // ROM vtable 0x0004bd28
            config: [
                0x09, 0xB8, 0x0B, 0x00, 0x00, 0x00, 0x2A, 0x75, 0x15, 0x08, 0x12, 0x07, 0x09, 0x06, 0x00, 0x00,
                0x64, 0x03, 0x08, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x02, 0x05, 0x07, 0x00, 0x80, 0x03, 0x01,
            ]
        )
    }
}

final class LiveBatteryProtocolTests: XCTestCase {
    func testGoldenLiveSnapshotIsValid() {
        let result = LiveBattery.evaluateGuards(LiveBatteryGolden.input())
        guard case .valid(let state) = result else {
            return XCTFail("expected valid golden snapshot, got \(result)")
        }
        XCTAssertEqual(state.livePercent, 68)
        XCTAssertEqual(state.cachedPercent, 69)
    }

    func testVersionGuard() {
        var input = LiveBatteryGolden.input()
        input.versionReply[0] ^= 1
        XCTAssertEqual(LiveBattery.evaluateGuards(input), .invalid(.versionMismatch))
        var short = LiveBatteryGolden.input()
        short.versionReply = Array(KeepAwake.expectedVersionReply.prefix(13))
        XCTAssertEqual(LiveBattery.evaluateGuards(short), .invalid(.versionMismatch))
    }

    func testAppObjectGuards() {
        for pointer: UInt32 in [0x200000, 0x20AFFC, 0x20C86D, 0x210000] {
            var input = LiveBatteryGolden.input()
            input.appObjectPointer = le32(pointer)
            XCTAssertEqual(LiveBattery.evaluateGuards(input), .invalid(.appObjectPointerOutOfRange), "0x\(String(pointer, radix: 16))")
        }
        var vtable = LiveBatteryGolden.input()
        vtable.appObject[0] = 0xF8
        vtable.appObject[1] = 0x8B
        XCTAssertEqual(LiveBattery.evaluateGuards(vtable), .invalid(.appObjectVtableMismatch))
    }

    func testBatteryObjectGuards() {
        var pointer = LiveBatteryGolden.input()
        pointer.batteryPointer = le32(0x20CA35)
        XCTAssertEqual(LiveBattery.evaluateGuards(pointer), .invalid(.batteryPointerOutOfRange))
        var outOfRange = LiveBatteryGolden.input()
        outOfRange.batteryPointer = le32(0x208000)
        XCTAssertEqual(LiveBattery.evaluateGuards(outOfRange), .invalid(.batteryPointerOutOfRange))

        var vtable = LiveBatteryGolden.input()
        vtable.batteryObject[0] ^= 1
        XCTAssertEqual(LiveBattery.evaluateGuards(vtable), .invalid(.batteryVtableMismatch))

        var cachedID = LiveBatteryGolden.input()
        cachedID.batteryObject[4] = 0x04
        XCTAssertEqual(LiveBattery.evaluateGuards(cachedID), .invalid(.cachedReportInvalid))

        var cachedHigh = LiveBatteryGolden.input()
        cachedHigh.batteryObject[5] = 101
        XCTAssertEqual(LiveBattery.evaluateGuards(cachedHigh), .invalid(.cachedReportInvalid))

        var liveHigh = LiveBatteryGolden.input()
        liveHigh.batteryObject[0x14] = 101
        XCTAssertEqual(LiveBattery.evaluateGuards(liveHigh), .invalid(.livePercentInvalid))

        var shortObject = LiveBatteryGolden.input()
        shortObject.batteryObject = Array(LiveBatteryGolden.input().batteryObject.prefix(20))
        XCTAssertEqual(LiveBattery.evaluateGuards(shortObject), .invalid(.batteryVtableMismatch))
    }

    func testConverterGuards() {
        var pointer = LiveBatteryGolden.input()
        pointer.converterPointer = le32(0x20B001)
        XCTAssertEqual(LiveBattery.evaluateGuards(pointer), .invalid(.converterPointerOutOfRange))
        var pointerRange = LiveBatteryGolden.input()
        pointerRange.converterPointer = le32(0x20FFE0)
        XCTAssertEqual(LiveBattery.evaluateGuards(pointerRange), .invalid(.converterPointerOutOfRange))

        var vtable = LiveBatteryGolden.input()
        vtable.converterVtable[0] ^= 1
        XCTAssertEqual(LiveBattery.evaluateGuards(vtable), .invalid(.converterVtableMismatch))
    }

    func testConfigGuards() {
        func mutated(_ mutate: (inout [UInt8]) -> Void) -> LiveBatteryGuardInput {
            var input = LiveBatteryGolden.input()
            mutate(&input.config)
            return input
        }
        XCTAssertEqual(LiveBattery.evaluateGuards(mutated { $0[1] = 0xE9 }), .invalid(.configMismatch))
        XCTAssertEqual(LiveBattery.evaluateGuards(mutated { $0[9] = 7 }), .invalid(.configMismatch))
        XCTAssertEqual(LiveBattery.evaluateGuards(mutated { $0[0x0a] = 0x13 }), .invalid(.configMismatch))
        XCTAssertEqual(LiveBattery.evaluateGuards(mutated { $0[0x0c] = 0x0a }), .invalid(.configMismatch))
        XCTAssertEqual(LiveBattery.evaluateGuards(mutated { $0[0x10] = 99 }), .invalid(.configMismatch))
        XCTAssertEqual(LiveBattery.evaluateGuards(mutated { $0[0x11] = 4 }), .invalid(.configMismatch))
        XCTAssertEqual(LiveBattery.evaluateGuards(mutated { $0[0x12] = 7 }), .invalid(.configMismatch))
        var short = LiveBatteryGolden.input()
        short.config = Array(short.config.prefix(31))
        XCTAssertEqual(LiveBattery.evaluateGuards(short), .invalid(.configMismatch))
    }

    func testPercentFormulaMatchesROM() {
        XCTAssertEqual(LiveBattery.percent(forAverage: 0), 0)
        XCTAssertEqual(LiveBattery.percent(forAverage: 1544), 0)
        XCTAssertEqual(LiveBattery.percent(forAverage: 1545), 0)
        XCTAssertEqual(LiveBattery.percent(forAverage: 1546), 0)
        XCTAssertEqual(LiveBattery.percent(forAverage: 1548), 1)
        XCTAssertEqual(LiveBattery.percent(forAverage: 1727), 68)
        XCTAssertEqual(LiveBattery.percent(forAverage: 1728), 69)
        XCTAssertEqual(LiveBattery.percent(forAverage: 1809), 99)
        XCTAssertEqual(LiveBattery.percent(forAverage: 1810), 100)
        XCTAssertEqual(LiveBattery.percent(forAverage: 1900), 100)
    }

    func testMemoryReadRequestShape() {
        let request = KeepAwake.memoryReadRequest(address: 0x20CA34, length: 32)
        XCTAssertEqual(request, [0x71, 0x34, 0xCA, 0x20, 0x00, 0x20, 0x00, 0x51])
        XCTAssertEqual(request?.reduce(0) { ($0 + Int($1)) & 0xFF }, 0)
        XCTAssertNil(KeepAwake.memoryReadRequest(address: 0x200000, length: 0))
        XCTAssertNil(KeepAwake.memoryReadRequest(address: 0x200000, length: 33))
        let low = KeepAwake.memoryReadRequest(address: 0x0004C2F4, length: 4)
        XCTAssertEqual(low, [0x71, 0xF4, 0xC2, 0x04, 0x00, 0x04, 0x00, 0xD1])
    }

    func testMemoryReadResponseValidation() {
        var response: [UInt8] = [0x72, 0x34, 0xCA, 0x20, 0x00, 0x02, 0x00, 0xAB, 0xCD]
        response.append(KeepAwake.checksum(response))
        XCTAssertEqual(
            KeepAwake.parseMemoryReadResponse(response, size: response.count, address: 0x20CA34, length: 2),
            [0xAB, 0xCD]
        )
        XCTAssertNil(KeepAwake.parseMemoryReadResponse(response, size: response.count, address: 0x20CA35, length: 2))
        XCTAssertNil(KeepAwake.parseMemoryReadResponse(response, size: response.count, address: 0x20CA34, length: 3))
        XCTAssertNil(KeepAwake.parseMemoryReadResponse(response, size: response.count - 1, address: 0x20CA34, length: 2))

        var wrongID = response
        wrongID[0] = 0x71
        XCTAssertNil(KeepAwake.parseMemoryReadResponse(wrongID, size: wrongID.count, address: 0x20CA34, length: 2))

        var badChecksum = response
        badChecksum[7] ^= 1
        XCTAssertNil(KeepAwake.parseMemoryReadResponse(badChecksum, size: badChecksum.count, address: 0x20CA34, length: 2))

        var nonZeroReserved = response
        nonZeroReserved[6] = 1
        nonZeroReserved[8] = KeepAwake.checksum(Array(nonZeroReserved[0..<8]))
        XCTAssertNil(KeepAwake.parseMemoryReadResponse(nonZeroReserved, size: nonZeroReserved.count, address: 0x20CA34, length: 2))
    }

    private func le32(_ value: UInt32) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)]
    }
}
