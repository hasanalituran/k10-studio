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

    func testKeyFramesCoverAllKeysAndFitBounds() {
        XCTAssertEqual(K10Layout.layoutWidth, 22.75)
        XCTAssertEqual(K10Layout.layoutHeight, 6)
        XCTAssertEqual(K10Layout.keyFrames.count, 104)
        XCTAssertEqual(K10Layout.keyFrames.map(\.keyIndex), Array(0..<104))
        for frame in K10Layout.keyFrames {
            XCTAssertGreaterThanOrEqual(frame.x, 0)
            XCTAssertGreaterThanOrEqual(frame.y, 0)
            XCTAssertGreaterThan(frame.width, 0)
            XCTAssertGreaterThan(frame.height, 0)
            XCTAssertLessThanOrEqual(frame.x + frame.width, K10Layout.layoutWidth + 0.0001)
            XCTAssertLessThanOrEqual(frame.y + frame.height, K10Layout.layoutHeight)
        }
    }

    func testKeyFramesDoNotOverlap() {
        let frames = K10Layout.keyFrames
        for i in 0..<frames.count {
            for j in (i + 1)..<frames.count {
                let a = frames[i]
                let b = frames[j]
                let overlaps = a.x < b.x + b.width && b.x < a.x + a.width
                    && a.y < b.y + b.height && b.y < a.y + a.height
                XCTAssertFalse(overlaps, "keys \(a.keyIndex) and \(b.keyIndex) overlap")
            }
        }
    }

    func testPhysicalFramesMatchAnsiFullSizeLayout() {
        func frame(_ key: Int) -> KeyFrame {
            K10Layout.keyFrames[key]
        }
        // Function row: Esc, groups of F keys with gaps, then PrtSc/Mute/Light above nav.
        XCTAssertEqual(frame(0), KeyFrame(keyIndex: 0, x: 0, y: 0, width: 1, height: 1))
        XCTAssertEqual(frame(6), KeyFrame(keyIndex: 6, x: 2, y: 0, width: 1, height: 1))
        XCTAssertEqual(frame(25), KeyFrame(keyIndex: 25, x: 6.5, y: 0, width: 1, height: 1))
        XCTAssertEqual(frame(63), KeyFrame(keyIndex: 63, x: 14, y: 0, width: 1, height: 1))
        XCTAssertEqual(frame(74), KeyFrame(keyIndex: 74, x: 15.5, y: 0, width: 1, height: 1))
        XCTAssertEqual(frame(83), KeyFrame(keyIndex: 83, x: 17.5, y: 0, width: 1, height: 1))

        // Main rows: wide keys.
        XCTAssertEqual(frame(69), KeyFrame(keyIndex: 69, x: 13, y: 1, width: 2, height: 1))     // Bksp
        XCTAssertEqual(frame(2), KeyFrame(keyIndex: 2, x: 0, y: 2, width: 1.5, height: 1))      // Tab
        XCTAssertEqual(frame(73), KeyFrame(keyIndex: 73, x: 13.5, y: 2, width: 1.5, height: 1)) // \
        XCTAssertEqual(frame(3), KeyFrame(keyIndex: 3, x: 0, y: 3, width: 1.75, height: 1))     // Caps
        XCTAssertEqual(frame(71), KeyFrame(keyIndex: 71, x: 12.75, y: 3, width: 2.25, height: 1)) // Enter
        XCTAssertEqual(frame(4), KeyFrame(keyIndex: 4, x: 0, y: 4, width: 2.25, height: 1))     // LShift
        XCTAssertEqual(frame(67), KeyFrame(keyIndex: 67, x: 12.25, y: 4, width: 2.75, height: 1)) // RShift
        XCTAssertEqual(frame(35), KeyFrame(keyIndex: 35, x: 3.75, y: 5, width: 6.25, height: 1)) // Space
        XCTAssertEqual(frame(5), KeyFrame(keyIndex: 5, x: 0, y: 5, width: 1.25, height: 1))     // LCtrl
        XCTAssertEqual(frame(72), KeyFrame(keyIndex: 72, x: 13.75, y: 5, width: 1.25, height: 1)) // RCtrl

        // Navigation cluster and arrows.
        XCTAssertEqual(frame(75), KeyFrame(keyIndex: 75, x: 15.5, y: 1, width: 1, height: 1))    // Ins
        XCTAssertEqual(frame(85), KeyFrame(keyIndex: 85, x: 17.5, y: 2, width: 1, height: 1))    // PgDn
        XCTAssertEqual(frame(81), KeyFrame(keyIndex: 81, x: 16.5, y: 4, width: 1, height: 1))    // ↑
        XCTAssertEqual(frame(77), KeyFrame(keyIndex: 77, x: 15.5, y: 5, width: 1, height: 1))    // ←
        XCTAssertEqual(frame(82), KeyFrame(keyIndex: 82, x: 16.5, y: 5, width: 1, height: 1))    // ↓
        XCTAssertEqual(frame(86), KeyFrame(keyIndex: 86, x: 17.5, y: 5, width: 1, height: 1))    // →

        // Numpad, including tall + / Enter and wide 0.
        XCTAssertEqual(frame(87), KeyFrame(keyIndex: 87, x: 18.75, y: 1, width: 1, height: 1))   // Num
        XCTAssertEqual(frame(101), KeyFrame(keyIndex: 101, x: 21.75, y: 1, width: 1, height: 1)) // -
        XCTAssertEqual(frame(102), KeyFrame(keyIndex: 102, x: 21.75, y: 2, width: 1, height: 2)) // +
        XCTAssertEqual(frame(103), KeyFrame(keyIndex: 103, x: 21.75, y: 4, width: 1, height: 2)) // NEnt
        XCTAssertEqual(frame(91), KeyFrame(keyIndex: 91, x: 18.75, y: 5, width: 2, height: 1))   // N0
        XCTAssertEqual(frame(100), KeyFrame(keyIndex: 100, x: 20.75, y: 5, width: 1, height: 1)) // N.
    }

    func testKeyIndexAtUnitPointHitTesting() {
        XCTAssertEqual(K10Layout.keyIndex(atUnitX: 0.5, unitY: 0.5), 0)       // Esc
        XCTAssertEqual(K10Layout.keyIndex(atUnitX: 5, unitY: 5.5), 35)       // Space
        XCTAssertEqual(K10Layout.keyIndex(atUnitX: 22, unitY: 2.5), 102)     // + (row 2-3)
        XCTAssertEqual(K10Layout.keyIndex(atUnitX: 22, unitY: 4.5), 103)     // NEnt (row 4-5)
        XCTAssertEqual(K10Layout.keyIndex(atUnitX: 19, unitY: 5.5), 91)      // wide 0
        XCTAssertNil(K10Layout.keyIndex(atUnitX: 1.5, unitY: 0.5))           // gap after Esc
        XCTAssertNil(K10Layout.keyIndex(atUnitX: 15, unitY: 1.5))            // gap before nav
        XCTAssertNil(K10Layout.keyIndex(atUnitX: -0.1, unitY: 1))
        XCTAssertNil(K10Layout.keyIndex(atUnitX: 23, unitY: 1))
        XCTAssertNil(K10Layout.keyIndex(atUnitX: .nan, unitY: 1))
    }
}
