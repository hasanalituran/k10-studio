# Compact Theme Format & App Tests Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Store `themes.json` in a compact versioned JSON format (hex colours + per-theme palette/run-length per-key payload, no legacy loader) and add a `K10BatteryTests` target covering `LightingStudioModel` with fake writer/monitor seams.

**Architecture:** All encoding changes live in `K10BatteryCore` (`LightingColor` Codable, `PerKeyConfig` packed `colors`, `ThemeLibrary` format marker); `ThemeStore` keeps its atomic save and starters-on-corrupt fallback. In the app target, two tiny protocols (`LightingWriting`, `USBPresenceMonitoring`) let `LightingStudioModel` run headlessly with fakes in a new SwiftPM test target that depends on the `K10Battery` executable.

**Tech Stack:** Swift 6 toolchain (Swift 5 language mode), SwiftPM, XCTest, Foundation (no new dependencies).

**Spec:** `docs/superpowers/specs/2026-12-25-compact-themes-and-app-tests-design.md`

## Global Constraints

- macOS 15+; always run Swift with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
- Theme file: `~/Library/Application Support/K10Battery/themes.json`, pretty-printed + sorted keys, atomic write via `ThemeStore.save`.
- Format v2 only: top-level `"format": 2` required; old v1 files must fail decoding and load starter themes (never crash, never migrate).
- In-memory model unchanged: `PerKeyConfig.colors` stays 144 `LightingColor`s; HFD protocol bytes, generators and UI behaviour unchanged.
- No per-channel themes, no `USBKeyboardMonitor` cleanup (held), no USB/IOKit calls from tests.
- Every task ends with the full test suite green and a commit.
- Full test command: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app`.

## Review Focus

1. Hand-edited `runs` that is malformed (bad token, zero count, non-decimal) or does not total exactly 144 → decode throws; `ThemeStore.load()` returns starters, no crash. (Task 2 tests.)
2. Hand-edited `palette` with duplicate or unused entries → decodes to the right 144 colours; re-encoding rewrites a canonical first-seen palette. (Task 2 tests.)
3. Legacy v1 file (array of RGB objects, no `format`) → load falls back to starters; model shows starter themes. (Task 2 + Task 5 tests.)
4. Non-canonical hex colour strings (`"#ffc800"`, lowercase, padded) decode; invalid hex (`"GGGGGG"`, short) rejects cleanly. (Task 1 tests.)
5. App Apply with USB absent, while a write is already in flight, after a failure, or with a dangling `selectedID` → no duplicate write, failure resets state and allows retry, no selection no-ops. (Task 4 tests.)

---

### Task 1: `LightingColor` hex JSON encoding

**Files:**
- Modify: `app/Sources/K10BatteryCore/LightingColor.swift`
- Test: `app/Tests/K10BatteryCoreTests/LightingColorTests.swift`
- Test fixture: `app/Tests/K10BatteryCoreTests/LightingThemeTests.swift` (`testDecodingShortPerKeyColoursPadsTo144` JSON only — Task 2 removes that test)

**Interfaces:**
- Produces: `LightingColor: Codable` encodes as a single JSON string (`"FFC800"`); `init(from:)` parses via `LightingColor(hex:)` and throws `DecodingError.dataCorruptedError` on invalid input. All later tasks rely on `LightingColor` being a hex string in JSON.

- [ ] **Step 1: Write the failing tests** in `LightingColorTests.swift`

```swift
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
    for raw in ["\"FFF\"", "\"GGGGGG\"", "\"\"", "123", "null"] {
        XCTAssertThrowsError(try JSONDecoder().decode(LightingColor.self, from: Data(raw.utf8)), raw)
    }
}
```

- [ ] **Step 2: Run and watch fail**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter LightingColorTests`
Expected: failures — keyed encoding (`{"b":…}`) differs from `"FFC800"` and decode of a bare string fails.

- [ ] **Step 3: Implement custom Codable** in `LightingColor.swift` (extension on `LightingColor`): `init(from:)` decodes a single `String`, maps through `LightingColor(hex:)`, throws `DecodingError.dataCorruptedError(in: container, debugDescription:)` when `nil`; `encode(to:)` encodes `hex` in a single-value container.

- [ ] **Step 4: Update the old JSON fixture** in `LightingThemeTests.swift` → `testDecodingShortPerKeyColoursPadsTo144`: replace object colours with hex strings (`"solid":{"color":"000000","brightness":15}`, `"perKey":{"colors":["FF0000"],"brightness":15}`). Keep the assertions.

