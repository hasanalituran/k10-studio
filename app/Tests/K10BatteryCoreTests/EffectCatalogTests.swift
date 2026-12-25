import XCTest
@testable import K10BatteryCore

final class EffectCatalogTests: XCTestCase {
    func testCatalogShape() {
        XCTAssertEqual(EffectCatalog.all.map(\.value), (0x01...0x13).map { UInt8($0) } + [0x80])
        XCTAssertEqual(EffectCatalog.all.count, 20)
        XCTAssertEqual(Set(EffectCatalog.all.map(\.title)).count, 20)
        XCTAssertEqual(EffectCatalog.offValue, 0x80)
        for definition in EffectCatalog.all { XCTAssertFalse(definition.title.isEmpty) }
    }

    func testCapabilities() {
        let staticMode = EffectCatalog.definition(for: 0x01)
        XCTAssertEqual(staticMode?.hasColor, true)
        XCTAssertEqual(staticMode?.hasBrightness, true)
        XCTAssertEqual(staticMode?.hasSpeed, false)
        XCTAssertEqual(staticMode?.hasDirection, false)
        let random = EffectCatalog.definition(for: 0x06)
        XCTAssertEqual(random?.hasColor, false)
        XCTAssertEqual(random?.hasSpeed, true)
        let vertical = EffectCatalog.definition(for: 0x0A)
        XCTAssertEqual(vertical?.hasDirection, true)
        let breathing = EffectCatalog.definition(for: 0x07)
        XCTAssertEqual(breathing?.title, "Breathing")
        let off = EffectCatalog.definition(for: 0x80)
        XCTAssertEqual(off?.hasColor, false)
        XCTAssertEqual(off?.hasBrightness, false)
        XCTAssertEqual(off?.hasSpeed, false)
        XCTAssertEqual(off?.hasDirection, false)
        XCTAssertNil(EffectCatalog.definition(for: 0x00))
        XCTAssertNil(EffectCatalog.definition(for: 0xFE))
    }

    func testDirectionOnlyForTheFourDocumentedModes() {
        XCTAssertEqual(EffectCatalog.all.filter(\.hasDirection).map(\.value), [0x0A, 0x0B, 0x10, 0x13])
    }
}
