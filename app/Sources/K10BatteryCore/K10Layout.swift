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

/// Keychron K10 (ANSI, 104 keys) layout and LED slot mapping, from OpenRGB MR !1447
/// (`k10_keychron`). The right-Windows key (index 62) has no controllable LED and is
/// mapped to `nil`; the "Light" key (index 83) maps to slot 115.
public enum K10Layout {
    public static let rows = 6
    public static let columns = 22
    public static let slotCount = 144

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
}
