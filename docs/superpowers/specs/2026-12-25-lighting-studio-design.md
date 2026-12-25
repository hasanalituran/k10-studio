# K10 Lighting Studio — design

Date: 2026-12-25
Status: Draft for approval (design doc)

## Intent & why

The K10 app started as a Bluetooth battery monitor. We have since proven we can also
**write the keyboard's lighting over USB cable mode** using the Keychron HFD feature-report
protocol (Static colour verified live: the keyboard turned yellow). The next step is to make
the app a fun, easy place to build **themes** (colour schemes) for the K10 and push them to
the keyboard when it is plugged in via USB-C.

The keyboard is normally used on **Bluetooth**; lighting is only reachable in **cable
mode**. So the studio is primarily a **design studio**: you craft and save themes while on
Bluetooth, and push them whenever the keyboard is in cable mode. Time-based theme switching
was considered and **explicitly dropped for now**. Lighting over Bluetooth remains a
separate research question (the BT module has no lighting channel today; the main MCU's
built-in light button path will be investigated later).

## Goals (v1)

- One app: the existing K10 Battery app gains a **Lighting Studio** window; battery
  monitoring keeps working unchanged when the keyboard is on Bluetooth.
- Theme library: create, duplicate, rename, delete themes; starter themes seeded on first
  run; everything saved locally as JSON and restored on launch.
- Theme modes:
  - **Solid colour** — Static HFD mode with a chosen RGB colour + brightness.
  - **Per-key custom** — paint the 104-key K10 layout (Custom HFD mode with 9 × 64-byte
    colour blocks), with tools that make it easy and fun: colour picker, palette, fill,
    2-colour gradient (horizontal/vertical), randomise from palette, erase/reset key.
  - **Built-in effect** — the 18 HFD special effects + Off, with the capabilities the
    protocol exposes: brightness, speed, direction (for the modes that support it) and a
    mode-specific colour (for the modes that support it).
- Apply: one button writes the selected theme to the keyboard over USB HFD; shows
  connection state ("USB cable ready" vs "Plug in USB-C cable in Cable mode to apply").
- Hardware-verified the first time: static colour (already proven via the CLI probe),
  built-in effect, and per-key custom mode with the K10 keymap.

## Non-goals / anti-goals (v1)

- No time-based themes/scheduling (dropped for now).
- No lighting control over Bluetooth; no attempt to reach the main MCU over the BT module.
- No reading the current lighting configuration from the keyboard — the HFD read protocol
  is not decoded; the app's saved themes are the source of truth for what it pushed.
- No macros, keymap remapping, game mode, or firmware flashing.
- No battery reads in cable mode (the battery reader remains Bluetooth-only; the menu shows
  "not connected" while cabled, as today).
- Not a general multi-keyboard app: Keychron K10 only (VID `0x05AC`, PID `0x024F`,
  product `Keychron K10`, USB HFD interface `usagePage 1 / usage 6`, feature report 0,
  64-byte reports).

## Constraints & facts from research

- **HFD protocol (USB cable mode only):** feature report ID 0, 64-byte bare packets
  starting with header `0x04` + command byte (macOS IOKit: `IOHIDDeviceSetReport/GetReport`
  with report ID 0 and a 64-byte buffer; the OpenRGB 65-byte "report id + 64" form is not
  what IOKit wants here). Commands: `0x02` end communication, `0x04`? (not used), `0x13`
  write LED special-effect area (byte 8 = `0x12` packets), `0x18` customisation on,
  `0x19` customisation off, `0xF0` start effect. Write sequence (OpenRGB
  `KeychronKeyboardController::SetMode`): customisation on/off → ack read; start effect
  page → ack read; 5 × 64-byte effect-page packets (20 slots × 16 bytes, check bytes
  `AA 55` at +14/+15); 3 empty packets; 9 × 64-byte colour blocks (144 × `0x80 RR GG BB`);
  selected-mode page (16 bytes); `0x02` → ack read; `0xF0`. All packets accepted live; the
  keyboard turned yellow with Static `FF C8 00`, brightness `0x0F`.
- **Effect slots** (OpenRGB order, value → name → capabilities):
  `0x01` Static (colour, brightness), `0x02` Keystroke light up, `0x03` Keystroke dim,
  `0x04` Sparkle, `0x05` Rain, `0x07` Breathing, `0x09` Ring gradient, `0x0A` Vertical
  gradient (direction U/D), `0x0B` Horizontal gradient / rainbow wave (direction L/R),
  `0x0C` Around edges, `0x0D` Keystroke horizontal lines, `0x0E` Keystroke tilted lines,
  `0x0F` Keystroke ripples, `0x10` Sequence (direction L/R), `0x11` Wave line, `0x12` Tilted
  lines, `0x13` Back and forth (direction L/R) — all the above except `0x06`/`0x08` also
  have a mode-specific colour; `0x06` Random colours (brightness, speed, no colour),
  `0x08` Spectrum cycle (brightness, speed, no colour), `0x80` Off (nothing). Modes with
  brightness use `0x00…0x0F`; speed `0x00…0x0F`; direction L→R `0x00`, R→L `0x01`,
  D→U `0x02`, U→D `0x03`. Colour-capable pages put RGB in bytes 1..3 and `0x00` in byte 8
  (not random); brightness byte 9, speed byte 10, direction byte 11. OpenRGB's defaults:
  brightness max `0x0F`, speed min `0x00`, direction `0x00`.
