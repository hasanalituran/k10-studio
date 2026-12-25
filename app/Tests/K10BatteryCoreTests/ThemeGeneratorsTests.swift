import XCTest
@testable import K10BatteryCore

final class ThemeGeneratorsTests: XCTestCase {
    func testFilledAndPainted() {
        XCTAssertEqual(ThemeGenerators.filled(.yellow), [LightingColor](repeating: .yellow, count: 144))
        var colors = ThemeGenerators.filled(.black)
        colors = ThemeGenerators.painted(colors, keyIndex: 0, color: LightingColor(r: 0xFF, g: 0, b: 0))
        XCTAssertEqual(colors.count, 144)
        XCTAssertEqual(colors[1], LightingColor(r: 0xFF, g: 0, b: 0))   // Esc -> slot 1
        XCTAssertEqual(colors[0], .black)
        // Right-Windows key (62) is uncontrollable: unchanged.
        let before = colors
        XCTAssertEqual(ThemeGenerators.painted(colors, keyIndex: 62, color: .white), before)
        // Unknown key index ignored; short arrays are padded to 144.
        XCTAssertEqual(ThemeGenerators.painted(colors, keyIndex: 999, color: .white), before)
        let padded = ThemeGenerators.painted([LightingColor](repeating: .black, count: 3), keyIndex: 0, color: .white)
        XCTAssertEqual(padded.count, 144)
        XCTAssertEqual(padded[1], .white)
        XCTAssertEqual(padded[143], .black)
    }

    func testGradientHorizontalAndVertical() {
        let red = LightingColor(r: 255, g: 0, b: 0)
        let blue = LightingColor(r: 0, g: 0, b: 255)
        let horizontal = ThemeGenerators.gradient(from: red, to: blue, horizontal: true)
        XCTAssertEqual(horizontal.count, 144)
        XCTAssertEqual(horizontal[1], red)                              // Esc: row 0, col 0 -> slot 1
        XCTAssertEqual(horizontal[K10Layout.ledSlot(forKey: 101)!], blue) // Num -: row 1, col 21 -> slot 122
        let vertical = ThemeGenerators.gradient(from: red, to: blue, horizontal: false)
        XCTAssertEqual(vertical[1], red)                                // Esc: row 0 -> slot 1
        XCTAssertEqual(vertical[K10Layout.ledSlot(forKey: 5)!], blue)   // LCtrl: row 5 -> slot 91
        let same = ThemeGenerators.gradient(from: red, to: red, horizontal: true)
        for key in K10Layout.keys {
            if let slot = key.ledSlot { XCTAssertEqual(same[slot], red) }
        }
    }

    func testRandomisedIsDeterministicAndPaletteBounded() {
        let palette = [LightingColor(r: 1, g: 0, b: 0), LightingColor(r: 0, g: 1, b: 0), LightingColor(r: 0, g: 0, b: 1)]
        let a = ThemeGenerators.randomized(palette: palette, seed: 42)
        XCTAssertEqual(a.count, 144)
        XCTAssertEqual(a, ThemeGenerators.randomized(palette: palette, seed: 42))
        XCTAssertNotEqual(a, ThemeGenerators.randomized(palette: palette, seed: 43))
        for slot in 0..<144 where a[slot] != .black {
            XCTAssertTrue(palette.contains(a[slot]))
        }
        XCTAssertEqual(ThemeGenerators.randomized(palette: [], seed: 1), [LightingColor](repeating: .black, count: 144))
    }

    func testClamps() {
        XCTAssertEqual(ThemeGenerators.clampedBrightness(-1), 0)
        XCTAssertEqual(ThemeGenerators.clampedBrightness(15), 15)
        XCTAssertEqual(ThemeGenerators.clampedBrightness(16), 15)
        XCTAssertEqual(ThemeGenerators.clampedSpeed(200), 15)
        XCTAssertEqual(ThemeGenerators.clampedDirection(-5), 0)
        XCTAssertEqual(ThemeGenerators.clampedDirection(4), 3)
    }
}
