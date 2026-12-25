import XCTest
@testable import K10BatteryCore

final class LightingColorTests: XCTestCase {
    func testHexParsing() {
        XCTAssertEqual(LightingColor(hex: "#ffc800"), LightingColor(r: 255, g: 200, b: 0))
        XCTAssertEqual(LightingColor(hex: "FFC800"), .yellow)
        XCTAssertEqual(LightingColor(hex: "  #00ff7f "), LightingColor(r: 0, g: 255, b: 127))
        XCTAssertNil(LightingColor(hex: ""))
        XCTAssertNil(LightingColor(hex: "#FFF"))
        XCTAssertNil(LightingColor(hex: "FFC80"))
        XCTAssertNil(LightingColor(hex: "GGGGGG"))
        XCTAssertNil(LightingColor(hex: "#FFC8000"))
        XCTAssertNil(LightingColor(hex: "ＦＦＣ８００"))
        XCTAssertNil(LightingColor(hex: "０１２３４５"))
    }

    func testHexFormattingAndRoundTrip() {
        XCTAssertEqual(LightingColor(r: 255, g: 200, b: 0).hex, "FFC800")
        XCTAssertEqual(LightingColor(r: 0, g: 10, b: 255).hex, "000AFF")
        for color in [LightingColor.black, .white, .yellow, LightingColor(r: 1, g: 2, b: 3)] {
            XCTAssertEqual(LightingColor(hex: color.hex), color)
        }
    }

    func testCodableRoundTrip() throws {
        let color = LightingColor(r: 12, g: 34, b: 56)
        let data = try JSONEncoder().encode(color)
        XCTAssertEqual(try JSONDecoder().decode(LightingColor.self, from: data), color)
    }

    func testCodableEncodesHexString() throws {
        let data = try JSONEncoder().encode(LightingColor(r: 0xFF, g: 0xC8, b: 0x00))
        XCTAssertEqual(String(data: data, encoding: .utf8), "\"FFC800\"")
    }

    func testCodableDecodesHexVariants() throws {
        for raw in ["\"FFC800\"", "\"ffc800\"", "\"#FFC800\"", "\"  ffc800  \""] {
            let color = try JSONDecoder().decode(LightingColor.self, from: Data(raw.utf8))
            XCTAssertEqual(color, .yellow, raw)
        }
    }

    func testCodableRejectsInvalidHex() {
        for raw in ["\"FFF\"", "\"GGGGGG\"", "\"\"", "123", "null", "\"ＦＦＣ８００\"", "\"０１２３４５\""] {
            XCTAssertThrowsError(try JSONDecoder().decode(LightingColor.self, from: Data(raw.utf8)), raw)
        }
    }
}