- [ ] **Step 5: Run tests to verify pass**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app`
Expected: all tests pass (the old fixture still decodes a short colour array at this stage).

- [ ] **Step 6: Commit**

```bash
git add app/Sources/K10BatteryCore/LightingColor.swift app/Tests/K10BatteryCoreTests/LightingColorTests.swift app/Tests/K10BatteryCoreTests/LightingThemeTests.swift
git commit -m "feat(core): encode LightingColor as hex string in JSON"
```

---

### Task 2: Per-key palette + run-length encoding and `format: 2`

**Files:**
- Modify: `app/Sources/K10BatteryCore/LightingTheme.swift`
- Test: `app/Tests/K10BatteryCoreTests/LightingThemeTests.swift`
- Test: `app/Tests/K10BatteryCoreTests/ThemeStoreTests.swift`

**Interfaces:**
- Produces:
  - `PerKeyConfig` JSON: `"colors": {"palette": ["FFC800", …], "runs": "0:41 1:103"}` plus `"brightness"`. Decoder rejects any payload whose runs do not cover exactly 144 slots with positive counts and valid palette indices (throws; never truncates/pads decoded runs).
  - `ThemeLibrary.formatVersion = 2` (public `static let`), encoded as `"format": 2`; `init(from:)` throws unless `format == 2`; `selectedID` stays optional.
- Consumes: Task 1's hex-string `LightingColor` Codable.

- [ ] **Step 1: Write the failing tests** in `LightingThemeTests.swift`

Replace `testDecodingShortPerKeyColoursPadsTo144` with:

```swift
func testPackedPerKeyEncodingShapeAndRoundTrip() throws {
    let yellowRun = [LightingColor](repeating: .yellow, count: 41)
    let blackRun = [LightingColor](repeating: .black, count: 103)
    let config = PerKeyConfig(colors: yellowRun + blackRun, brightness: 12)
    let data = try JSONEncoder().encode(config)
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual(object["brightness"] as? Int, 12)
    let packed = try XCTUnwrap(object["colors"] as? [String: Any])
    XCTAssertEqual(packed["palette"] as? [String], ["FFC800", "000000"])
    XCTAssertEqual(packed["runs"] as? String, "0:41 1:103")
    XCTAssertEqual(try JSONDecoder().decode(PerKeyConfig.self, from: data), config)
}

func testPackedRunsUseFirstSeenPaletteAndMergeAdjacent() throws {
    var colors: [LightingColor] = []
    colors += [LightingColor](repeating: .yellow, count: 2)
    colors += [LightingColor](repeating: .white, count: 3)
    colors += [LightingColor](repeating: .yellow, count: 4)
    colors += [LightingColor](repeating: .black, count: 135)
    let config = PerKeyConfig(colors: colors, brightness: 15)
    let data = try JSONEncoder().encode(config)
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let packed = try XCTUnwrap(object["colors"] as? [String: Any])
    XCTAssertEqual(packed["palette"] as? [String], ["FFC800", "FFFFFF", "000000"])
    XCTAssertEqual(packed["runs"] as? String, "0:2 1:3 0:4 2:135")
    XCTAssertEqual(try JSONDecoder().decode(PerKeyConfig.self, from: data), config)
}

func testAllBlackPerKeyIsOneRun() throws {
    let config = PerKeyConfig(colors: [], brightness: 15)
    let data = try JSONEncoder().encode(config)
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let packed = try XCTUnwrap(object["colors"] as? [String: Any])
    XCTAssertEqual(packed["palette"] as? [String], ["000000"])
    XCTAssertEqual(packed["runs"] as? String, "0:144")
}

