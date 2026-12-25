# K10 Lighting Studio Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a Lighting Studio to the existing K10 app: a theme library with Solid, Per-key and Built-in Effect modes, a paintable K10 keyboard map, and Apply over the USB HFD feature-report protocol (cable mode), while the Bluetooth battery monitor keeps working unchanged.

**Architecture:** `K10BatteryCore` gets pure, tested lighting models (colour, effect catalog, K10 layout, theme model + starters, generators, JSON store, HFD packet builder). The app target gets an HFD session/writer (IOKit feature reports), a USB keyboard presence monitor, a SwiftUI studio window and a `LightingStudioModel`, wired through the existing menu and `AppDelegate`. A CLI hardware gate validates effects and per-key custom mode on the real keyboard before the studio UI is built.

**Tech Stack:** Swift 6.0 tools / Swift 5 language mode, macOS 15 platform (`platforms: [.macOS("15.0")]`), SwiftUI + AppKit, IOKit HID, XCTest + TearPBT (core tests), SwiftPM.

**Spec:** `docs/superpowers/specs/2026-12-25-lighting-studio-design.md`

## Global Constraints

- `K10BatteryCore` stays pure Foundation (no AppKit/IOKit imports) and every behaviour there is covered by XCTest.
- Tests: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app`. Build/install: `./app/build.sh [--install]`.
- HFD writes only over the **USB cable-mode HFD interface**: Keychron K10, transport `USB`, usage page `1`, usage `6`, `MaxFeatureReportSize >= 64`; feature report ID `0`, bare 64-byte packets starting with header `0x04`. Never write to the Bluetooth device.
- Keep bundle id `dev.hasanalituran.k10battery`, app name `K10 Battery` and install path `/Applications/K10 Battery.app` (TCC/Input Monitoring preserved). No time-based scheduling in this plan.
- Themes persist at `~/Library/Application Support/K10Battery/themes.json`. No firmware flashing; lighting packets only (no battery/sleep writes).
- Defaults copied from OpenRGB: brightness `0x00…0x0F` (default max `0x0F`), speed `0x00…0x0F` (default `0x00`), direction `0x00…0x03`, effect check bytes `0xAA 0x55` at page offsets 14/15.
- Commits are local + `git push origin main` (private repo `hasanalituran/k10-battery`); `research/` stays untracked.

## Review Focus

1. **Hand-edited / older themes JSON** (colour count ≠ 144, brightness > 15, speed > 15, direction > 3, unknown effect value): model decoding normalises lengths, the protocol clamps values, unknown effect behaves like Off — no crash, no invalid packet. (Tests: Task 4 decode test, Task 7 clamp/unknown test.)
2. **Painting every key including the uncontrollable right-Windows key (index 62):** no slot outside `0..<144`, key 62 ignored, all other keys map to unique slots. (Tests: Task 3, Task 5.)
3. **Keyboard on Bluetooth only (no USB HFD interface):** editing/saving works, Apply is disabled with the plug-in hint, writer never touches the BT device. (Manual check: Task 12.)
4. **USB unplugged / cable switched mid-apply, or Apply clicked repeatedly:** one write at a time, overlapping calls ignored, failure surfaces and `isApplying` resets, the writer uses a snapshot of the theme. (Model guards in Task 10; manual check Task 12.)
5. **Degenerate generators:** empty palette, gradient with identical colours, unknown key index, short colour arrays — still produce a valid 144-slot array. (Tests: Task 5.)

---

### Task 1: `RGBColor`

**Files:**
- Create: `app/Sources/K10BatteryCore/LightingColor.swift`
- Test: `app/Tests/K10BatteryCoreTests/LightingColorTests.swift`

**Interfaces:**
- Produces: `public struct RGBColor: Codable, Equatable, Hashable { public var r, g, b: UInt8; public init(r:g:b:); public init?(hex: String); public var hex: String; public static let black, white, yellow: RGBColor }`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import K10BatteryCore

final class LightingColorTests: XCTestCase {
    func testHexParsing() {
        XCTAssertEqual(RGBColor(hex: "#ffc800"), RGBColor(r: 255, g: 200, b: 0))
        XCTAssertEqual(RGBColor(hex: "FFC800"), .yellow)
        XCTAssertEqual(RGBColor(hex: "  #00ff7f "), RGBColor(r: 0, g: 255, b: 127))
        XCTAssertNil(RGBColor(hex: ""))
        XCTAssertNil(RGBColor(hex: "#FFF"))
        XCTAssertNil(RGBColor(hex: "FFC80"))
        XCTAssertNil(RGBColor(hex: "GGGGGG"))
        XCTAssertNil(RGBColor(hex: "#FFC8000"))
    }

    func testHexFormattingAndRoundTrip() {
        XCTAssertEqual(RGBColor(r: 255, g: 200, b: 0).hex, "FFC800")
        XCTAssertEqual(RGBColor(r: 0, g: 10, b: 255).hex, "000AFF")
        for color in [RGBColor.black, .white, .yellow, RGBColor(r: 1, g: 2, b: 3)] {
            XCTAssertEqual(RGBColor(hex: color.hex), color)
        }
    }

    func testCodableRoundTrip() throws {
        let color = RGBColor(r: 12, g: 34, b: 56)
        let data = try JSONEncoder().encode(color)
        XCTAssertEqual(try JSONDecoder().decode(RGBColor.self, from: data), color)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter LightingColorTests`
Expected: compile failure (`RGBColor` not found).

- [ ] **Step 3: Implement `RGBColor` in `app/Sources/K10BatteryCore/LightingColor.swift`**

Parse: trim whitespace, drop an optional leading `#`, require exactly 6 ASCII hex digits (case-insensitive), else `nil`. `hex` returns 6 uppercase hex digits without `#` (`String(format: "%02X%02X%02X", r, g, b)`). `yellow = RGBColor(r: 255, g: 200, b: 0)`.

