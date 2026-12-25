# Compact theme format + app-layer tests — design

Date: 2026-12-25
Status: Draft for approval (short design, small change)

## Intent & why

`~/Library/Application Support/K10Battery/themes.json` is ~66 KB for five themes,
almost all of it 144 repeated `{ "r": 0, "g": 0, "b": 0 }` colour objects per theme.
The user wants **our own compact JSON encoding** for per-key colour payloads: a
palette plus run-length runs. They also asked to set up **unit tests for the app
target's own classes** (currently only `K10BatteryCore` is tested), because the
Lighting Studio model logic (Apply gating, one-write-at-a-time, persistence) is only
checked manually today. And they confirmed **no backward compatibility** is needed
yet for the old theme file.

## Goals

- `themes.json` stores per-key colours as `palette` + `runs` (format B chosen in
  conversation), roughly 2–4 KB for the current library instead of 66 KB, still
  pretty-printed JSON that is readable and hand-fixable.
- A version marker in the file (`"format": 2`) so older/other files fail cleanly.
- No legacy loader: the old v1 file is treated like any corrupt file (load falls back
  to starter themes; the next save writes the new format).
- `K10BatteryCore` keeps the same in-memory model (`PerKeyConfig.colors` = 144
  `LightingColor`s); the compact form exists only on disk.
- A `K10BatteryTests` test target for the executable target, with fake writer/monitor
  seams in `LightingStudioModel`, covering the app-layer state machine and editing
  persistence headlessly under `swift test`.

## Non-goals

- No v1/legacy decoding or migration.
- No gzip/binary format; no changes to HFD packets, generators, in-memory theme model,
  or studio UI behaviour.
- No per-channel/per-profile themes (answer: not reachable — HFD has no channel
  selector and lighting is one global main-MCU config).
- No `USBKeyboardMonitor` cleanup (user asked to hold it), no tests for
  `AppDelegate`/menu/SwiftUI views/hardware I/O (still manual checks).

## Constraints

- macOS 15+, Swift 6 toolchain, Swift 5 language mode (`Package.swift`).
- Verified on this toolchain (Swift 6.4.4): a `.testTarget` can depend on the
  `K10Battery` executable target and `@testable import K10Battery` works; the top-level
  code in `main.swift` does not execute when tests import it.
- Theme file writes stay atomic via `ThemeStore.save`; missing/corrupt file still loads
  starters without throwing.

## Approaches considered

**Theme encoding**

- A. Compact JSON with hex-string arrays (~8 KB for the current file) — rejected: only
  ~8× and not a domain-specific encoding.
- B. Per-theme **palette + run-length** encoding inside JSON (~2–4 KB) — **chosen**:
  biggest readable win with a simple custom `Codable`; readable and hand-fixable; fits
  the way themes are actually built (fills, black backdrops, palette randomise).
- C. Palette + 144 slot indexes (~3–5 KB) — rejected: weaker than runs on fills/black.
- D. gzip the whole JSON (~1.1 KB) — rejected: opaque binary, not editable, not "our"
  payload format.

**App tests**

- A. `.testTarget("K10BatteryTests", dependencies: ["K10Battery"])` + small protocol
  seams for writer/monitor — **chosen**: tests the real app classes with fakes; no
  product code moves.
- B. Move model logic into `K10BatteryCore` — rejected: drags Combine/app concerns or
  duplicates state; app stays the thin shell.
- C. Keep manual checks only — rejected: user chose to include tests.

## The design

### File format v2

`themes.json` (still `JSONEncoder` `.prettyPrinted` + `.sortedKeys`, atomic write):

```json
{
  "format": 2,
  "selectedID": "…UUID…",
  "themes": [
    {
      "activeMode": "perKey",
      "effect": { … },
      "id": "…UUID…",
      "name": "My theme",
      "perKey": {
        "brightness": 15,
        "colors": {
          "palette": ["FFC800", "000000"],
          "runs": "0:41 1:103"
        }
      },
      "solid": { … }
    }
  ]
}
```

- **`format: 2`** at the top level of `ThemeLibrary`; decode requires exactly `2`.
  Missing/other → decoding error → `ThemeStore.load()` falls back to starters.
- **`LightingColor` JSON** becomes a single `"RRGGBB"` hex string everywhere (solid
  colour, effect colour, palette entries). Decoder reuses `LightingColor(hex:)`
  (lenient: optional `#`, lowercase, trimmed); encoder always writes canonical
  uppercase 6-digit `hex`.