func testPackedRunsRejectInvalidPayloads() {
    let valid = #"{"brightness":15,"colors":{"palette":["FFC800","000000"],"runs":"0:41 1:103"}}"#
    XCTAssertNoThrow(try JSONDecoder().decode(PerKeyConfig.self, from: Data(valid.utf8)))
    let whitespace = #"{"brightness":15,"colors":{"palette":["FFC800","000000"],"runs":" 0:41   1:103 "}}"#
    XCTAssertNoThrow(try JSONDecoder().decode(PerKeyConfig.self, from: Data(whitespace.utf8)))
    let bad = [
        #"{"brightness":15,"colors":{"palette":["FFC800","000000"],"runs":"0:41 1:102"}}"#, // 143
        #"{"brightness":15,"colors":{"palette":["FFC800","000000"],"runs":"0:41 1:104"}}"#, // 145
        #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"0:0 0:144"}}"#,          // zero count
        #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"0:144 0:0"}}"#,          // zero count
        #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":""}}"#,                   // empty
        #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"0:144 x"}}"#,            // bad token
        #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"-1:144"}}"#,             // negative
        #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"1:144"}}"#,              // index out of range
        #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"0"}}"#,                  // no count
        #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"0:1:2"}}"#,              // extra part
        #"{"brightness":15,"colors":{"palette":[],"runs":"0:144"}}"#,                       // empty palette
        #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"+0:144"}}"#,              // sign
    ]
    for payload in bad {
        XCTAssertThrowsError(try JSONDecoder().decode(PerKeyConfig.self, from: Data(payload.utf8)), payload)
    }
}

func testPackedRunsAllowDuplicatesAndUnusedPaletteThenCanonicalise() throws {
    let duplicate = #"{"brightness":15,"colors":{"palette":["FFC800","FFC800","000000"],"runs":"0:2 2:142"}}"#
    let config = try JSONDecoder().decode(PerKeyConfig.self, from: Data(duplicate.utf8))
    XCTAssertEqual(config.colors[0], .yellow)
    XCTAssertEqual(config.colors[2], .black)
    let data = try JSONEncoder().encode(config)
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let packed = try XCTUnwrap(object["colors"] as? [String: Any])
    XCTAssertEqual(packed["palette"] as? [String], ["FFC800", "000000"])
    XCTAssertEqual(packed["runs"] as? String, "0:2 1:142")

    let unused = #"{"brightness":15,"colors":{"palette":["FFC800","000000","FFFFFF"],"runs":"0:144"}}"#
    let allYellow = try JSONDecoder().decode(PerKeyConfig.self, from: Data(unused.utf8))
    XCTAssertEqual(allYellow.colors, [LightingColor](repeating: .yellow, count: 144))
}

func testThemeLibraryFormatMarkerAndSize() throws {
    let library = ThemeLibrary.starters()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(library)
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual(object["format"] as? Int, 2)
    XCTAssertEqual(ThemeLibrary.formatVersion, 2)
    XCTAssertLessThan(data.count, 8_000)
    XCTAssertEqual(try JSONDecoder().decode(ThemeLibrary.self, from: data), library)
}

func testThemeLibraryRejectsMissingOrUnsupportedFormat() {
    for payload in [#"{"themes":[]}"#, #"{"format":1,"themes":[]}"#, #"{"format":3,"themes":[]}"#] {
        XCTAssertThrowsError(try JSONDecoder().decode(ThemeLibrary.self, from: Data(payload.utf8)), payload)
    }
}

func testLegacyV1ColourArraysAreRejected() {
    let legacy = #"{"format":2,"selectedID":null,"themes":[{"id":"0B0F7A2E-0000-4000-8000-000000000001","name":"Old","activeMode":"solid","solid":{"color":"000000","brightness":15},"perKey":{"colors":[{"r":255,"g":0,"b":0}],"brightness":15},"effect":{"value":1,"brightness":15,"speed":0,"direction":0}}]}"#
    XCTAssertThrowsError(try JSONDecoder().decode(ThemeLibrary.self, from: Data(legacy.utf8)))
}
```

Also add to `ThemeStoreTests.swift`:

```swift
func testSavedStarterFileIsCompactV2() throws {
    let store = ThemeStore(directory: directory)
    try store.save(ThemeLibrary.starters())
    let data = try Data(contentsOf: store.fileURL)
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual(object["format"] as? Int, 2)
    XCTAssertLessThan(data.count, 8_000)
}

func testLegacyV1FileFallsBackToStarters() throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let store = ThemeStore(directory: directory)
    let legacy = #"{"themes":[{"id":"0B0F7A2E-0000-4000-8000-000000000001","name":"Old","activeMode":"solid","solid":{"color":"000000","brightness":15},"perKey":{"colors":["FF0000"],"brightness":15},"effect":{"value":1,"brightness":15,"speed":0,"direction":0}}]}"#
    try Data(legacy.utf8).write(to: store.fileURL)
    let library = store.load()
    XCTAssertEqual(library.themes.map(\.name), ["Yellow", "Warm White", "Ocean", "Sunset", "Off"])
    XCTAssertEqual(library.selected?.name, "Yellow")
}
```

- [ ] **Step 2: Run and watch fail**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter LightingThemeTests`
Expected: failures on the packed shape tests, missing `format` handling and `formatVersion`.

