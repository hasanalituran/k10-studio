import Foundation

public struct KeyDefinition: Equatable {
    public let index: Int
    public let label: String
    /// LED slot in the 144-slot colour buffer, or nil when the key has no controllable LED.
    public let ledSlot: Int?

    public init(index: Int, label: String, ledSlot: Int?) {
        self.index = index
        self.label = label
        self.ledSlot = ledSlot
    }
}

/// Physical keycap rectangle in key units (1 unit = one standard 1u key width),
/// origin top-left, matching the K10 ANSI full-size layout.
public struct KeyFrame: Equatable {
    public let keyIndex: Int
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(keyIndex: Int, x: Double, y: Double, width: Double, height: Double) {
        self.keyIndex = keyIndex
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// Keychron K10 (ANSI, 104 keys) layout and LED slot mapping, from OpenRGB MR !1447
/// (`k10_keychron`). The right-Windows key (index 62) has no controllable LED and is
/// mapped to `nil`; the "Light" key (index 83) maps to slot 115.
public enum K10Layout {
    public static let rows = 6
    public static let columns = 22
    public static let slotCount = 144
    /// Full keyboard field size in key units (main 15u + gaps + nav 3u + numpad 4u).
    public static let layoutWidth: Double = 22.75
    public static let layoutHeight: Double = 6.0

    /// 6 × 22 matrix of key indexes; nil = blank cell.
    public static let grid: [[Int?]] = [
        [0, 6, 9, 15, 20, 25, 30, 36, 41, 46, 51, 57, 63, nil, nil, 74, 78, 83, nil, nil, nil, nil],
        [1, 7, 10, 16, 21, 26, 31, 37, 42, 47, 52, 58, 64, 69, nil, 75, 79, 84, 87, 92, 96, 101],
        [2, nil, 11, 17, 22, 27, 32, 38, 43, 48, 53, 59, 65, 70, 73, 76, 80, 85, 88, 93, 97, 102],
        [3, nil, 12, 18, 23, 28, 33, 39, 44, 49, 54, 60, 66, 71, nil, nil, nil, nil, 89, 94, 98, nil],
        [4, nil, 13, 19, 24, 29, 34, 40, 45, 50, 55, 61, 67, nil, nil, nil, 81, nil, 90, 95, 99, 103],
        [5, 8, 14, nil, nil, nil, 35, nil, nil, nil, 56, 62, 68, 72, nil, 77, 82, 86, 91, nil, 100, nil],
    ]

    private static let labels: [String] = [
        "Esc", "~", "Tab", "Caps", "LShift", "LCtrl", "F1", "1", "Win", "F2", "2", "Q", "A", "Z",
        "LAlt", "F3", "3", "W", "S", "X", "F4", "4", "E", "D", "C", "F5", "5", "R", "F", "V",
        "F6", "6", "T", "G", "B", "Space", "F7", "7", "Y", "H", "N", "F8", "8", "U", "J", "M",
        "F9", "9", "I", "K", ",", "F10", "0", "O", "L", ".", "RAlt", "F11", "-", "P", ";", "/",
        "RWin", "F12", "=", "[", "'", "RShift", "Fn", "Bksp", "]", "Enter", "RCtrl", "\\", "PrtSc",
        "Ins", "Del", "←", "Mute", "Home", "End", "↑", "↓", "Light", "PgUp", "PgDn", "→", "Num",
        "N7", "N4", "N1", "N0", "N/", "N8", "N5", "N2", "N*", "N9", "N6", "N3", "N.", "N-", "N+", "NEnt",
    ]

    /// LED slot per key index 0…103. Index 62 (right Windows) is uncontrollable → nil.
    private static let ledSlots: [Int?] = [
        1, 19, 37, 55, 73, 91, 2, 20, 92, 3, 21, 38, 56, 74, 93, 4, 22, 39, 57, 75,
        5, 23, 40, 58, 76, 6, 24, 41, 59, 77, 7, 25, 42, 60, 78, 94, 8, 26, 43, 61,
        79, 9, 27, 44, 62, 80, 10, 28, 45, 63, 81, 11, 29, 46, 64, 82, 95, 12, 30, 47,
        65, 83, nil, 13, 31, 48, 66, 84, 96, 103, 49, 85, 98, 67, 112, 116, 119, 99, 113, 117,
        120, 101, 100, 115, 118, 121, 102, 32, 50, 68, 86, 104, 33, 51, 69, 87, 34, 52, 70, 88,
        105, 122, 123, 106,
    ]

    public static let keys: [KeyDefinition] = (0..<104).map { index in
        KeyDefinition(index: index, label: labels[index], ledSlot: ledSlots[index])
    }

    public static func ledSlot(forKey index: Int) -> Int? {
        guard index >= 0, index < keys.count else { return nil }
        return keys[index].ledSlot
    }

    public static func gridPosition(forKey index: Int) -> (row: Int, column: Int)? {
        guard index >= 0, index < keys.count else { return nil }
        for row in 0..<rows {
            for column in 0..<columns where grid[row][column] == index {
                return (row, column)
            }
        }
        return nil
    }

    /// Physical keycap rectangles for all 104 keys, ordered by key index.
    public static let keyFrames: [KeyFrame] = {
        var frames: [Int: KeyFrame] = [:]
        for row in 0..<rows {
            for column in 0..<columns {
                guard let keyIndex = grid[row][column],
                      let frame = physicalFrame(forKey: keyIndex, row: row, column: column) else { continue }
                frames[keyIndex] = frame
            }
        }
        return (0..<104).compactMap { frames[$0] }
    }()

    /// Key under a point in layout units (x right, y down), or nil for gaps/outside.
    public static func keyIndex(atUnitX x: Double, unitY y: Double) -> Int? {
        guard x.isFinite, y.isFinite, x >= 0, y >= 0, x < layoutWidth, y < layoutHeight else { return nil }
        for frame in keyFrames
        where x >= frame.x && x < frame.x + frame.width && y >= frame.y && y < frame.y + frame.height {
            return frame.keyIndex
        }
        return nil
    }

    private static func physicalFrame(forKey keyIndex: Int, row: Int, column: Int) -> KeyFrame? {
        // Numpad block: x 18.75…22.75, including wide 0 and tall + / Enter.
        if column >= 18 {
            let x = 18.75 + Double(column - 18)
            if keyIndex == 102 { // N+ spans rows 2…3
                return KeyFrame(keyIndex: keyIndex, x: x, y: Double(row), width: 1, height: 2)
            }
            if keyIndex == 103 { // NEnt spans rows 4…5
                return KeyFrame(keyIndex: keyIndex, x: x, y: Double(row), width: 1, height: 2)
            }
            if keyIndex == 91 { // N0 is 2u wide on the bottom row
                return KeyFrame(keyIndex: keyIndex, x: x, y: Double(row), width: 2, height: 1)
            }
            return KeyFrame(keyIndex: keyIndex, x: x, y: Double(row), width: 1, height: 1)
        }

        // Navigation cluster and arrows: x 15.5…18.5.
        if column >= 15 {
            return KeyFrame(
                keyIndex: keyIndex,
                x: 15.5 + Double(column - 15),
                y: Double(row),
                width: 1,
                height: 1
            )
        }

        // Main ANSI block: 15u wide.
        switch row {
        case 0:
            // Esc, gap, F1–F4, gap, F5–F8, gap, F9–F12.
            let fRowX: [Double] = [0, 2, 3, 4, 5, 6.5, 7.5, 8.5, 9.5, 11, 12, 13, 14]
            guard column >= 0, column < fRowX.count else { return nil }
            return KeyFrame(keyIndex: keyIndex, x: fRowX[column], y: 0, width: 1, height: 1)
        case 1:
            if column == 13 { // Backspace
                return KeyFrame(keyIndex: keyIndex, x: 13, y: 1, width: 2, height: 1)
            }
            return KeyFrame(keyIndex: keyIndex, x: Double(column), y: 1, width: 1, height: 1)
        case 2:
            if column == 0 { // Tab
                return KeyFrame(keyIndex: keyIndex, x: 0, y: 2, width: 1.5, height: 1)
            }
            if column == 14 { // Backslash
                return KeyFrame(keyIndex: keyIndex, x: 13.5, y: 2, width: 1.5, height: 1)
            }
            return KeyFrame(keyIndex: keyIndex, x: 1.5 + Double(column - 2), y: 2, width: 1, height: 1)
        case 3:
            if column == 0 { // Caps Lock
                return KeyFrame(keyIndex: keyIndex, x: 0, y: 3, width: 1.75, height: 1)
            }
            if column == 13 { // Enter
                return KeyFrame(keyIndex: keyIndex, x: 12.75, y: 3, width: 2.25, height: 1)
            }
            return KeyFrame(keyIndex: keyIndex, x: 1.75 + Double(column - 2), y: 3, width: 1, height: 1)
        case 4:
            if column == 0 { // Left Shift
                return KeyFrame(keyIndex: keyIndex, x: 0, y: 4, width: 2.25, height: 1)
            }
            if column == 12 { // Right Shift
                return KeyFrame(keyIndex: keyIndex, x: 12.25, y: 4, width: 2.75, height: 1)
            }
            return KeyFrame(keyIndex: keyIndex, x: 2.25 + Double(column - 2), y: 4, width: 1, height: 1)
        case 5:
            switch column {
            case 0: return KeyFrame(keyIndex: keyIndex, x: 0, y: 5, width: 1.25, height: 1)
            case 1: return KeyFrame(keyIndex: keyIndex, x: 1.25, y: 5, width: 1.25, height: 1)
            case 2: return KeyFrame(keyIndex: keyIndex, x: 2.5, y: 5, width: 1.25, height: 1)
            case 6: return KeyFrame(keyIndex: keyIndex, x: 3.75, y: 5, width: 6.25, height: 1)
            case 10...13:
                return KeyFrame(keyIndex: keyIndex, x: 10 + Double(column - 10) * 1.25, y: 5, width: 1.25, height: 1)
            default: return nil
            }
        default:
            return nil
        }
    }
}