- **Custom per-key mode** mirrors OpenRGB with active mode `Custom`: customisation **on**
  (`0x18`), the 144 colour slots filled from the layout mapping, and the selected-mode page
  taken from the Off slot (`0x80`) with Custom's brightness (OpenRGB comment: "Custom and
  off share the same mode value"). **This path is not yet hardware-verified on K10** — it
  is a validation checkpoint before building the per-key UI on top of it.
- **K10 keymap** (from OpenRGB MR !1447 `k10_keychron`, 6 × 22 matrix, 104 keys):
  colours are addressed through `led_sequence_positions[keyIndex]` → LED slot in the
  144-slot colour buffer. The right Windows key (key 62) has no controllable LED in the
  MR (mapped to 0; "TODO: how can we control this LED?") and the "Key: Light" key (key 83)
  maps to slot 115. Key names come from OpenRGB's `RGBControllerKeyNames.h`. The mapping
  must be verified on hardware (paint one key, observe which key lights).
- **Writes persist immediately** (HFD stock firmware saves lighting changes, per OpenRGB),
  so applying a theme is a real keyboard state change; it is reversible by applying another
  theme or using the keyboard's own lighting keys.
- **Battery/TCC:** the app bundle id `dev.hasanalituran.k10battery` and install path
  `/Applications/K10 Battery.app` stay as-is so the existing Input Monitoring grant keeps
  working. One app, one install. (Approved note: once the combined feature set is proven,
  we can later create/rebrand a full "Keychron K10 Studio"-style app; not part of this
  plan.)

## Approaches considered

- **A. Grow the existing app into battery monitor + Lighting Studio (chosen).** One app,
  one install, same signing/Input Monitoring; menu gains "Lighting Studio…"; shared
  `K10BatteryCore` gains the theme model, K10 layout and pure HFD packet builder; app gains
  a USB HID monitor, a lighting writer, and a SwiftUI studio window. Trade-off: the app
  grows a substantial window/UI and more code, but stays one product.
- **B. Separate "K10 Studio" app sharing a package.** Cleaner separation; costs a second
  app to build/sign/install, a second TCC grant, and lighting living away from the keyboard's
  menu-bar home. Not chosen.
- **C. Menu-only "Themes" submenu.** Tiny, but not the easy-and-fun per-key design
  experience; not chosen.

## The design

### Product shape

- The app stays a menu bar app (battery). Menu additions:
  - **Lighting Studio…** — opens (or brings forward) the single studio window.
  - (existing) Refresh Now, Auto-sleep, Settings…, Launch at Login, Quit.