- [ ] **Step 3: Implement the v2 encoding** in `LightingTheme.swift`

- `PerKeyConfig`: private nested `struct PackedColors: Codable { var palette: [LightingColor]; var runs: String }`.
  - `encode(to:)`: build palette in first-appearance order, collapse adjacent equal colours into one run, emit `"<paletteIndex>:<count>"` tokens joined by a single space; encode `PackedColors` under `.colors` and `brightness` under `.brightness`.
  - `init(from:)`: decode `PackedColors` and `brightness`; unpack runs by splitting on whitespace; each token split on `":"` (keeping empty parts) must have exactly two parts, each non-empty ASCII decimal digits (no sign); `count >= 1`; `index < palette.count`; total count must equal 144; otherwise throw `DecodingError.dataCorruptedError(forKey: .colors, in: container, debugDescription:)`. Build the 144 colours and `self.init(colors:brightness:)`.
  - Unused palette entries and duplicate palette colours are allowed; encoding re-canonicalises.
- `ThemeLibrary`: add `public static let formatVersion = 2`; custom `CodingKeys` (`format`, `themes`, `selectedID`) with `init(from:)` requiring `format == formatVersion` (throw `DecodingError.dataCorruptedError(forKey: .format, …)` otherwise), decoding `themes` and `decodeIfPresent(UUID.self, forKey: .selectedID)`; `encode(to:)` writes `formatVersion`, `themes`, `encodeIfPresent(selectedID)`. Keep the existing memberwise init and `selected`/`starters()`.

- [ ] **Step 4: Run tests to verify pass**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app`
Expected: all tests pass, including the new `ThemeStore` tests and existing round-trip tests.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/K10BatteryCore/LightingTheme.swift app/Tests/K10BatteryCoreTests/LightingThemeTests.swift app/Tests/K10BatteryCoreTests/ThemeStoreTests.swift
git commit -m "feat(core): compact palette+run-length theme format v2"
```

---

### Task 3: `K10BatteryTests` target, model seams, smoke test

**Files:**
- Modify: `app/Package.swift`
- Create: `app/Sources/K10Battery/LightingSeams.swift`
- Modify: `app/Sources/K10Battery/LightingStudioModel.swift`
- Create: `app/Tests/K10BatteryTests/TestSupport.swift`
- Create: `app/Tests/K10BatteryTests/LightingStudioModelTests.swift`

**Interfaces:**
- Produces:
  - `protocol LightingWriting: AnyObject { func apply(_ theme: LightingTheme, completion: @escaping (Result<Void, HFDWriteError>) -> Void) }`
  - `protocol USBPresenceMonitoring: AnyObject { var onChange: ((Bool) -> Void)? { get set }; func start() }`
  - `LightingWriter: LightingWriting`, `USBKeyboardMonitor: USBPresenceMonitoring`
  - `LightingStudioModel.init(store: ThemeStore = …, writer: any LightingWriting = LightingWriter(), monitor: any USBPresenceMonitoring = USBKeyboardMonitor())`
  - Test helpers `FakeLightingWriter`, `FakeUSBMonitor`, `StudioTestHarness` (in target `K10BatteryTests`, `@testable import K10Battery`).
- Consumes: `ThemeStore(directory:)`, `ThemeLibrary.starters()`, `LightingTheme`, `K10Layout` from `K10BatteryCore`.

- [ ] **Step 1: Write the failing test** — create `app/Tests/K10BatteryTests/TestSupport.swift`:

