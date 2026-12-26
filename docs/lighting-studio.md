# Lighting Studio — protocol reference & usage

The K10 Studio app includes a **Lighting Studio** window for building colour themes
(Solid, Per-key, Built-in effect) and pushing them to the Keychron K10 over **USB cable
mode** using the Keychron HFD feature-report protocol.

Lighting is only reachable while the keyboard is plugged in via USB-C and switched to
**Cable mode**. The Bluetooth module has no lighting channel: you can design and save
themes on Bluetooth, and Apply becomes available when the USB HFD interface appears.
No firmware is flashed or patched; lighting writes are ordinary HFD lighting commands.

## Using the studio

Open the menu bar item → **Lighting Studio** (⌘L in the menu). The window is a charcoal
dark three-pane workspace:

- **Themes sidebar:** the saved theme library with a live mini-keyboard preview per
  theme (solid colour, effect snapshot or per-key colours); **New**, **Duplicate**,
  **Delete** (at least one theme is kept). Starter themes are seeded on first run:
  Yellow, Warm White, Ocean (Horizontal gradient), Sunset (Breathing), Off.
- **Header / mode picker:** editable theme name, **Solid**, **Per-key**, **Effect**.
  A theme keeps all three configurations plus its active mode: switching modes never
  discards the other configurations, and Apply pushes only the active mode.