- The studio is one window (~900 × 620 pt), SwiftUI hosted in an `NSWindowController`:
  - **Sidebar (left, ~220 pt):** "Themes" list of cards (name + small colour swatch strip,
    selected highlighted), buttons to **New**, **Duplicate**, **Delete** (with confirm);
    theme name editable at the top of the main area.
  - **Main area:**
    - Mode segmented picker: **Solid**, **Per-key**, **Effect**.
    - **Solid:** big colour well (SwiftUI `ColorPicker` + hex field), brightness slider.
    - **Per-key:** the K10 keyboard drawn to scale from the 6 × 22 matrix (22 columns × 6
      rows; blank cells invisible; key caps as rounded rectangles with the key legend /
      colour fill; the right-Windows key shown disabled/hatched as not controllable).
      Click or drag paints the selected colour. Toolbar: colour picker + hex, palette
      swatches, brush, erase, **Fill all**, **Gradient** (two colours, horizontal or
      vertical), **Randomise from palette** (uses the theme's palette), **Reset**. Brightness
      slider.
    - **Effect:** list/picker of the built-in effects (titles above) with controls shown
      only when supported: mode-specific colour well (when the mode has colour),
      brightness (0…15), speed (0…15), direction (L→R / R→L / D→U / U→D for the modes that
      expose direction). "Off" hides everything.
    - **Bottom bar:** Apply button (enabled only when USB HFD is present and no apply is in
      flight), connection badge ("USB cable ready" green / "Bluetooth — plug in USB-C in
      Cable mode to apply" secondary), and last result ("Applied ✓"/error text).
  - Every edit auto-saves the library (themes are always in sync on disk).

### Data model (`K10BatteryCore`, pure, Codable, tested)

**Call: a theme keeps all three mode configurations plus an active mode.** Switching
Solid ↔ Per-key ↔ Effect only changes `activeMode`; nothing is discarded, so peeking at
another mode never loses painted keys. Apply pushes the active mode's configuration.

```swift
struct RGBColor: Codable, Equatable, Hashable { var r, g, b: UInt8 }   // hex helpers

enum ThemeModeKind: String, Codable, CaseIterable { case solid, perKey, effect }

struct SolidConfig: Codable, Equatable {
    var color: RGBColor
    var brightness: UInt8       // 0…15
}

struct PerKeyConfig: Codable, Equatable {
    var colors: [RGBColor]      // 144 slots in device order
    var brightness: UInt8       // 0…15
}

struct BuiltInEffect: Codable, Equatable {
    var value: UInt8            // 0x01…0x13, 0x80
    var color: RGBColor?        // only if mode has mode-specific colour
    var brightness: UInt8       // 0…15 (if supported)
    var speed: UInt8            // 0…15 (if supported)
    var direction: UInt8        // 0…3 (if supported)
}

struct LightingTheme: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var activeMode: ThemeModeKind
    var solid: SolidConfig      // all three are always present and editable
    var perKey: PerKeyConfig
    var effect: BuiltInEffect
}

struct ThemeLibrary: Codable, Equatable { var themes: [LightingTheme]; var selectedID: UUID? }
```

Starter themes use Solid or Effect as their active mode (per-key colours start as black);
per-key starter themes are only added once the per-key hardware gate has passed. The mode
segmented picker binds to `theme.activeMode`; there is no separate "current mode" editing
state that could go out of sync with the saved theme.

- `BuiltInEffect` metadata table (`EffectCatalog`) carries title, value, hasColor,
  hasBrightness, hasSpeed, hasDirection labels, matching OpenRGB.
- **K10 layout** (`K10Layout`): 6 × 22 matrix of optional key IDs, key definitions
  (id 0…103, legend/title, LED slot = `led_sequence_positions[key]`, controllable flag —
  false for key 62), with a cell → key lookup for the UI grid. Values copied from OpenRGB
  MR !1447's `k10_keychron`. Per-key colours are stored as the canonical 144-slot array
  (`colors[slot]`), so themes are layout-independent on disk; UI and generators read/write
  through the layout mapping (unmapped slots default to black/zero).
- **Theme generators** (pure): fill, horizontal/vertical gradient, random from palette,
  starter themes (e.g. "Yellow" (current), "Sunset", "Ocean", "Matrix", "Warm White").

### HFD protocol (`K10BatteryCore`, pure, tested)

`HFDProtocol` builds the full packet list `[[UInt8]]` (each 64 bytes) for a `LightingTheme`:

1. Customisation: `0x19` for solid/effect; `0x18` for per-key custom.
2. Start effect page: `[0x04, 0x13, 0,0,0,0,0,0, 0x12, 0…]`.
3. Five effect-page packets: 20 slots (`0x01…0x13`, `0x80`) with defaults
   (brightness `0x0F` where supported, speed `0x00`, direction `0x00`, colour zero except
   the active mode's colour); for Solid: slot `0x01` gets the colour; for Effect: the
   chosen effect slot gets the chosen colour, brightness, speed, direction; the selected
   mode page is the active slot's page (or the Off page with custom brightness for
   per-key). Check bytes `0xAA 0x55`.
4. Three empty packets.
5. Nine colour-block packets from the 144-slot colour array (`0x80 RR GG BB`); for
   Solid/Effect fill from the active mode's colour (or black) so Custom mode is coherent;
   for per-key use the theme colours.
6. Selected-mode packet (16-byte page in the first 16 bytes).
7. End communication `[0x04, 0x02]`; start effect `[0x04, 0xF0]`.

Golden test: the Static-yellow theme's packet list byte-for-byte equals the live-verified
CLI sequence (`FF C8 00`, brightness `0x0F`). Other tests: custom per-key packet list,
effect slots/capabilities, Off, check bytes, brightness/speed/direction ranges.

### App layer (`K10Battery`)

- **`USBKeyboardMonitor`**: `IOHIDManager` matching VID `0x05AC` / PID `0x024F`; selects
  the Keychron K10 USB HFD interface (transport USB, usage page 1, usage 6, max feature
  report ≥ 64). Publishes `isPresent` on the main thread (attach/removal callbacks) and can
  hand out the device handle for a write.
- **`LightingWriter`**: takes a theme → `HFDProtocol.packets(for:)`, opens/uses the USB
  device, sends each packet with `IOHIDDeviceSetReport(feature 0, 64 bytes)`, reads acks
  where OpenRGB does (after customisation, start page, end) and inserts ~12 ms pacing
  (OpenRGB uses 10 ms). Reports `.success` / `.failure(message)` on the main thread. Never
  auto-retries; the user presses Apply again. Serialises applies (one in flight).
- **`LightingStudioModel`** (`ObservableObject`): owns `ThemeLibrary`, selection, editing
  state (current mode, brush colour, palette, tool), USB presence, apply state, and the
  last error/result; bridges to `ThemeStore` (JSON file) and `LightingWriter`.
- **`ThemeStore`**: load/save `~/Library/Application Support/K10Battery/themes.json`
  (create directory; seed starter themes when no file exists; atomic write; decode
  failures fall back to seeded defaults without crashing).
- **`LightingStudioView`** + **`LightingStudioWindowController`**: the SwiftUI window
  described above; one window, reopened from the menu.
- **`AppDelegate`**: creates `USBKeyboardMonitor`; menu "Lighting Studio…" opens the
  window; no change to battery refresh/Auto-sleep/Settings logic. In cable mode the
  battery reader continues to see no Bluetooth device (unchanged).

### Failure handling

- USB not present (Bluetooth mode): Apply disabled, hint shown; designing/saving works.
- Device vanishes mid-apply: report "Couldn't apply — keyboard disconnected"; re-apply
  when back. Keyboard keeps whatever state the last completed packet left (re-applying the
  theme fixes it; nothing is bricked — lighting only).
- Invalid theme data (corrupt JSON): fall back to starter themes; show nothing alarming.
- Per-key mode rejected by hardware during the early validation gate: stop and return to
  the user with the findings before building the per-key UI; the user decides whether to
  drop per-key from v1 (Solid + Effect + theme library still stand).

## Verification

**Unit tests (`K10BatteryCoreTests`)**:
- `RGBColor` hex parsing/formatting, clamping.
- `LightingTheme` / `ThemeLibrary` Codable round-trip; starter themes valid.
- `K10Layout`: 104 keys, every controllable key maps to a unique slot < 144, right-Windows
  marked uncontrollable, matrix ↔ key lookup matches the MR data.
- `HFDProtocol`: golden Static-yellow sequence equals the live-verified sequence; packet
  lengths 64; slot values/check bytes; effect capabilities; custom per-key active page &
  customisation flag; Off.
- Generators: fill/gradient/random deterministic with a seed, colours within the palette;
  brightness/speed/direction clamping.

**Hardware verification** — steps 1–3 happen at the early gate (CLI, before UI work);
steps 4–6 after the UI is built (with the user watching the keyboard):
1. Built-in effect: set e.g. Breathing with a colour and push; visually confirm.
2. Per-key custom: paint ONE key (e.g. Esc red, rest yellow/off) and push; confirm the
   right key lights; fix the layout mapping if the MR data doesn't match this K10
   (right-Windows/Light key caveats).
3. App/writer applies the "Yellow" static theme over the new writer (same packets as
   verified via CLI).
4. Studio on Bluetooth: Apply disabled + hint; switch to cable mode: badge turns ready;
   Apply succeeds; themes survive app relaunch; battery monitor unaffected on BT.
5. Mode switching keeps all three configs; Apply pushes the active mode.
6. Only lighting packets are sent on the HFD interface; no battery/sleep writes involved.

## Build order (for the plan)

1. Core: `RGBColor`, layout, effect catalog, theme model + library, HFD packet builder +
   golden tests (static yellow, effect, per-key).
2. **Hardware gate (before any studio UI work):** extend the CLI (`--hfd-*`) to push
   (a) a built-in effect (e.g. Breathing with a colour) and (b) a one-key per-key custom
   test built from the K10 layout (e.g. Esc red, rest yellow). The user confirms visually
   (same session style as the yellow test). If Custom mode is rejected or the layout is
   wrong, iterate the mapping here or stop and return to the user; starter themes stay
   Solid/Effect only until this passes.
3. App: `USBKeyboardMonitor`, `ThemeStore`, `LightingWriter`.
4. Studio UI: window, sidebar, mode editors, keyboard map painting/tools, apply bar.
5. Wiring: menu item, AppDelegate, relaunch/TCC check.
6. Full hardware verification checklist, docs (README/CHANGELOG/architecture), commit & push.

## What's left to the builder

- Visual details of the studio (spacing, typography, key cap rendering, empty states).
- Exact packet pacing/ack handling (OpenRGB sleeps 10 ms; we used 12 ms) and whether ack
  reads are required — mirror OpenRGB; keep them.
- How to structure SwiftUI state so editing stays smooth with a 104-key canvas.
- Choice of hex validation UX and palette storage location inside the theme/library.
- Whether to promote the hard-coded CLI probe write path into the shared `HFDProtocol`
  builder (yes — no duplicate packet construction).