```swift
import Foundation
import K10BatteryCore
@testable import K10Battery

final class FakeLightingWriter: LightingWriting {
    private(set) var themes: [LightingTheme] = []
    private var completions: [(Result<Void, HFDWriteError>) -> Void] = []

    var applyCount: Int { themes.count }
    var lastTheme: LightingTheme? { themes.last }

    func apply(_ theme: LightingTheme, completion: @escaping (Result<Void, HFDWriteError>) -> Void) {
        themes.append(theme)
        completions.append(completion)
    }

    func completeLast(with result: Result<Void, HFDWriteError>) {
        completions[completions.count - 1](result)
    }
}

final class FakeUSBMonitor: USBPresenceMonitoring {
    var onChange: ((Bool) -> Void)?
    var isPresent: Bool

    init(isPresent: Bool = false) {
        self.isPresent = isPresent
    }

    func start() {
        onChange?(isPresent)
    }

    func setPresent(_ present: Bool) {
        isPresent = present
        onChange?(present)
    }
}

final class StudioTestHarness {
    let directory: URL
    let store: ThemeStore
    let writer = FakeLightingWriter()
    let monitor = FakeUSBMonitor()

    init() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("K10BatteryTests-\(UUID().uuidString)", isDirectory: true)
        store = ThemeStore(directory: directory)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    func makeModel(usbPresent: Bool = false, seed: ThemeLibrary? = nil) throws -> LightingStudioModel {
        if let seed { try store.save(seed) }
        monitor.isPresent = usbPresent
        let model = LightingStudioModel(store: store, writer: writer, monitor: monitor)
        model.start()
        return model
    }

    func savedLibrary() -> ThemeLibrary {
        store.load()
    }
}
```

and `LightingStudioModelTests.swift`:

```swift
import XCTest
import K10BatteryCore
@testable import K10Battery

final class LightingStudioModelTests: XCTestCase {
    func testModelLoadsStartersWithFakes() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        XCTAssertEqual(model.library.themes.map(\.name), ["Yellow", "Warm White", "Ocean", "Sunset", "Off"])
        XCTAssertEqual(model.selectedTheme?.name, "Yellow")
        XCTAssertFalse(model.usbReady)
    }
}
```

- [ ] **Step 2: Run and watch fail**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter LightingStudioModelTests`
Expected: compile failure — no `K10BatteryTests` target/`no such module 'K10Battery'` (and `LightingStudioModel` does not accept the fakes yet).

- [ ] **Step 3: Implement the target and seams**

- `Package.swift`: add after `K10BatteryCoreTests`:
  ```swift
  .testTarget(
      name: "K10BatteryTests",
      dependencies: ["K10Battery"]
  ),
  ```
- Create `LightingSeams.swift` with the two protocols (imports `K10BatteryCore`) and `extension LightingWriter: LightingWriting {}` / `extension USBKeyboardMonitor: USBPresenceMonitoring {}`.
- In `LightingStudioModel.swift`: change stored properties to `private let writer: any LightingWriting` and `private let monitor: any USBPresenceMonitoring`; change the `init` parameters to `writer: any LightingWriting = LightingWriter(), monitor: any USBPresenceMonitoring = USBKeyboardMonitor()`. No other changes.

- [ ] **Step 4: Run tests to verify pass**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter LightingStudioModelTests`
Expected: `Executed 1 test, with 0 failures`.

- [ ] **Step 5: Run full suite**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app`
Expected: core tests plus the new app test pass.

- [ ] **Step 6: Commit**

```bash
git add app/Package.swift app/Sources/K10Battery/LightingSeams.swift app/Sources/K10Battery/LightingStudioModel.swift app/Tests/K10BatteryTests/TestSupport.swift app/Tests/K10BatteryTests/LightingStudioModelTests.swift
git commit -m "test(app): add K10BatteryTests target and model seams"
```

---

### Task 4: Apply-state model tests

**Files:**
- Test: `app/Tests/K10BatteryTests/LightingStudioModelTests.swift` (append tests)
- No production changes expected — these characterise existing behaviour through the seams.

**Interfaces:**
- Consumes: Task 3's `StudioTestHarness`, `fakeLightingWriter`, `FakeUSBMonitor`, `LightingStudioModel.applySelected()`; `HFDWriteError.deviceUnavailable.message`.

- [ ] **Step 1: Add the tests** to `LightingStudioModelTests.swift`

```swift
func testApplyDoesNothingWhenUSBNotPresent() throws {
    let harness = StudioTestHarness()
    let model = try harness.makeModel(usbPresent: false)
    model.applySelected()
    XCTAssertEqual(harness.writer.applyCount, 0)
    XCTAssertFalse(model.isApplying)
    XCTAssertNil(model.lastResult)
}