- [ ] **Step 4: Run the test to verify it passes**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter LightingColorTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/K10BatteryCore/LightingColor.swift app/Tests/K10BatteryCoreTests/LightingColorTests.swift
git commit -m "feat(core): RGBColor with hex parsing"
```

---

### Task 2: `EffectCatalog`

**Files:**
- Create: `app/Sources/K10BatteryCore/EffectCatalog.swift`
- Test: `app/Tests/K10BatteryCoreTests/EffectCatalogTests.swift`

**Interfaces:**
- Produces:
  - `public struct EffectDefinition: Equatable { public let value: UInt8; public let title: String; public let hasColor: Bool; public let hasBrightness: Bool; public let hasSpeed: Bool; public let hasDirection: Bool }`
  - `public enum EffectCatalog { public static let offValue: UInt8 = 0x80; public static let all: [EffectDefinition]; public static func definition(for value: UInt8) -> EffectDefinition? }`

**Exact table (`EffectCatalog.all` order and flags; title is the UI label):**

| value | title | hasColor | hasBrightness | hasSpeed | hasDirection |
|---|---|---|---|---|---|
| 0x01 | Static | true | true | false | false |
| 0x02 | Keystroke light up | true | true | true | false |
| 0x03 | Keystroke dim | true | true | true | false |
| 0x04 | Sparkle | true | true | true | false |
| 0x05 | Rain | true | true | true | false |
| 0x06 | Random colours | false | true | true | false |
| 0x07 | Breathing | true | true | true | false |
| 0x08 | Spectrum cycle | false | true | true | false |
| 0x09 | Ring gradient | true | true | true | false |
| 0x0A | Vertical gradient | true | true | true | true |
| 0x0B | Horizontal gradient | true | true | true | true |
| 0x0C | Around edges | true | true | true | false |
| 0x0D | Keystroke horizontal lines | true | true | true | false |
| 0x0E | Keystroke tilted lines | true | true | true | false |
| 0x0F | Keystroke ripples | true | true | true | false |
| 0x10 | Sequence | true | true | true | true |
| 0x11 | Wave line | true | true | true | false |
| 0x12 | Tilted lines | true | true | true | false |
| 0x13 | Back and forth | true | true | true | true |
| 0x80 | Off | false | false | false | false |

- [ ] **Step 1: Write the failing test**

```swift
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter EffectCatalogTests`
Expected: compile failure (`EffectCatalog` not found).

- [ ] **Step 3: Implement `EffectCatalog`** with the exact 20-entry table above; `definition(for:)` returns the first match or `nil`.

- [ ] **Step 4: Run the test to verify it passes**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter EffectCatalogTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/K10BatteryCore/EffectCatalog.swift app/Tests/K10BatteryCoreTests/EffectCatalogTests.swift
git commit -m "feat(core): K10 HFD effect catalog with capabilities"
```

---

### Task 3: `K10Layout`

**Files:**
- Create: `app/Sources/K10BatteryCore/K10Layout.swift`
- Test: `app/Tests/K10BatteryCoreTests/K10LayoutTests.swift`

**Interfaces:**
- Produces:
  - `public struct KeyDefinition: Equatable { public let index: Int; public let label: String; public let ledSlot: Int? }`
  - `public enum K10Layout { public static let rows = 6; public static let columns = 22; public static let slotCount = 144; public static let grid: [[Int?]]; public static let keys: [KeyDefinition]; public static func ledSlot(forKey index: Int) -> Int?; public static func gridPosition(forKey index: Int) -> (row: Int, column: Int)? }`

**Data (from OpenRGB MR !1447 `k10_keychron`; use verbatim):**

`grid` (6 rows × 22 columns; `nil` = blank cell):

```swift
[
    [0, 6, 9, 15, 20, 25, 30, 36, 41, 46, 51, 57, 63, nil, nil, 74, 78, 83, nil, nil, nil, nil],
    [1, 7, 10, 16, 21, 26, 31, 37, 42, 47, 52, 58, 64, 69, nil, 75, 79, 84, 87, 92, 96, 101],
    [2, nil, 11, 17, 22, 27, 32, 38, 43, 48, 53, 59, 65, 70, 73, 76, 80, 85, 88, 93, 97, 102],
    [3, nil, 12, 18, 23, 28, 33, 39, 44, 49, 54, 60, 66, 71, nil, nil, nil, nil, 89, 94, 98, nil],
    [4, nil, 13, 19, 24, 29, 34, 40, 45, 50, 55, 61, 67, nil, nil, nil, 81, nil, 90, 95, 99, 103],
    [5, 8, 14, nil, nil, nil, 35, nil, nil, nil, 56, 62, 68, 72, nil, 77, 82, 86, 91, nil, 100, nil],
]
```

LED slot per key index 0…103 (`ledSlot`; index 62 is `nil` — uncontrollable right-Windows key):

```swift
[
    1, 19, 37, 55, 73, 91, 2, 20, 92, 3, 21, 38, 56, 74, 93, 4, 22, 39, 57, 75,
    5, 23, 40, 58, 76, 6, 24, 41, 59, 77, 7, 25, 42, 60, 78, 94, 8, 26, 43, 61,
    79, 9, 27, 44, 62, 80, 10, 28, 45, 63, 81, 11, 29, 46, 64, 82, 95, 12, 30, 47,
    65, 83, 0, 13, 31, 48, 66, 84, 96, 103, 49, 85, 98, 67, 112, 116, 119, 99, 113, 117,
    120, 101, 100, 115, 118, 121, 102, 32, 50, 68, 86, 104, 33, 51, 69, 87, 34, 52, 70, 88,
    105, 122, 123, 106,
]
```
(`ledSlot(forKey: 62)` must be `nil`; every other entry is the number at that index above.)

Key labels for index 0…103:

```swift
[
    "Esc", "~", "Tab", "Caps", "LShift", "LCtrl", "F1", "1", "Win", "F2", "2", "Q", "A", "Z",
    "LAlt", "F3", "3", "W", "S", "X", "F4", "4", "E", "D", "C", "F5", "5", "R", "F", "V",
    "F6", "6", "T", "G", "B", "Space", "F7", "7", "Y", "H", "N", "F8", "8", "U", "J", "M",
    "F9", "9", "I", "K", ",", "F10", "0", "O", "L", ".", "RAlt", "F11", "-", "P", ";", "/",
    "RWin", "F12", "=", "[", "'", "RShift", "Fn", "Bksp", "]", "Enter", "RCtrl", "\\", "PrtSc",
    "Ins", "Del", "←", "Mute", "Home", "End", "↑", "↓", "Light", "PgUp", "PgDn", "→", "Num",
    "N7", "N4", "N1", "N0", "N/", "N8", "N5", "N2", "N*", "N9", "N6", "N3", "N.", "N-", "N+", "NEnt",
]
```

- [ ] **Step 1: Write the failing test**

```swift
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter K10LayoutTests`
Expected: compile failure (`K10Layout` not found).