- **Live stage:** the physical K10 ANSI keyboard layout (22.75 × 6 key units, 104 key
  frames — F-row groups, 2u Backspace, 1.5u Tab and `\`, 1.75u Caps, 2.25u Enter,
  2.25u/2.75u Shifts, 6.25u Space, nav cluster and numpad). Solid lights every key in
  the chosen colour; Effect animates a live illustrative preview of every HFD mode
  (breathing, sparkles, rain, spectrum, waves, ripples, etc.) driven by brightness,
  speed and direction; Per-key is directly paintable on the physical keycaps.
- **Solid:** colour well + hex field (`RRGGBB`) + brightness 0–15 → HFD Static mode
  (`0x01`).
- **Per-key:** click or drag on the keyboard stage to paint with the brush colour
  (colour well, hex field, 10-swatch palette), or toggle **Erase**. Tools: **Fill**,
  two-colour **Gradient** (horizontal or vertical), **Randomise** from the palette,
  **Reset** (all black), brightness 0–15. Painted colours are stored in the canonical
  144-slot LED buffer; the right-Windows key (key 62, no controllable LED) is shown
  neutral and not paintable.
- **Effect:** the HFD mode table — Static plus 18 built-in effects (`0x01…0x13`) and
  Off (`0x80`), 20 entries in all. Controls appear only for the capabilities the mode
  supports — mode-specific colour, brightness 0–15, speed 0–15, direction
  (Left → Right, Right → Left, Down → Up, Up → Down).
- **Context inspector:** right-hand panel with the active mode's controls; brightness
  and speed use a 16-segment level-meter slider that can be dragged.
- **Bottom bar:** USB status ("USB cable ready" / "USB-C cable required"), **Apply to
  Keyboard** (disabled unless the USB HFD interface is present and no write is running;
  one write at a time) and the last result ("Applied ✓" fades out after 2.5 s, errors
  after 5 s, and either clears immediately on edit, theme selection or a new apply).
- **Appearance:** Settings → Appearance offers **System / Light / Dark** (default Dark),
  applied app-wide. The Studio has a full light palette as well as the default dark one;
  lighting previews, keycaps and the stage adapt together.

Every edit auto-saves the library to
`~/Library/Application Support/K10Battery/themes.json` (atomic write; missing or corrupt
file falls back to the starter themes). The file uses the compact versioned format
below.

## Theme file format (v2)

`themes.json` is pretty-printed JSON with a required top-level `"format": 2` marker:

```json
{
  "format" : 2,
  "selectedID" : "0B0F7A2E-0000-4000-8000-000000000001",
  "themes" : [
    {
      "activeMode" : "perKey",
      "effect" : {
        "brightness" : 15,
        "direction" : 0,
        "speed" : 0,
        "value" : 1
      },
      "id" : "0B0F7A2E-0000-4000-8000-000000000001",
      "name" : "My theme",
      "perKey" : {
        "brightness" : 15,
        "colors" : {
          "palette" : ["FFC800", "000000"],
          "runs" : "0:41 1:103"
        }
      },
      "solid" : {
        "brightness" : 15,
        "color" : "FFC800"
      }
    }
  ]
}
```

(The example decodes as-is: `effect.color` is optional and omitted for a colourless
value; the file itself is written by `JSONEncoder` with `.prettyPrinted, .sortedKeys`.)

- **`format`:** must be `2`. Files without it, with another value, or in the old
  colour-array shape are treated like any corrupt file: `ThemeStore.load()` returns the
  starter themes (there is no v1 migration; the next save overwrites the file in v2).
- **Colours:** every `LightingColor` is a single `RRGGBB` hex string (solid colour,
  effect colour, palette entries). Decoding accepts `#RRGGBB`, lowercase and surrounding
  whitespace; encoding always writes uppercase `RRGGBB`.
- **Per-key colours:** stored as `{ "palette": [...], "runs": "index:count …" }`.
  - The palette lists distinct colours in first-appearance order over the 144 slots.
  - Adjacent equal colours are merged into one `index:count` run (an all-black theme is
    `"palette": ["000000"], "runs": "0:144"`).
  - Decoding requires every token to be `<decimal index>:<decimal count>` (no signs),
    `count >= 1`, `index < palette.count`, and counts to total exactly 144; otherwise
    decoding throws and the store falls back to starters. Duplicate or unused palette
    entries are tolerated on decode; the next encode canonicalises them.
- **In memory** the model is unchanged: `PerKeyConfig.colors` is always 144
  `LightingColor`s in canonical LED-slot order, so themes are independent of the UI
  grid.
- **Safety caps:** a file larger than 1 MiB (`ThemeStore.maxFileSize = 1_048_576`) is
  never read in full — the store reads at most the cap plus one byte and falls back to
  starters. Decoding rejects (→ starters): a wrong/missing `format`, more than 150
  themes (`ThemeLibrary.maxThemes`, chosen so a worst-case library still fits 1 MiB), a
  palette over 144 entries, a `runs` string over 2,048 characters, or runs that do not
  cover exactly 144 slots. Theme names longer than 200 characters are truncated on
  decode and encode. Integer scalars are clamped on decode and encode (brightness/speed
  0–15, direction 0–3 — including negative or >255 hand edits); unknown effect values
  become Off (`0x80`), matching the protocol. `ThemeStore.save` refuses a library over
  150 themes or whose encoded JSON exceeds 1 MiB, so the app can never write a file its
  own loader would reject.

For reference, the previous format stored 144 `{r,g,b}` objects per theme (~66 KB for
five themes); v2 is a few KB and stays readable/hand-fixable.

## HFD protocol

Source: OpenRGB `KeychronKeyboardController` + MR !1447 (`k10_keychron`), verified on
this K10-J1 over USB cable mode.

### Transport

- USB HID interface: VID `0x05AC`, PID `0x024F`, product `Keychron K10`, transport
  `USB`, usage page `1`, usage `6`, feature report size ≥ 64.
- **Feature report ID 0**, bare **64-byte** packets (`IOHIDDeviceSetReport(feature, 0,
  buf, 64)` on macOS IOKit; the OpenRGB "report id + 64" 65-byte framing is not what
  IOKit accepts here — `GetReport` returns `0xe0005000` with a 65-byte buffer).
- Packets start with header `0x04` followed by a command byte (except the raw effect-page,
  colour-block, and selected-page payloads).
- Pacing: 12 ms between packets (OpenRGB uses 10 ms). Acks are read back after packet
  indices 0, 1 and 20 (customisation, start page, end communication).

### Commands

| Command | Meaning |
|---|---|
| `0x18` | Customisation ON (per-key custom mode) |
| `0x19` | Customisation OFF (solid / effect modes) |
| `0x13` | Start LED special-effect page write; byte 8 = `0x12` (18 packets) |
| `0x02` | End communication |
| `0xF0` | Start effect (apply) |

### Write sequence (`HFDProtocol.packets(for:)`, 22 packets × 64 bytes)

| Index | Packet |
|---|---|
| 0 | `04 19` (solid/effect) or `04 18` (per-key) — customisation off/on |
| 1 | `04 13` with byte 8 = `0x12` — start effect-page write |
| 2–6 | 5 effect-page packets: 20 slots × 16 bytes (`0x01…0x13` + `0x80` Off), check bytes `AA 55` at +14/+15 |
| 7–9 | 3 empty packets (all zero) |
| 10–18 | 9 colour blocks: 144 slots × 4 bytes `80 RR GG BB` |
| 19 | Selected-mode page (16-byte page in bytes 0–15) |
| 20 | `04 02` — end communication |
| 21 | `04 F0` — start effect |

Effect page layout (16 bytes): byte 0 mode value, bytes 1–3 RGB (when the mode has
colour), byte 8 = `0x00` (not random), byte 9 brightness `0x00…0x0F`, byte 10 speed
`0x00…0x0F`, byte 11 direction `0x00…0x03`, bytes 14–15 check `AA 55`.

Per-key custom mode: customisation ON, the 144 colour slots come from the theme's
canonical colour array, and the selected-mode page is the **Off** slot (`0x80`) with the
per-key brightness (OpenRGB: Custom and Off share the same mode value).

### Effect catalog

| Value | Name | Colour | Brightness | Speed | Direction |
|---|---|---|---|---|---|
| `0x01` | Static | ✓ | ✓ | | |
| `0x02` | Keystroke light up | ✓ | ✓ | ✓ | |
| `0x03` | Keystroke dim | ✓ | ✓ | ✓ | |
| `0x04` | Sparkle | ✓ | ✓ | ✓ | |
| `0x05` | Rain | ✓ | ✓ | ✓ | |
| `0x06` | Random colours | | ✓ | ✓ | |
| `0x07` | Breathing | ✓ | ✓ | ✓ | |
| `0x08` | Spectrum cycle | | ✓ | ✓ | |
| `0x09` | Ring gradient | ✓ | ✓ | ✓ | |
| `0x0A` | Vertical gradient | ✓ | ✓ | ✓ | U/D |
| `0x0B` | Horizontal gradient | ✓ | ✓ | ✓ | L/R |
| `0x0C` | Around edges | ✓ | ✓ | ✓ | |
| `0x0D` | Keystroke horizontal lines | ✓ | ✓ | ✓ | |
| `0x0E` | Keystroke tilted lines | ✓ | ✓ | ✓ | |
| `0x0F` | Keystroke ripples | ✓ | ✓ | ✓ | |
| `0x10` | Sequence | ✓ | ✓ | ✓ | L/R |
| `0x11` | Wave line | ✓ | ✓ | ✓ | |
| `0x12` | Tilted lines | ✓ | ✓ | ✓ | |
| `0x13` | Back and forth | ✓ | ✓ | ✓ | L/R |
| `0x80` | Off | | | | |

Unknown effect values fall back to Off. Brightness/speed are clamped to 0…15 and
direction to 0…3; controls/bytes for unsupported capabilities stay zero.

### K10 layout

`K10Layout` carries the 6 × 22 key-index matrix, the 104 key legends and the LED slot
for each key (`K10Layout.ledSlot(forKey:)`), plus the physical ANSI key frames used by
the Studio stage (`keyFrames`, 22.75 × 6 key units, and
`keyIndex(atUnitX:unitY:)` for hit-testing). Values come from OpenRGB MR !1447
(`k10_keychron`) — the key → 144-slot colour-buffer mapping — and the Keychron K10
manual for physical row widths. Known quirks:

- Key 62 (right Windows) has no controllable LED (`ledSlot == nil`, shown neutral).
- Key 83 ("Light") maps to LED slot 115.
- Key 0 ("Esc") maps to LED slot 1.
- Paint, gradient and randomise only write the slots mapped to keys, so unmapped slots
  in the 144-slot buffer stay black; **Fill** (and the Solid/Effect colour blocks) fill
  all 144 slots.

In memory, per-key colours are the canonical 144-slot array (`colors[slot]`), so themes
are independent of the UI grid; on disk they are packed (see Theme file format).

## Hardware verification (K10-J1, 2026-12-25, USB cable mode)

1. **Static yellow** (`FF C8 00`, brightness `0x0F`) — CLI `--hfd-yellow`; user
   confirmed the keyboard turned yellow.
2. **Built-in effect** — CLI `--hfd-effect` (Breathing `0x07`, `FF6B35`, speed 6); all
   22 packets accepted; acks `04 19 … 01`, `04 13 … 12`, `04 02 … 01`; user confirmed
   orange breathing.
3. **Per-key custom** — CLI `--hfd-test-key` (Esc red, rest yellow, customisation `0x18`,
   selected page `0x80`); user confirmed Esc red and every other key yellow.
4. **Studio smoke test** — window opens with the 5 starter themes (Yellow selected); USB
   badge shows "USB cable ready" in cable mode; Apply turns the keyboard yellow and shows
   "Applied ✓"; per-key editing (Esc red, Fill/Gradient/Randomise/Reset) previews and
   applies; Effect (Breathing + colour) applies; edits persist after quit/relaunch;
   switching to Bluetooth shows the plug-in hint and disables Apply while battery
   monitoring keeps working; double-clicking Apply performs a single write.

## What is not supported

- Lighting over Bluetooth (the BT module has no lighting channel; the main MCU's
  separate light-button path is future research).
- Time-based theme scheduling.
- Reading the current keyboard lighting configuration: the HFD read commands return
  short status acks that are not decoded; the app's saved themes are the source of truth
  for what it pushed.
- Macros, keymap remapping, game mode, firmware flashing.
- Battery reads in cable mode (the battery reader is Bluetooth-only, as before).
- Other keyboards — K10-J1 only.