func testApplySendsSelectedThemeAndReportsSuccess() throws {
    let harness = StudioTestHarness()
    let model = try harness.makeModel(usbPresent: true)
    XCTAssertTrue(model.usbReady)
    model.applySelected()
    XCTAssertTrue(model.isApplying)
    XCTAssertEqual(harness.writer.applyCount, 1)
    XCTAssertEqual(harness.writer.lastTheme?.id, model.selectedTheme?.id)
    XCTAssertEqual(harness.writer.lastTheme?.name, "Yellow")
    harness.writer.completeLast(with: .success(()))
    XCTAssertFalse(model.isApplying)
    XCTAssertEqual(model.lastResult, .applied)
}

func testApplyIgnoredWhileInFlightThenWorksAgain() throws {
    let harness = StudioTestHarness()
    let model = try harness.makeModel(usbPresent: true)
    model.applySelected()
    model.applySelected()
    XCTAssertEqual(harness.writer.applyCount, 1)
    XCTAssertTrue(model.isApplying)
    harness.writer.completeLast(with: .success(()))
    XCTAssertFalse(model.isApplying)
    model.applySelected()
    XCTAssertEqual(harness.writer.applyCount, 2)
    XCTAssertTrue(model.isApplying)
}

func testApplyFailureSurfacesMessageResetsAndAllowsRetry() throws {
    let harness = StudioTestHarness()
    let model = try harness.makeModel(usbPresent: true)
    model.applySelected()
    harness.writer.completeLast(with: .failure(.deviceUnavailable))
    XCTAssertFalse(model.isApplying)
    XCTAssertEqual(model.lastResult, .failed(HFDWriteError.deviceUnavailable.message))
    model.applySelected()
    XCTAssertEqual(harness.writer.applyCount, 2)
    XCTAssertTrue(model.isApplying)
    XCTAssertNil(model.lastResult)
    harness.writer.completeLast(with: .success(()))
    XCTAssertEqual(model.lastResult, .applied)
}

func testApplyDoesNothingWithoutSelection() throws {
    let harness = StudioTestHarness()
    var library = ThemeLibrary.starters()
    library.selectedID = UUID()
    let model = try harness.makeModel(usbPresent: true, seed: library)
    XCTAssertNil(model.selectedTheme)
    model.applySelected()
    XCTAssertEqual(harness.writer.applyCount, 0)
    XCTAssertFalse(model.isApplying)
    XCTAssertNil(model.lastResult)
}

func testMonitorDrivesUSBReady() throws {
    let harness = StudioTestHarness()
    let model = try harness.makeModel(usbPresent: false)
    XCTAssertFalse(model.usbReady)
    harness.monitor.setPresent(true)
    XCTAssertTrue(model.usbReady)
    harness.monitor.setPresent(false)
    XCTAssertFalse(model.usbReady)
}
```

- [ ] **Step 2: Run tests and verify pass**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter LightingStudioModelTests`
Expected: all 7 tests in `LightingStudioModelTests` pass (existing model already implements these guards; if any assertion fails, stop and report — do not change the model silently).

- [ ] **Step 3: Commit**

```bash
git add app/Tests/K10BatteryTests/LightingStudioModelTests.swift
git commit -m "test(app): cover LightingStudioModel apply state"
```

---

### Task 5: Library editing, persistence and fallback model tests

**Files:**
- Create: `app/Tests/K10BatteryTests/LightingStudioModelEditingTests.swift`
- No production changes expected.

**Interfaces:**
- Consumes: Task 3's `StudioTestHarness`; model methods `addTheme()`, `duplicateSelected()`, `selectTheme(_:)`, `deleteSelected()`, `updateSelected(_:)`, `paint(keyIndex:)`, `fillAll()`, `applyGradient()`, `randomise()`, `resetPerKey()`; `K10Layout.ledSlot(forKey:)`.

- [ ] **Step 1: Write the tests** (`@testable import K10Battery`, `import K10BatteryCore`, `import XCTest`)