- [ ] **Step 3: Implement `K10Layout`** using the exact tables above. `keys` is built by zipping the label list with the LED slot list (index 62 forced to `nil`); `gridPosition(forKey:)` scans `grid`.

- [ ] **Step 4: Run the test to verify it passes**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter K10LayoutTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/K10BatteryCore/K10Layout.swift app/Tests/K10BatteryCoreTests/K10LayoutTests.swift
git commit -m "feat(core): K10 key layout and LED slot mapping"
```

---

### Task 4: Theme model, starters, JSON store

**Files:**
- Create: `app/Sources/K10BatteryCore/LightingTheme.swift`
- Create: `app/Sources/K10BatteryCore/ThemeStore.swift`
- Test: `app/Tests/K10BatteryCoreTests/LightingThemeTests.swift`
- Test: `app/Tests/K10BatteryCoreTests/ThemeStoreTests.swift`

**Interfaces:**
- Produces:
  - `public enum ThemeModeKind: String, Codable, CaseIterable { case solid, perKey, effect; public var title: String }` (`"Solid"`, `"Per-key"`, `"Effect"`)
  - `public struct SolidConfig: Codable, Equatable { public var color: RGBColor; public var brightness: UInt8; public init(color: RGBColor = .black, brightness: UInt8 = 15) }`
  - `public struct PerKeyConfig: Codable, Equatable { public var colors: [RGBColor]; public var brightness: UInt8; public static let slotCount = 144; public init(colors: [RGBColor] = [], brightness: UInt8 = 15) }` — normalises `colors` to exactly 144 slots (pad `.black`, truncate) in `init` and in `init(from decoder:)`.
  - `public struct BuiltInEffect: Codable, Equatable { public var value: UInt8; public var color: RGBColor?; public var brightness: UInt8; public var speed: UInt8; public var direction: UInt8; public init(value: UInt8 = 0x01, color: RGBColor? = nil, brightness: UInt8 = 15, speed: UInt8 = 0, direction: UInt8 = 0) }`
  - `public struct LightingTheme: Codable, Equatable, Identifiable { public var id: UUID; public var name: String; public var activeMode: ThemeModeKind; public var solid: SolidConfig; public var perKey: PerKeyConfig; public var effect: BuiltInEffect; public init(id: UUID = UUID(), name: String, activeMode: ThemeModeKind = .solid, solid: SolidConfig = SolidConfig(), perKey: PerKeyConfig = PerKeyConfig(), effect: BuiltInEffect = BuiltInEffect()) }`
  - `public struct ThemeLibrary: Codable, Equatable { public var themes: [LightingTheme]; public var selectedID: UUID?; public var selected: LightingTheme?; public static func starters() -> ThemeLibrary }`
  - `public struct ThemeStore { public let directory: URL; public var fileURL: URL; public init(directory: URL); public static func defaultDirectory() -> URL; public func load() -> ThemeLibrary; public func save(_ library: ThemeLibrary) throws }`

**Starters (exact):** `Yellow` (solid `#FFC800`, brightness 15, active `.solid`), `Warm White` (solid `#FFE9C4`, brightness 12, active `.solid`), `Ocean` (effect `0x0B`, colour `#1E90FF`, brightness 15, speed 8, direction 0, active `.effect`), `Sunset` (effect `0x07`, colour `#FF6B35`, brightness 15, speed 6, direction 0, active `.effect`), `Off` (effect `0x80`, colour nil, brightness 15, speed 0, direction 0, active `.effect`). `selectedID` = Yellow's id. Per-key colours default to 144 × black; per-key starters are not seeded.

**Store:** `fileURL = directory.appendingPathComponent("themes.json")`; `defaultDirectory()` = `FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!.appendingPathComponent("K10Battery", isDirectory: true)`; `load()` returns `ThemeLibrary.starters()` on missing file or decode failure; `save` creates the directory with intermediate directories and writes pretty-printed JSON atomically.

- [ ] **Step 1: Write the failing tests**

```swift
// LightingThemeTests.swift
import XCTest
@testable import K10BatteryCore

final class LightingThemeTests: XCTestCase {
    func testStarterThemes() {
        let library = ThemeLibrary.starters()
        XCTAssertEqual(library.themes.map(\.name), ["Yellow", "Warm White", "Ocean", "Sunset", "Off"])
        XCTAssertEqual(library.selected?.name, "Yellow")
        XCTAssertEqual(library.selected?.solid.color, RGBColor(r: 0xFF, g: 0xC8, b: 0x00))
        XCTAssertEqual(library.selected?.solid.brightness, 15)
        XCTAssertEqual(library.themes.first { $0.name == "Ocean" }?.effect.value, 0x0B)
        XCTAssertEqual(library.themes.first { $0.name == "Sunset" }?.effect.value, 0x07)
        XCTAssertEqual(library.themes.first { $0.name == "Off" }?.effect.value, 0x80)
        for theme in library.themes {
            XCTAssertEqual(theme.perKey.colors.count, 144)
            XCTAssertEqual(theme.perKey.colors, [RGBColor](repeating: .black, count: 144))
        }
    }

    func testPerKeyConfigNormalisesColourCount() {
        let two = PerKeyConfig(colors: [RGBColor(r: 1, g: 2, b: 3), RGBColor(r: 4, g: 5, b: 6)], brightness: 15)
        XCTAssertEqual(two.colors.count, 144)
        XCTAssertEqual(two.colors[0].r, 1)
        XCTAssertEqual(two.colors[1].g, 5)
        XCTAssertEqual(two.colors[2], .black)
        let many = PerKeyConfig(colors: [RGBColor](repeating: .white, count: 200), brightness: 15)
        XCTAssertEqual(many.colors.count, 144)
    }

    func testThemeCodableRoundTripKeepsAllThreeConfigs() throws {
        let theme = LightingTheme(
            name: "Studio",
            activeMode: .effect,
            solid: SolidConfig(color: .yellow, brightness: 9),
            perKey: PerKeyConfig(colors: [RGBColor](repeating: .white, count: 144), brightness: 7),
            effect: BuiltInEffect(value: 0x07, color: RGBColor(r: 1, g: 2, b: 3), brightness: 12, speed: 5, direction: 1)
        )
        let decoded = try JSONDecoder().decode(LightingTheme.self, from: JSONEncoder().encode(theme))
        XCTAssertEqual(decoded, theme)
        XCTAssertEqual(decoded.solid.brightness, 9)
        XCTAssertEqual(decoded.perKey.brightness, 7)
        XCTAssertEqual(decoded.effect.speed, 5)
    }

    func testDecodingShortPerKeyColoursPadsTo144() throws {
        let json = #"{"id":"0B0F7A2E-0000-4000-8000-000000000001","name":"Short","activeMode":"perKey","solid":{"color":{"r":0,"g":0,"b":0},"brightness":15},"perKey":{"colors":[{"r":255,"g":0,"b":0}],"brightness":15},"effect":{"value":1,"brightness":15,"speed":0,"direction":0}}"#
        let theme = try JSONDecoder().decode(LightingTheme.self, from: Data(json.utf8))
        XCTAssertEqual(theme.perKey.colors.count, 144)
        XCTAssertEqual(theme.perKey.colors[0].r, 255)
        XCTAssertEqual(theme.perKey.colors[143], .black)
        XCTAssertNil(theme.effect.color)
    }

    func testModeKindTitlesAndCases() {
        XCTAssertEqual(ThemeModeKind.allCases, [.solid, .perKey, .effect])
        XCTAssertEqual(ThemeModeKind.solid.title, "Solid")
        XCTAssertEqual(ThemeModeKind.perKey.title, "Per-key")
        XCTAssertEqual(ThemeModeKind.effect.title, "Effect")
    }
}
```