- **`PerKeyConfig.colors`** on disk is `{ "palette": [hex…], "runs": "i:count …" }`:
  - Encoder: palette = distinct colours in first-appearance order over the 144 slots;
    adjacent equal colours merge into one run; tokens are `paletteIndex:count`
    (decimal, single spaces). An all-black theme encodes as
    `"palette": ["000000"], "runs": "0:144"`.
  - Decoder: tokens split on whitespace; each token is `index:count`; count ≥ 1;
    index < palette count; summed counts must equal exactly 144; anything else throws
    `DecodingError.dataCorrupted` (so a malformed/hand-broken file falls back to
    starters like any corrupt file). Unused palette entries are allowed.
  - `PerKeyConfig`'s public in-memory initializer and `colors`/`brightness` API stay
    unchanged; in-memory normalisation to 144 slots remains.
- No legacy array form is accepted. Existing `themes.json` files fail to decode and
  show starters on first launch.
- Expected size: the five-theme library ~2–4 KB pretty-printed (prototype measured
  ~3.9 KB for the current file's content vs 66 KB today).

### App test target and seams

- `Package.swift`: add
  `.testTarget(name: "K10BatteryTests", dependencies: ["K10Battery"])`; tests live in
  `app/Tests/K10BatteryTests/`.
- New seams (tiny protocols in the app target, e.g. `LightingSeams.swift`):
  - `protocol LightingWriting: AnyObject { func apply(_ theme: LightingTheme, completion: @escaping (Result<Void, HFDWriteError>) -> Void) }` — `LightingWriter` conforms.
  - `protocol USBPresenceMonitoring: AnyObject { var onChange: ((Bool) -> Void)? { get set }; func start() }`
    — `USBKeyboardMonitor` conforms.
- `LightingStudioModel` holds `any LightingWriting` / `any USBPresenceMonitoring`, with
  the existing concrete types as default parameters. No behaviour changes.
- Tests use a temp-directory `ThemeStore`, a `FakeLightingWriter` (records themes, holds
  completions so tests can complete/fail in-flight) and a `FakeUSBMonitor` (sets
  presence, fires `onChange`). No USB/IOKit calls, no windows.

### App-layer test cases (`LightingStudioModelTests`)

- USB not ready → Apply does nothing (no writer call, not applying, no result).
- Ready → Apply sends the selected theme; in-flight `isApplying` is true; success sets
  "applied" and clears `isApplying`; failure surfaces the message, clears `isApplying`
  and allows a retry.
- Second Apply while in flight is ignored (writer called once); works again after.
- No selected theme (dangling selection) → Apply does nothing.
- Monitor callback drives `usbReady` (false → true → false via `start()` and toggles).
- Add / duplicate / select / delete persist to the store; delete keeps at least one
  theme and selects another; delete disabled at one theme.
- `updateSelected` persists edits; switching `activeMode` keeps solid, per-key and
  effect configs intact.
- Painting: Esc paints slot 1; key 62 (right Windows) ignored; erase paints black; Fill,
  Gradient, Randomise (palette-bounded), Reset update the 144 colours and persist.
- Corrupt or legacy v1 file → model loads starter themes.

### Core tests (`K10BatteryCoreTests` updates)

- `LightingColor` hex JSON encoding/decoding round-trip and invalid-string rejection.
- Palette + run-length round-trip (all black, fill, multi-run palette order, 144
  exact); JSON shape contains `palette`/`runs`; deterministic output.
- Decode rejections: run sum ≠ 144, zero count, malformed token, palette index out of
  range, non-2/missing `format`, legacy array colours → throws / store loads starters.
- `ThemeStore` save→load round-trip with the v2 file; starter library encodes small
  (sanity bound, e.g. < 10 KB); replace the old short-array decode test.
- Existing model/generator/protocol tests remain green (in-memory API unchanged).

### Docs

Update `docs/lighting-studio.md` (file format section: version marker, hex colours,
palette+runs rules, no v1 compatibility), `docs/architecture.md` (encoding + test
target/seams) and `CHANGELOG.md` (Unreleased).

## What's left to the builder

- Exact token-parse strictness (leading zeros, repeated whitespace) — decoder may split
  on whitespace and accept simple decimal digits.
- Whether to cap palette size on decode (≤ 144) as an extra sanity check.
- Whether the size sanity test uses a fixed byte bound or just the format assertions.
- File names for the seam protocols/tests.
