import XCTest
@testable import K10BatteryCore

final class K10LayoutTests: XCTestCase {
    func testGridShapeAndKeyIndexes() {
        XCTAssertEqual(K10Layout.rows, 6)
        XCTAssertEqual(K10Layout.columns, 22)
        XCTAssertEqual(K10Layout.slotCount, 144)
        XCTAssertEqual(K10Layout.grid.count, 6)
        for row in K10Layout.grid { XCTAssertEqual(row.count, 22) }
        let indexes = K10Layout.grid.flatMap { $0 }.compactMap { $0 }
        XCTAssertEqual(indexes.count, 104)
        XCTAssertEqual(Set(indexes), Set(0..<104))
    }

    func testKeysAndSlots() {
        XCTAssertEqual(K10Layout.keys.count, 104)
        XCTAssertEqual(K10Layout.keys.map(\.index), Array(0..<104))
        for key in K10Layout.keys { XCTAssertFalse(key.label.isEmpty) }
        let controllableSlots = K10Layout.keys.compactMap(\.ledSlot)
        XCTAssertEqual(controllableSlots.count, 103)
        XCTAssertEqual(Set(controllableSlots).count, 103)
        XCTAssertTrue(controllableSlots.allSatisfy { (0..<144).contains($0) })
        XCTAssertNil(K10Layout.ledSlot(forKey: 62))
        XCTAssertEqual(K10Layout.ledSlot(forKey: 0), 1)
        XCTAssertEqual(K10Layout.ledSlot(forKey: 83), 115)
        XCTAssertNil(K10Layout.ledSlot(forKey: 104))
        XCTAssertNil(K10Layout.ledSlot(forKey: -1))
        XCTAssertEqual(K10Layout.keys[0].label, "Esc")
        XCTAssertEqual(K10Layout.keys[35].label, "Space")
        XCTAssertEqual(K10Layout.keys[62].label, "RWin")
        XCTAssertEqual(K10Layout.keys[83].label, "Light")
    }

    func testGridPositions() {
        XCTAssertEqual(K10Layout.gridPosition(forKey: 0)?.row, 0)
        XCTAssertEqual(K10Layout.gridPosition(forKey: 0)?.column, 0)
        XCTAssertEqual(K10Layout.gridPosition(forKey: 101)?.row, 1)
        XCTAssertEqual(K10Layout.gridPosition(forKey: 101)?.column, 21)
        XCTAssertEqual(K10Layout.gridPosition(forKey: 103)?.row, 4)
        XCTAssertEqual(K10Layout.gridPosition(forKey: 103)?.column, 21)
        XCTAssertNil(K10Layout.gridPosition(forKey: 104))
    }
}