```swift
final class LightingStudioModelEditingTests: XCTestCase {
    func testAddThemePersistsAndSelectsIt() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        model.addTheme()
        XCTAssertEqual(model.library.themes.count, 6)
        XCTAssertEqual(model.selectedTheme?.name, "New Theme")
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testDuplicateSelectedCopiesWithNewIDAndPersists() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        let original = try XCTUnwrap(model.selectedTheme)
        model.duplicateSelected()
        XCTAssertEqual(model.library.themes.count, 6)
        XCTAssertEqual(model.selectedTheme?.name, "Yellow Copy")
        XCTAssertNotEqual(model.selectedTheme?.id, original.id)
        XCTAssertEqual(model.selectedTheme?.solid, original.solid)
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testSelectThemePersistsSelection() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        let ocean = try XCTUnwrap(model.library.themes.first { $0.name == "Ocean" })
        model.selectTheme(ocean.id)
        XCTAssertEqual(model.selectedTheme?.name, "Ocean")
        XCTAssertEqual(harness.savedLibrary().selectedID, ocean.id)
    }

    func testDeleteSelectedRemovesThemeSelectsAnotherAndKeepsOne() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        model.deleteSelected()
        XCTAssertEqual(model.library.themes.count, 4)
        XCTAssertEqual(model.selectedTheme?.name, "Warm White")
        XCTAssertFalse(model.library.themes.contains { $0.name == "Yellow" })
        XCTAssertEqual(harness.savedLibrary(), model.library)
        model.deleteSelected()
        model.deleteSelected()
        model.deleteSelected()
        XCTAssertEqual(model.library.themes.count, 1)
        let last = model.selectedTheme
        model.deleteSelected()
        XCTAssertEqual(model.library.themes.count, 1)
        XCTAssertEqual(model.selectedTheme, last)
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testUpdateSelectedPersistsEdits() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        model.updateSelected {
            $0.name = "Renamed"
            $0.solid.brightness = 9
            $0.solid.color = LightingColor(r: 1, g: 2, b: 3)
        }
        XCTAssertEqual(model.selectedTheme?.name, "Renamed")
        XCTAssertEqual(model.selectedTheme?.solid.brightness, 9)
        XCTAssertEqual(model.selectedTheme?.solid.color, LightingColor(r: 1, g: 2, b: 3))
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testModeSwitchKeepsAllThreeConfigs() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        model.updateSelected {
            $0.solid = SolidConfig(color: LightingColor(r: 255, g: 0, b: 0), brightness: 9)
            $0.perKey.brightness = 7
            $0.effect = BuiltInEffect(value: 0x0B, color: .white, brightness: 12, speed: 5, direction: 2)
            $0.activeMode = .perKey
        }
        model.updateSelected { $0.activeMode = .effect }
        model.updateSelected { $0.activeMode = .solid }
        XCTAssertEqual(model.selectedTheme?.activeMode, .solid)
        XCTAssertEqual(model.selectedTheme?.solid, SolidConfig(color: LightingColor(r: 255, g: 0, b: 0), brightness: 9))
        XCTAssertEqual(model.selectedTheme?.perKey.brightness, 7)
        XCTAssertEqual(model.selectedTheme?.effect, BuiltInEffect(value: 0x0B, color: .white, brightness: 12, speed: 5, direction: 2))
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testPaintAndEraseUpdateSlotsAndPersist() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        model.brushColor = LightingColor(r: 255, g: 0, b: 0)
        model.paint(keyIndex: 0)
        XCTAssertEqual(model.selectedTheme?.perKey.colors[1], LightingColor(r: 255, g: 0, b: 0))
        XCTAssertEqual(model.selectedTheme?.perKey.colors[0], .black)
        let before = model.selectedTheme?.perKey.colors
        model.paint(keyIndex: 62)
        XCTAssertEqual(model.selectedTheme?.perKey.colors, before)
        model.erasing = true
        model.paint(keyIndex: 0)
        XCTAssertEqual(model.selectedTheme?.perKey.colors[1], .black)
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testFillGradientRandomiseAndReset() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        let red = LightingColor(r: 255, g: 0, b: 0)
        let blue = LightingColor(r: 0, g: 0, b: 255)

        model.brushColor = red
        model.fillAll()
        XCTAssertEqual(model.selectedTheme?.perKey.colors, [LightingColor](repeating: red, count: 144))

        model.gradientStart = red
        model.gradientEnd = blue
        model.horizontalGradient = true
        model.applyGradient()
        let horizontal = try XCTUnwrap(model.selectedTheme?.perKey.colors)
        XCTAssertEqual(horizontal[1], red)
        XCTAssertEqual(horizontal[K10Layout.ledSlot(forKey: 101)!], blue)

        model.horizontalGradient = false
        model.applyGradient()
        let vertical = try XCTUnwrap(model.selectedTheme?.perKey.colors)
        XCTAssertEqual(vertical[1], red)
        XCTAssertEqual(vertical[K10Layout.ledSlot(forKey: 5)!], blue)

        model.randomise()
        let randomised = try XCTUnwrap(model.selectedTheme?.perKey.colors)
        XCTAssertEqual(randomised.count, 144)
        for color in randomised {
            XCTAssertTrue(color == .black || model.palette.contains(color))
        }

        model.resetPerKey()
        XCTAssertEqual(model.selectedTheme?.perKey.colors, [LightingColor](repeating: .black, count: 144))
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testCorruptOrLegacyFileLoadsStarters() throws {
        let expected = ["Yellow", "Warm White", "Ocean", "Sunset", "Off"]

        let corrupt = StudioTestHarness()
        try FileManager.default.createDirectory(at: corrupt.directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: corrupt.store.fileURL)
        XCTAssertEqual(try corrupt.makeModel().library.themes.map(\.name), expected)

        let legacy = StudioTestHarness()
        try FileManager.default.createDirectory(at: legacy.directory, withIntermediateDirectories: true)
        try Data(#"{"themes":[{"id":"0B0F7A2E-0000-4000-8000-000000000001","name":"Old","activeMode":"solid","solid":{"color":"000000","brightness":15},"perKey":{"colors":["FF0000"],"brightness":15},"effect":{"value":1,"brightness":15,"speed":0,"direction":0}}]}"#.utf8)
            .write(to: legacy.store.fileURL)
        XCTAssertEqual(try legacy.makeModel().library.themes.map(\.name), expected)
    }
}
```

