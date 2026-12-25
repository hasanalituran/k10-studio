import XCTest
@testable import K10BatteryCore

final class HFDProtocolTests: XCTestCase {
    func testStaticYellowGoldenSequence() {
        let yellow = LightingColor(r: 0xFF, g: 0xC8, b: 0x00)
        let theme = LightingTheme(name: "Yellow", activeMode: .solid, solid: SolidConfig(color: yellow, brightness: 15))
        let packets = HFDProtocol.packets(for: theme)
        XCTAssertEqual(packets.count, 22)
        for packet in packets { XCTAssertEqual(packet.count, 64) }
        XCTAssertEqual(Array(packets[0].prefix(2)), [0x04, 0x19])
        XCTAssertEqual(Array(packets[1].prefix(2)), [0x04, 0x13])
        XCTAssertEqual(packets[1][8], 0x12)
        let page = packets[2]
        XCTAssertEqual(Array(page[0..<4]), [0x01, 0xFF, 0xC8, 0x00])
        XCTAssertEqual(page[8], 0x00)
        XCTAssertEqual(page[9], 0x0F)
        XCTAssertEqual(page[10], 0x00)
        XCTAssertEqual(page[11], 0x00)
        XCTAssertEqual(Array(page[14..<16]), [0xAA, 0x55])
        XCTAssertEqual(page[16], 0x02)                    // slot 1 = Keystroke light up
        XCTAssertEqual(page[25], 0x0F)                    // default brightness
        XCTAssertEqual(Array(page[30..<32]), [0xAA, 0x55])
        for index in 7...9 { XCTAssertEqual(packets[index], [UInt8](repeating: 0, count: 64)) }
        XCTAssertEqual(Array(packets[10][0..<4]), [0x80, 0xFF, 0xC8, 0x00])
        XCTAssertEqual(Array(packets[18][60..<64]), [0x80, 0xFF, 0xC8, 0x00])
        XCTAssertEqual(Array(packets[19][0..<16]), Array(page[0..<16]))
        XCTAssertEqual(packets[20], [0x04, 0x02] + [UInt8](repeating: 0, count: 62))
        XCTAssertEqual(packets[21], [0x04, 0xF0] + [UInt8](repeating: 0, count: 62))
    }

    func testPerKeyCustomSequenceAndSelectedPage() {
        var colors = ThemeGenerators.filled(.black)
        colors = ThemeGenerators.painted(colors, keyIndex: 0, color: LightingColor(r: 0xFF, g: 0, b: 0))
        let theme = LightingTheme(name: "Test", activeMode: .perKey, perKey: PerKeyConfig(colors: colors, brightness: 12))
        let packets = HFDProtocol.packets(for: theme)
        XCTAssertEqual(Array(packets[0].prefix(2)), [0x04, 0x18])
        XCTAssertEqual(packets[19][0], 0x80)
        XCTAssertEqual(packets[19][9], 12)
        XCTAssertEqual(Array(packets[19][14..<16]), [0xAA, 0x55])
        XCTAssertEqual(Array(packets[10][4..<8]), [0x80, 0xFF, 0x00, 0x00]) // Esc -> slot 1
        XCTAssertEqual(Array(packets[10][0..<4]), [0x80, 0x00, 0x00, 0x00])
    }

    func testEffectSequenceBreathing() {
        let effect = BuiltInEffect(value: 0x07, color: LightingColor(r: 0xFF, g: 0x6B, b: 0x35), brightness: 12, speed: 5, direction: 0)
        let theme = LightingTheme(name: "Sunset", activeMode: .effect, effect: effect)
        let packets = HFDProtocol.packets(for: theme)
        XCTAssertEqual(Array(packets[0].prefix(2)), [0x04, 0x19])
        let page = packets[3]   // slots 4...7; Breathing is slot 6 -> offset 32
        XCTAssertEqual(Array(page[32..<36]), [0x07, 0xFF, 0x6B, 0x35])
        XCTAssertEqual(page[41], 12)
        XCTAssertEqual(page[42], 5)
        XCTAssertEqual(page[43], 0)
        XCTAssertEqual(Array(page[46..<48]), [0xAA, 0x55])
        XCTAssertEqual(Array(packets[19][0..<16]), Array(page[32..<48]))
        XCTAssertEqual(Array(packets[10][0..<4]), [0x80, 0xFF, 0x6B, 0x35])
    }

    func testEffectValuesAreClampedAndUnknownFallsBackToOff() {
        let wild = BuiltInEffect(value: 0x07, color: .white, brightness: 250, speed: 200, direction: 99)
        let theme = LightingTheme(name: "Wild", activeMode: .effect, effect: wild)
        let page = HFDProtocol.packets(for: theme)[3]
        XCTAssertEqual(page[41], 15)
        XCTAssertEqual(page[42], 15)
        // Breathing has no direction field, so its direction byte stays zero.
        XCTAssertEqual(page[43], 0)
        // Direction is clamped only on modes that support it (Horizontal gradient, 0x0B, slot 10).
        let directed = LightingTheme(name: "Directed", activeMode: .effect, effect: BuiltInEffect(value: 0x0B, color: .white, brightness: 15, speed: 0, direction: 99))
        let directedPage = HFDProtocol.packets(for: directed)[4]
        XCTAssertEqual(directedPage[32 + 11], 3)

        let unknown = LightingTheme(name: "Unknown", activeMode: .effect, effect: BuiltInEffect(value: 0xFE, color: .white, brightness: 15, speed: 0, direction: 0))
        let packets = HFDProtocol.packets(for: unknown)
        XCTAssertEqual(packets[19][0], 0x80)
        XCTAssertEqual(Array(packets[10][0..<4]), [0x80, 0x00, 0x00, 0x00])
    }

    func testColourlessModesAndOffIgnoreColour() {
        let random = LightingTheme(name: "Random", activeMode: .effect, effect: BuiltInEffect(value: 0x06, color: .white, brightness: 8, speed: 4, direction: 0))
        let packets = HFDProtocol.packets(for: random)
        let page = packets[3]   // Random colours is slot 5 -> offset 16
        XCTAssertEqual(page[16], 0x06)
        XCTAssertEqual(Array(page[17..<20]), [0, 0, 0])
        XCTAssertEqual(Array(packets[10][0..<4]), [0x80, 0x00, 0x00, 0x00])
    }
}
