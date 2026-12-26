import XCTest
import K10BatteryCore
@testable import K10Battery

final class LightingPreviewTests: XCTestCase {
    private func luma(_ c: LightingColor) -> Int {
        Int(c.r) + Int(c.g) + Int(c.b)
    }

    func testSolidColorsAreUniformAndBrightnessScales() {
        let bright = LightingPreview.solidColors(color: .yellow, brightness: 15, time: 0)
        let dim = LightingPreview.solidColors(color: .yellow, brightness: 4, time: 0)
        XCTAssertEqual(bright.count, 104)
        XCTAssertEqual(dim.count, 104)
        XCTAssertEqual(Set(bright.map(\.hex)).count, 1)
        XCTAssertGreaterThan(luma(bright[0]), luma(dim[0]))
        XCTAssertGreaterThan(bright[0].r, 200)
        XCTAssertGreaterThan(bright[0].g, 150)
        // Even at brightness 15 the colour keeps its yellow hue balance.
        XCTAssertGreaterThan(bright[0].r, bright[0].b + 100)
    }

    func testOffAndUnknownEffectsProduceBlack() {
        for value in [EffectCatalog.offValue, UInt8(0xFE), UInt8(0x00)] {
            let effect = BuiltInEffect(value: value, color: .white, brightness: 15, speed: 5, direction: 0)
            let colors = LightingPreview.effectColors(effect, time: 1.25)
            XCTAssertEqual(colors.count, 104)
            XCTAssertEqual(colors, [LightingColor](repeating: .black, count: 104), "value \(value)")
        }
    }

    func testBreathingChangesOverTime() {
        let effect = BuiltInEffect(value: 0x07, color: .yellow, brightness: 15, speed: 8, direction: 0)
        let t0 = LightingPreview.effectColors(effect, time: 0)
        let t1 = LightingPreview.effectColors(effect, time: 1.1)
        XCTAssertEqual(t0.count, 104)
        XCTAssertNotEqual(t0, t1)
        XCTAssertTrue(t0.allSatisfy { $0 != .black })
    }

    func testDirectionAndSpeedAffectAnimatedEffects() {
        let base = BuiltInEffect(value: 0x0B, color: .white, brightness: 15, speed: 8, direction: 0)
        let reversed = BuiltInEffect(value: 0x0B, color: .white, brightness: 15, speed: 8, direction: 1)
        let fast = BuiltInEffect(value: 0x0B, color: .white, brightness: 15, speed: 15, direction: 0)
        let t0 = LightingPreview.effectColors(base, time: 0.4)
        XCTAssertNotEqual(t0, LightingPreview.effectColors(reversed, time: 0.4))
        XCTAssertNotEqual(t0, LightingPreview.effectColors(fast, time: 0.4))
    }

    func testBackAndForthHonoursDirection() {
        let ltr = BuiltInEffect(value: 0x13, color: .white, brightness: 15, speed: 8, direction: 0)
        let rtl = BuiltInEffect(value: 0x13, color: .white, brightness: 15, speed: 8, direction: 1)
        let dtl = BuiltInEffect(value: 0x13, color: .white, brightness: 15, speed: 8, direction: 2)
        let dtu = BuiltInEffect(value: 0x13, color: .white, brightness: 15, speed: 8, direction: 3)
        let t = 0.5
        let a = LightingPreview.effectColors(ltr, time: t)
        let b = LightingPreview.effectColors(rtl, time: t)
        let c = LightingPreview.effectColors(dtl, time: t)
        let d = LightingPreview.effectColors(dtu, time: t)
        XCTAssertNotEqual(a, b)
        XCTAssertNotEqual(c, d)
    }

    func testSolidPulseIsTimeBasedButUniform() {
        let t0 = LightingPreview.solidColors(color: .yellow, brightness: 10, time: 0)
        let t1 = LightingPreview.solidColors(color: .yellow, brightness: 10, time: 1.2)
        XCTAssertEqual(Set(t0.map(\.hex)).count, 1)
        XCTAssertEqual(Set(t1.map(\.hex)).count, 1)
        XCTAssertNotEqual(t0[0], t1[0])
    }

    func testSpectrumCycleVariesAcrossKeys() {
        let effect = BuiltInEffect(value: 0x08, color: nil, brightness: 15, speed: 8, direction: 0)
        let colors = LightingPreview.effectColors(effect, time: 0.6)
        XCTAssertEqual(colors.count, 104)
        XCTAssertGreaterThan(Set(colors.map(\.hex)).count, 10)
    }

    func testEveryCatalogEffectProduces104Colours() {
        for definition in EffectCatalog.all {
            let effect = BuiltInEffect(
                value: definition.value,
                color: .white,
                brightness: 10,
                speed: 6,
                direction: 2
            )
            let colors = LightingPreview.effectColors(effect, time: 0.3)
            XCTAssertEqual(colors.count, 104, definition.title)
            if definition.value == EffectCatalog.offValue {
                XCTAssertEqual(colors, [LightingColor](repeating: .black, count: 104))
            } else {
                XCTAssertTrue(colors.contains { $0 != .black }, definition.title)
            }
        }
    }
}