```swift
// ThemeStoreTests.swift
import XCTest
@testable import K10BatteryCore

final class ThemeStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("K10ThemeStoreTests-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    func testMissingFileLoadsStarters() {
        let library = ThemeStore(directory: directory).load()
        XCTAssertEqual(library.themes.map(\.name), ["Yellow", "Warm White", "Ocean", "Sunset", "Off"])
        XCTAssertEqual(library.selected?.name, "Yellow")
    }

    func testSaveThenLoadRoundTrips() throws {
        let store = ThemeStore(directory: directory)
        var library = ThemeLibrary.starters()
        let mine = LightingTheme(name: "Mine", activeMode: .perKey, perKey: PerKeyConfig(colors: ThemeGenerators.filled(RGBColor(r: 10, g: 20, b: 30)), brightness: 5))
        library.themes.append(mine)
        library.selectedID = mine.id
        try store.save(library)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL.path))
        XCTAssertEqual(store.load(), library)
    }

    func testCorruptFileFallsBackToStarters() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = ThemeStore(directory: directory)
        try Data("not json".utf8).write(to: store.fileURL)
        XCTAssertEqual(store.load().themes.map(\.name), ["Yellow", "Warm White", "Ocean", "Sunset", "Off"])
    }

    func testSaveCreatesNestedDirectory() throws {
        let nested = directory.appendingPathComponent("a/b")
        let store = ThemeStore(directory: nested)
        try store.save(ThemeLibrary.starters())
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL.path))
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter "LightingThemeTests|ThemeStoreTests"`
Expected: compile failure.

- [ ] **Step 3: Implement `LightingTheme.swift` and `ThemeStore.swift`** per the Interfaces block. `PerKeyConfig` needs `init(from decoder:)` calling the normalising initializer after decoding raw values (e.g. decode a private `Raw` struct with `colors: [RGBColor], brightness: UInt8`). `ThemeStore.load()` uses `JSONDecoder`; any throw → `ThemeLibrary.starters()`.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter "LightingThemeTests|ThemeStoreTests"`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/K10BatteryCore/LightingTheme.swift app/Sources/K10BatteryCore/ThemeStore.swift app/Tests/K10BatteryCoreTests/LightingThemeTests.swift app/Tests/K10BatteryCoreTests/ThemeStoreTests.swift
git commit -m "feat(core): lighting theme model, starters and JSON theme store"
```

---

### Task 5: `ThemeGenerators`

**Files:**
- Create: `app/Sources/K10BatteryCore/ThemeGenerators.swift`
- Test: `app/Tests/K10BatteryCoreTests/ThemeGeneratorsTests.swift`

**Interfaces:**
- Produces:
  - `public enum ThemeGenerators {`
    - `public static func filled(_ color: RGBColor) -> [RGBColor]` — 144 × colour
    - `public static func gradient(from: RGBColor, to: RGBColor, horizontal: Bool) -> [RGBColor]` — per controllable key at `gridPosition`: `t = column/21` (horizontal) or `row/5` (vertical); linear channel interpolation `from + (to - from) * t` rounded to nearest; unmapped slots `.black`
    - `public static func randomized(palette: [RGBColor], seed: UInt64) -> [RGBColor]` — deterministic SplitMix64; each controllable key's slot gets `palette[Int(next() % UInt64(palette.count))]`; empty palette → all black; unmapped slots black
    - `public static func painted(_ colors: [RGBColor], keyIndex: Int, color: RGBColor) -> [RGBColor]` — returns a 144-slot copy (normalising short arrays) with the key's slot set when `K10Layout.ledSlot(forKey:)` is non-nil; unknown/uncontrollable key returns the normalised array unchanged
    - `public static func clampedBrightness(_ value: Int) -> UInt8` (`0…15`), `public static func clampedSpeed(_ value: Int) -> UInt8` (`0…15`), `public static func clampedDirection(_ value: Int) -> UInt8` (`0…3`)
  - `}`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import K10BatteryCore

final class ThemeGeneratorsTests: XCTestCase {
    func testFilledAndPainted() {
        XCTAssertEqual(ThemeGenerators.filled(.yellow), [RGBColor](repeating: .yellow, count: 144))
        var colors = ThemeGenerators.filled(.black)
        colors = ThemeGenerators.painted(colors, keyIndex: 0, color: RGBColor(r: 0xFF, g: 0, b: 0))
        XCTAssertEqual(colors.count, 144)
        XCTAssertEqual(colors[1], RGBColor(r: 0xFF, g: 0, b: 0))   // Esc -> slot 1
        XCTAssertEqual(colors[0], .black)
        // Right-Windows key (62) is uncontrollable: unchanged.
        let before = colors
        XCTAssertEqual(ThemeGenerators.painted(colors, keyIndex: 62, color: .white), before)
        // Unknown key index ignored; short arrays are padded to 144.
        XCTAssertEqual(ThemeGenerators.painted(colors, keyIndex: 999, color: .white), before)
        let padded = ThemeGenerators.painted([RGBColor](repeating: .black, count: 3), keyIndex: 0, color: .white)
        XCTAssertEqual(padded.count, 144)
        XCTAssertEqual(padded[1], .white)
        XCTAssertEqual(padded[143], .black)
    }