- [ ] **Step 2: Run tests and verify pass**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter LightingStudioModelEditingTests`
Expected: all 9 tests pass (existing model behaviour; if any assertion fails, stop and report instead of editing production code silently).

- [ ] **Step 3: Run full suite and commit**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app`
Expected: all core + app tests pass.

```bash
git add app/Tests/K10BatteryTests/LightingStudioModelEditingTests.swift
git commit -m "test(app): cover model library editing and persistence"
```

---

### Task 6: Docs, full verification, review and push

**Files:**
- Modify: `docs/lighting-studio.md`
- Modify: `docs/architecture.md`
- Modify: `CHANGELOG.md`

- [ ] **Step 1: Update docs**

- `docs/lighting-studio.md`: replace the auto-save sentence with a **Theme file format** section: path, `"format": 2` required (no v1 loading; old/missing/corrupt file → starters), `LightingColor` as `RRGGBB` hex string, per-key `colors` as `{ "palette": ["FFC800", "000000"], "runs": "0:41 1:103" }` with palette = first-seen order, adjacent equal colours merged, runs must cover exactly 144 slots with positive counts and valid palette indices, decoder errors → starters; in-memory model stays 144 `LightingColor`s. Adjust "Per-key colours are stored as the canonical 144-slot array" to say in memory / canonical 144 slots, packed on disk.
- `docs/architecture.md`: `LightingColor.swift` (hex-string JSON), `LightingTheme.swift` (v2 `PerKeyConfig` palette+run-length encoding, `ThemeLibrary.formatVersion = 2`), `ThemeStore.swift` (format marker, atomic v2 save), app table add `LightingSeams.swift`; add a short note on the `K10BatteryTests` app test target and fakes.
- `CHANGELOG.md` under `[Unreleased]`: note compact theme format v2 (palette+run-length, hex colours, no v1 compat) and the `K10BatteryTests` app test target with model seams.

- [ ] **Step 2: Full tests and app build/install**

Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --package-path app && ./app/build.sh --install`
Expected: all tests pass; `installed /Applications/K10 Battery.app`.

- [ ] **Step 3: Relaunch and manual smoke with the user**

Relaunch: `pkill -x K10Battery; open "/Applications/K10 Battery.app"`. Ask the user to open Lighting Studio, confirm starters load (old v1 file showed starters), edit/paint a theme, Apply to keyboard (keyboard lit), quit and relaunch to confirm edits persist. Then inspect `~/Library/Application Support/K10Battery/themes.json`: has `"format" : 2`, per-key `palette`/`runs`, file well under 8 KB (old was ~66 KB), and no 144-colour object arrays.

- [ ] **Step 4: Commit docs**

```bash
git add docs/lighting-studio.md docs/architecture.md CHANGELOG.md
git commit -m "docs: compact theme format v2 and app test target"
```

- [ ] **Step 5: Fresh subagent review, fix and push**

Dispatch a fresh subagent review of the branch since `c031233` (plus the design and plan docs) using the requesting-code-review prompt; run each Critical/Important fix through a failing test first; re-run the full suite and commit. Then `git push origin main`.