    func testGradientHorizontalAndVertical() {
        let red = RGBColor(r: 255, g: 0, b: 0)
        let blue = RGBColor(r: 0, g: 0, b: 255)
        let horizontal = ThemeGenerators.gradient(from: red, to: blue, horizontal: true)
        XCTAssertEqual(horizontal.count, 144)
        XCTAssertEqual(horizontal[1], red)                              // Esc: row 0, col 0 -> slot 1
        XCTAssertEqual(horizontal[K10Layout.ledSlot(forKey: 101)!], blue) // Num -: row 1, col 21 -> slot 122
        let vertical = ThemeGenerators.gradient(from: red, to: blue, horizontal: false)
        XCTAssertEqual(vertical[1], red)                                // Esc: row 0 -> slot 1
        XCTAssertEqual(vertical[K10Layout.ledSlot(forKey: 5)!], blue)   // LCtrl: row 5 -> slot 91
        XCTAssertEqual(ThemeGenerators.gradient(from: red, to: red, horizontal: true), [RGBColor](repeating: red, count: 144))
    }

    func testRandomisedIsDeterministicAndPaletteBounded() {
        let palette = [RGBColor(r: 1, g: 0, b: 0), RGBColor(r: 0, g: 1, b: 0), RGBColor(r: 0, g: 0, b: 1)]
        let a = ThemeGenerators.randomized(palette: palette, seed: 42)
        XCTAssertEqual(a.count, 144)
        XCTAssertEqual(a, ThemeGenerators.randomized(palette: palette, seed: 42))
        XCTAssertNotEqual(a, ThemeGenerators.randomized(palette: palette, seed: 43))
        for slot in 0..<144 where a[slot] != .black {
            XCTAssertTrue(palette.contains(a[slot]))
        }
        XCTAssertEqual(ThemeGenerators.randomized(palette: [], seed: 1), [RGBColor](repeating: .black, count: 144))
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter ThemeGeneratorsTests`
Expected: compile failure.

- [ ] **Step 3: Implement `ThemeGenerators`** per the Interfaces block. Notes: interpolate channels as `Double(from) + (Double(to) - Double(from)) * t`, round with `.rounded()`; gradient covers only controllable keys (all other slots stay black). For `randomized`, use a SplitMix64 stream starting at `seed`; iterate key indexes `0..<K10Layout.keys.count` in order and skip keys whose `ledSlot` is nil.

- [ ] **Step 4: Run the test to verify it passes**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter ThemeGeneratorsTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/K10BatteryCore/ThemeGenerators.swift app/Tests/K10BatteryCoreTests/ThemeGeneratorsTests.swift
git commit -m "feat(core): per-key theme generators (fill, gradient, randomise, clamp)"
```

---

### Task 6: `HFDProtocol` packet builder

**Files:**
- Create: `app/Sources/K10BatteryCore/HFDProtocol.swift`
- Test: `app/Tests/K10BatteryCoreTests/HFDProtocolTests.swift`

**Interfaces:**
- Produces:
  - `public enum HFDProtocol {`
    - `public static let packetLength = 64`
    - `public static let commandCustomizationOn: UInt8 = 0x18`, `commandCustomizationOff: UInt8 = 0x19`, `commandStartEffectPage: UInt8 = 0x13`, `commandEndCommunication: UInt8 = 0x02`, `commandStartEffect: UInt8 = 0xF0`, `effectPacketCount: UInt8 = 0x12`, `effectPageLength = 16`, `effectSlotCount = 20`, `checkLow: UInt8 = 0xAA`, `checkHigh: UInt8 = 0x55`
    - `public static let ackPacketIndices: Set<Int> = [0, 1, 20]`
    - `public static func packets(for theme: LightingTheme) -> [[UInt8]]` — exactly 22 packets of 64 bytes
  - `}`

**Packet list (indices):** 0 customisation (`[0x04, activeMode == .perKey ? 0x18 : 0x19]`); 1 start effect page (`[0x04, 0x13]` with byte 8 = `0x12`); 2…6 five effect-page packets (20 slots × 16 bytes, ordered by `EffectCatalog.all`); 7…9 three all-zero packets; 10…18 nine colour-block packets (144 × 4-byte `0x80 RR GG BB`, block *n* carries slots `16n … 16n+15`); 19 selected-mode packet (first 16 bytes = selected page); 20 end `[0x04, 0x02]`; 21 start `[0x04, 0xF0]`. All packets zero-filled beyond the stated bytes.

**Page builder for a slot** (16 bytes at the slot offset): `[0] = value`; `[1..3] = RGB` only when the definition `hasColor`; `[8] = 0`; `[9] = hasBrightness ? brightness : 0`; `[10] = hasSpeed ? speed : 0`; `[11] = hasDirection ? direction : 0`; `[14] = 0xAA`; `[15] = 0x55`. Default pages for non-active slots: value, colour zero, brightness `hasBrightness ? 0x0F : 0`, speed 0, direction 0, check bytes.

**Active slot / selected page per mode:**
- `.solid`: slot `0x01` gets `theme.solid.color` and `clampedBrightness(theme.solid.brightness)`; selected page = that slot page.
- `.perKey`: no slot configured; selected page = the Off slot page (`0x80`) with byte 9 = `clampedBrightness(theme.perKey.brightness)` and check bytes (other bytes zero).
- `.effect`: definition = `EffectCatalog.definition(for: theme.effect.value) ?? definition(for: 0x80)` (unknown → Off); its slot page gets colour `theme.effect.color ?? .black` when `hasColor`, `clampedBrightness(brightness)`, `clampedSpeed(speed)`, `clampedDirection(direction)` per capabilities; selected page = that slot page.
- **Colour blocks source:** `.perKey` → `theme.perKey.colors`; `.solid` → 144 × `theme.solid.color`; `.effect` → 144 × (`definition.hasColor ? (theme.effect.color ?? .black) : .black`).

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import K10BatteryCore

final class HFDProtocolTests: XCTestCase {
    private func testTheme(name: String, mode: ThemeModeKind = .effect, effect: BuiltInEffect) -> LightingTheme {
        LightingTheme(name: name, activeMode: mode, effect: effect)
    }

    func testStaticYellowGoldenSequence() {
        let yellow = RGBColor(r: 0xFF, g: 0xC8, b: 0x00)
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
        colors = ThemeGenerators.painted(colors, keyIndex: 0, color: RGBColor(r: 0xFF, g: 0, b: 0))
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
        let effect = BuiltInEffect(value: 0x07, color: RGBColor(r: 0xFF, g: 0x6B, b: 0x35), brightness: 12, speed: 5, direction: 0)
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
        XCTAssertEqual(page[43], 3)

        let unknown = testTheme(name: "Unknown", effect: BuiltInEffect(value: 0xFE, color: .white, brightness: 15, speed: 0, direction: 0))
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter HFDProtocolTests`
Expected: compile failure.

- [ ] **Step 3: Implement `HFDProtocol`** per the Interfaces and rules above. Use `ThemeGenerators.clamped*` for clamping; a private helper builds a page from `(definition, color, brightness, speed, direction)`; build slot pages as present/zero-filled 64-byte packets from the 20 slot pages.

- [ ] **Step 4: Run the test to verify it passes**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter HFDProtocolTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/K10BatteryCore/HFDProtocol.swift app/Tests/K10BatteryCoreTests/HFDProtocolTests.swift
git commit -m "feat(core): HFD lighting packet builder with golden sequences"
```

---

### Task 7: `HFDSession`, refactor probe writer, CLI hardware gate

**Files:**
- Create: `app/Sources/K10Battery/HFDSession.swift`
- Modify: `app/Sources/K10Battery/HFDProbe.swift` (replace `writeStaticColor` internals with `HFDProtocol` + `HFDSession`; add `writeEffect()` and `writeTestKey()`)
- Modify: `app/Sources/K10Battery/main.swift` (add `--hfd-effect`, `--hfd-test-key`; `--hfd-yellow` calls refactored function)
- Verify: build + hardware gate with the user

**Interfaces:**
- Produces:
  - `enum HFDWriteError: Error, Equatable { case deviceUnavailable; case writeFailed(packet: Int, code: Int32); case busy; var message: String }`
  - `enum HFDSession { static func openKeyboard() -> (manager: IOHIDManager, device: IOHIDDevice)?; static func send(packets: [[UInt8]], to device: IOHIDDevice, pacingMicroseconds: UInt32 = 12_000, readAcks: Bool = true, log: ((String) -> Void)? = nil) -> Result<Void, HFDWriteError> }`

**Behaviour:** `openKeyboard()` reproduces the existing probe device selection (IOHIDManager match VID `0x05AC`/PID `0x024F`; select transport `USB`, usage page `1`, usage `6`, max feature report ≥ 64; return the manager too so it stays alive). `send` sends each packet as a 64-byte feature report ID 0 (`IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0, packet64, 64)`); on a non-success code returns `.failure(.writeFailed(packet: index, code: result))`; sleeps `pacingMicroseconds` after each; when `readAcks` is true and `HFDProtocol.ackPacketIndices.contains(index)`, does a `GetReport(feature, 0, 64)` and logs the non-zero bytes via `log`.

**CLI modes:** `--hfd-yellow` → Yellow solid theme (`RGBColor(r: 0xFF, g: 0xC8, b: 0)`, brightness 15); `--hfd-effect` → theme with `activeMode: .effect`, `BuiltInEffect(value: 0x07, color: RGBColor(r: 0xFF, g: 0x6B, b: 0x35), brightness: 15, speed: 6, direction: 0)`; `--hfd-test-key` → theme with `activeMode: .perKey`, `PerKeyConfig(colors: ThemeGenerators.painted(ThemeGenerators.filled(.yellow), keyIndex: 0, color: RGBColor(r: 0xFF, g: 0, b: 0)), brightness: 15)` (Esc red, rest yellow). Each opens the keyboard, sends `HFDProtocol.packets(for:)`, logs result to `/tmp/k10-hfd-probe.log`.

- [ ] **Step 1: Implement `HFDSession.swift`** and refactor `HFDProbe.swift` + `main.swift` as above (delete the old hand-built packet code in `HFDProbe.writeStaticColor`).

- [ ] **Step 2: Build and install**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --package-path app && ./app/build.sh --install`
Expected: build OK, installed.

- [ ] **Step 3: Hardware gate — run the three CLI tests with the user watching the keyboard (cable mode, USB)**

Run each, wait ~4 s, then read `/tmp/k10-hfd-probe.log`:
- `open -n -a "/Applications/K10 Battery.app" --args --hfd-yellow` → expect log `done`; keyboard yellow.
- `open -n -a "/Applications/K10 Battery.app" --args --hfd-effect` → expect `done`; keyboard shows a breathing orange effect.
- `open -n -a "/Applications/K10 Battery.app" --args --hfd-test-key` → expect `done`; **Esc red, all other keys yellow**.

Ask the user to confirm each visually. If per-key mode is rejected or the wrong keys light: stop, fix `K10Layout` (Task 3 data) or report to the user before continuing with UI tasks. Do not proceed to Tasks 8+ until the gate passes.

- [ ] **Step 4: Commit**

```bash
git add app/Sources/K10Battery/HFDSession.swift app/Sources/K10Battery/HFDProbe.swift app/Sources/K10Battery/main.swift
git commit -m "feat(app): HFD session writer; CLI probes for effect and per-key custom"
```

---

### Task 8: `USBKeyboardMonitor` and `LightingWriter`

**Files:**
- Create: `app/Sources/K10Battery/USBKeyboardMonitor.swift`
- Create: `app/Sources/K10Battery/LightingWriter.swift`

**Interfaces:**
- Produces:
  - `final class USBKeyboardMonitor { private(set) var isPresent: Bool; var onChange: ((Bool) -> Void)?; func start() }`
  - `final class LightingWriter { private(set) var isBusy: Bool; func apply(_ theme: LightingTheme, completion: @escaping (Result<Void, HFDWriteError>) -> Void) }`

**Behaviour:**
- `USBKeyboardMonitor`: IOHIDManager matching VID `0x05AC` / PID `0x024F`, scheduled on the main run loop, device matching and removal callbacks, plus an initial `IOHIDManagerCopyDevices` pass. `recompute()` counts devices with transport `USB`, product `Keychron K10`, primary usage page `1`, primary usage `6`, max feature report ≥ 64; `isPresent` is `count > 0`; when the value changes call `onChange` on the main thread.
- `LightingWriter`: `apply` rejects when `isBusy` (`.busy` completion); sets `isBusy = true`, snapshots `HFDProtocol.packets(for: theme)` immediately, runs on a private queue: `HFDSession.openKeyboard()` → `HFDSession.send(packets:to:)`; when no device → `.failure(.deviceUnavailable)`; on main thread sets `isBusy = false` and calls completion. Keep the opened manager alive until the send returns.

- [ ] **Step 1: Implement both files** per the Interfaces block. (No unit-test target exists for the app module; correctness of packet content is covered by `HFDProtocolTests`.)

- [ ] **Step 2: Build**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --package-path app`
Expected: build succeeds.

- [ ] **Step 3: Commit**

```bash
git add app/Sources/K10Battery/USBKeyboardMonitor.swift app/Sources/K10Battery/LightingWriter.swift
git commit -m "feat(app): USB HFD presence monitor and lighting writer"
```

---

### Task 9: `LightingStudioModel`

**Files:**
- Create: `app/Sources/K10Battery/LightingStudioModel.swift`

**Interfaces:**
- Produces: `final class LightingStudioModel: ObservableObject {`
  - `enum ApplyResult: Equatable { case applied; case failed(String) }`
  - `@Published private(set) var library: ThemeLibrary`, `@Published private(set) var usbReady: Bool`, `@Published private(set) var isApplying: Bool`, `@Published private(set) var lastResult: ApplyResult?`, `@Published var brushColor: RGBColor`, `@Published var palette: [RGBColor]`, `@Published var gradientStart: RGBColor`, `@Published var gradientEnd: RGBColor`, `@Published var horizontalGradient: Bool`, `@Published var erasing: Bool`
  - `init(store: ThemeStore = ThemeStore(directory: ThemeStore.defaultDirectory()), writer: LightingWriter = LightingWriter(), monitor: USBKeyboardMonitor = USBKeyboardMonitor())`
  - `func start()`, `var selectedTheme: LightingTheme?`, `func selectTheme(_ id: UUID)`, `func updateSelected(_ mutate: (inout LightingTheme) -> Void)`, `func addTheme()`, `func duplicateSelected()`, `func deleteSelected()`, `func paint(keyIndex: Int)`, `func fillAll()`, `func applyGradient()`, `func randomise()`, `func resetPerKey()`, `func applySelected()`
  - `}`

**Behaviour:**
- `init` loads `library = store.load()`; starts `monitor.onChange = { [weak self] ready in self?.usbReady = ready }`; `start()` calls `monitor.start()`.
- `selectTheme` updates `library.selectedID` and saves. `updateSelected` finds the selected theme by id, applies `mutate` to a copy, replaces it, saves via `store.save` (ignore/print save errors; editing must never crash).
- `addTheme()` appends `LightingTheme(name: "New Theme")`, selects it, saves. `duplicateSelected()` appends a copy with a new UUID and name + " Copy", selects it, saves. `deleteSelected()` removes the selected theme (if one remains; select the first) and saves.
- Painting helpers operate on `selectedTheme.perKey`: `paint(keyIndex:)` → `ThemeGenerators.painted(colors, keyIndex: keyIndex, color: erasing ? .black : brushColor)`; `fillAll()` → `ThemeGenerators.filled(brushColor)`; `applyGradient()` → `ThemeGenerators.gradient(from: gradientStart, to: gradientEnd, horizontal: horizontalGradient)`; `randomise()` → `ThemeGenerators.randomized(palette: palette, seed: UInt64.random(in: 0...UInt64.max))`; `resetPerKey()` → `ThemeGenerators.filled(.black)`. Each writes through `updateSelected`.
- Default palette: `[.yellow, RGBColor(hex: "#FF6B35")!, RGBColor(hex: "#FF3B30")!, RGBColor(hex: "#FF2D92")!, RGBColor(hex: "#AF52DE")!, RGBColor(hex: "#1E90FF")!, RGBColor(hex: "#32D0D0")!, RGBColor(hex: "#34C759")!, .white, RGBColor(hex: "#FFE9C4")!]`; defaults: `brushColor = .yellow`, `gradientStart = .yellow`, `gradientEnd = RGBColor(hex: "#FF6B35")!`, `horizontalGradient = true`, `erasing = false`.
- `applySelected()`: guard `!isApplying`, `usbReady`, let theme = selectedTheme; if any guard fails, return without changing state (the UI disables Apply when not ready). Set `isApplying = true`, `lastResult = nil`; call `writer.apply(theme) { [weak self] result in ... }`; on completion (main thread) set `isApplying = false`, `lastResult = success ? .applied : .failed(message)`. The `theme` passed is a value snapshot taken before the async write.
- `deleteSelected()`: guard `library.themes.count > 1` (the UI also disables Delete for the last theme); remove the selected theme, select the first remaining theme, save.

- [ ] **Step 1: Implement `LightingStudioModel.swift`** per the Interfaces block. All model mutations happen on the main thread; the theme passed to `writer.apply` is a value copy (snapshot).

- [ ] **Step 2: Build**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --package-path app`
Expected: build succeeds.

- [ ] **Step 3: Commit**

```bash
git add app/Sources/K10Battery/LightingStudioModel.swift
git commit -m "feat(app): lighting studio model (themes, editing, apply state)"
```

---

### Task 10: Studio views and window controller

**Files:**
- Create: `app/Sources/K10Battery/LightingStudioView.swift`
- Create: `app/Sources/K10Battery/LightingStudioWindowController.swift`

**Interfaces:**
- Produces:
  - `struct LightingStudioView: View { @ObservedObject var model: LightingStudioModel }`
  - `final class LightingStudioWindowController: NSWindowController { init(model: LightingStudioModel); func present() }` — `NSHostingController(rootView: LightingStudioView(model: model))`, title `"K10 Lighting Studio"`, content size ~`940 × 640`, `.titled/.closable/.miniaturizable/.resizable`, `isReleasedWhenClosed = false`, `present()` does `showWindow(nil)`, `makeKeyAndOrderFront(nil)`, `NSApp.activate()` (same pattern as `SettingsWindowController`).

**Required UI (all state through `model`; every edit calls `model.updateSelected` via the model methods):**

- Top-level: horizontal split — **sidebar** (fixed ~220 pt) and **detail** column.
- Sidebar: title "Themes"; scrollable list of themes showing a small colour swatch (solid colour, gradient strip from per-key colours, or the effect colour) + name; selected row highlighted; click calls `model.selectTheme(id)`. Bottom buttons: **New**, **Duplicate**, **Delete** (delete disabled when ≤ 1 theme).
- Detail column:
  - Toolbar row: `TextField` for the theme name (binding to `selectedTheme.name` via `updateSelected`), and `Picker` with `.segmented` style for `activeMode` (`ThemeModeKind.allCases`, titles).
  - **Solid editor** (`activeMode == .solid`): `ColorPicker` bound to `solid.color` (convert via `NSColor` sRGB → `RGBColor`), hex `TextField` (apply on submit when `RGBColor(hex:)` is valid), brightness `Slider`/`Stepper` 0…15 bound to `solid.brightness`.
  - **Per-key editor** (`activeMode == .perKey`): `KeyboardMapView` (below) + tool strip: `ColorPicker`/hex bound to `model.brushColor`, palette swatches (click sets `brushColor`), Brush/Erase toggle (`model.erasing`), buttons **Fill**, **Gradient** (with `gradientStart`/`gradientEnd` colour wells + horizontal/vertical toggle → `model.applyGradient()`), **Randomise** (`model.randomise()`), **Reset** (`model.resetPerKey()`), brightness slider bound to `perKey.brightness`.
  - **Effect editor** (`activeMode == .effect`): `Picker` over `EffectCatalog.all` titles bound to `effect.value`; conditional controls using `EffectCatalog.definition(for:)`: colour well when `hasColor`; brightness slider 0…15 when `hasBrightness`; speed slider 0…15 when `hasSpeed`; direction picker (labels "Left → Right" 0, "Right → Left" 1, "Down → Up" 2, "Up → Down" 3) when `hasDirection`.
  - **Bottom bar**: USB badge — `model.usbReady ? "USB cable ready" : "Bluetooth — plug in USB-C in Cable mode to apply"`; **Apply** button (disabled when `!model.usbReady || model.isApplying`; shows `ProgressView` while applying; action `model.applySelected()`); result text from `model.lastResult` (`"Applied ✓"` / error message).

**`KeyboardMapView`** (in the same file or its own file): draws the K10 grid from `K10Layout.grid` using a `GeometryReader`; 6 rows × 22 columns of equal cells minus gaps; each non-nil key index draws a rounded rectangle filled with the key's colour (`model.selectedTheme?.perKey.colors[slot]` when `K10Layout.ledSlot(forKey:)` non-nil; key 62 shown in a neutral disabled style) with the key label (`K10Layout.keys[index].label`) in a small font with contrasting foreground; `onTapGesture`/`DragGesture(minimumDistance: 0)` over the grid maps the touch point to `(row, column)` → key index → `model.paint(keyIndex:)`. Clamp computed indices to the grid bounds; ignore `nil` cells.

- [ ] **Step 1: Implement `LightingStudioView.swift` and `LightingStudioWindowController.swift`** per the description.

- [ ] **Step 2: Build**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --package-path app`
Expected: build succeeds.

- [ ] **Step 3: Commit**

```bash
git add app/Sources/K10Battery/LightingStudioView.swift app/Sources/K10Battery/LightingStudioWindowController.swift
git commit -m "feat(app): lighting studio SwiftUI window and keyboard map"
```

---

### Task 11: Menu and AppDelegate wiring

**Files:**
- Modify: `app/Sources/K10Battery/StatusMenuController.swift` (add `onOpenLightingStudio: () -> Void` initializer parameter, a `Lighting Studio…` item with key equivalent `"l"`, and `@objc private func openLightingStudio()`)
- Modify: `app/Sources/K10Battery/AppDelegate.swift` (add `private let lightingModel = LightingStudioModel()` and `private var lightingWindow: LightingStudioWindowController?`; pass `onOpenLightingStudio: { [weak self] in self?.openLightingStudio() }`; call `lightingModel.start()` in `applicationDidFinishLaunching`; add `private func openLightingStudio()` creating/reusing the window controller and calling `present()`)

**Menu placement:** after the Auto-sleep status line and before "Settings…" — item title `"Lighting Studio…"`, key equivalent `"l"` (⌘L).

- [ ] **Step 1: Wire the menu item and AppDelegate** as described.

- [ ] **Step 2: Build, install, relaunch**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --package-path app && ./app/build.sh --install && pkill -x K10Battery; open "/Applications/K10 Battery.app"`
Expected: app runs; menu shows **Lighting Studio…**.

- [ ] **Step 3: Manual smoke test with the user (cable mode, USB)**

1. Open **Lighting Studio…** from the menu → window opens with 5 starter themes; "Yellow" selected.
2. USB badge shows "USB cable ready"; press **Apply** → keyboard turns yellow; bottom shows "Applied ✓".
3. Switch to Per-key: paint Esc another colour (e.g. red), Apply → Esc colour changes on the keyboard, rest yellow; paint a few keys; Fill / Gradient / Randomise / Reset change the preview; names/edits persist after quitting and relaunching the app.
4. Switch to Effect: choose Breathing, set a colour; Apply → keyboard shows the effect.
5. Unplug the USB cable (or switch to Bluetooth): badge shows the plug-in hint, Apply is disabled; menu-bar battery monitoring still works on Bluetooth; themes can still be edited.
6. Click Apply twice quickly: only one write happens; button disabled while applying; unplugging mid-apply ends in a failure message and the button re-enables (re-apply when reconnected).

- [ ] **Step 4: Commit**

```bash
git add app/Sources/K10Battery/StatusMenuController.swift app/Sources/K10Battery/AppDelegate.swift
git commit -m "feat(app): Lighting Studio menu item and window wiring"
```

---

### Task 12: Docs, full verification, push

**Files:**
- Create: `docs/lighting-studio.md` (HFD protocol reference + studio usage: feature report framing, packet sequence, effect table, K10 layout source & quirks, hardware verification results, what is not supported)
- Modify: `README.md` (Lighting Studio section; menu list; mention cable-mode lighting, Bluetooth limitation)
- Modify: `CHANGELOG.md` (under Unreleased)
- Modify: `docs/architecture.md` (core lighting modules + app lighting layer + HFD wiring)

- [ ] **Step 1: Write/update docs** as above (include the verified hardware results: yellow static, breathing effect, Esc-red per-key test if passed).

- [ ] **Step 2: Run the full test suite and build**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app && ./app/build.sh --install`
Expected: all tests pass; app installed.

- [ ] **Step 3: Re-run the hardware checklist** from the spec's Verification section steps 4–6 (studio on Bluetooth → hint, cable ready → apply, persistence, mode switching keeps all configs, only lighting packets sent).

- [ ] **Step 4: Commit and push**

```bash
git add docs/lighting-studio.md README.md CHANGELOG.md docs/architecture.md
git commit -m "docs: lighting studio protocol reference and usage"
git push origin main
```
