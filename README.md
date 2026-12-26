# K10 Studio

A tiny macOS menu bar app that shows the battery level of the **Keychron K10
(K10-J1, original 2021, Bluetooth)** and registers it with macOS so it appears in
**Control Center → Batteries / the system Batteries widget** alongside your mouse
and AirPods. It also includes a **Lighting Studio** for building colour themes
(Solid, Per-key, Built-in effects) and pushing them to the keyboard over USB cable mode.

No firmware changes, no flashing, no network code, no keystrokes read or stored.

## How it works

- Reads the keyboard's HID **Battery Strength** field (input report 3) via IOKit.
  On stock firmware that value is **frozen between power-ons** (it only gets
  refreshed when the Bluetooth module boots).
- **Fast, zero-drop refresh (default):** the ROM battery monitor keeps sampling the
  battery every ~3 s and exposes the live percentage at a RAM address; the app reads it
  through the vendor maintenance memory read (feature `0x71`/`0x72`, guarded by firmware
  fingerprints). This takes **milliseconds with no reboot and no Bluetooth drop**, so it is
  safe even mid-typing. The full reverse engineering, guards, formula and evidence are in
  [`docs/battery-monitor.md`](docs/battery-monitor.md).
- **Fallback refresh (`B2 30`):** if the live read's guards don't match (different
  firmware), the app falls back to the vendor's `B2 30` output report — the same "Rebooting
  Device" command the official OTA tool sends. The module acknowledges (`B1 30 01`),
  reboots ~5.6 s later, drops Bluetooth briefly and reconnects (~0.4 s while awake); the
  next read returns a freshly measured percentage.
- Refresh triggers (all live reads are zero-drop and safe mid-typing):
  - **Periodic live refresh:** every 60 seconds while the keyboard is connected.
  - **Menu open:** opening the menu kicks a live refresh so the value is current.
  - **Refresh Now** in the menu (instant live read; falls back to `B2 30` only if the
    live read is unavailable).
  - **Connect/launch:** live read first; if that fails, a plain `GetReport(3)` read (never
    `B2 30`, no blip).
  - **Legacy fallback path** (only when the live read is unavailable, e.g. different
    firmware): idle refresh after 5 minutes — or 2 minutes when the last known battery is
    25% or below — of complete system idle while unlocked and the keyboard is awake, with
    a 120 s failure backoff; manual Refresh Now always works. (Zero-drop live reads no
    longer need this gating; it exists for the fallback `B2 30` path whose ~5.6 s reboot
    fuse cannot be cancelled.)
- **Why not while locked:** macOS denies HID writes to the keyboard while the screen is
  locked (`kIOReturnNotPermitted`), so lock-time refresh is suppressed and such an error
  is deferred without marking a failure.
- **Refresh latency:** live read = a few feature memory reads (milliseconds, no drop).
  Fallback `B2 30` = ~10.6 s when the keyboard is awake (0.2 s ack, 5.6 s fuse, 0.4 s
  reconnect, 4.6 s first read after module boot); if the keyboard has auto-slept, the
  module waits for a key press before reattaching.
- **Connect/disconnect hooks:** when the keyboard connects (e.g. turned on) the app tries
  the zero-drop live read; if the live guards don't match it falls back to a plain
  `GetReport(3)` read — never `B2 30` on connect, no blip. On disconnect the menu value
  dims and the Batteries entry is withdrawn after a 10 s grace.
- The app tracks keyboard HID activity timestamps (report IDs 1/2/12/17; content
  never inspected) to know whether the keyboard is awake (last activity/attach
  within 8 min, inside its 10-min auto-sleep window).
- Registers an accessory power source (`IOPSCreatePowerSource`) so macOS shows the
  keyboard in its Batteries surfaces and `pmset -g accps`.
- Nothing is shown as current or published to macOS until a refresh has verified
  it; before that a persisted last-known value is shown dimmed only.

## Menu & Settings

- **Low battery notifications:** 20% warning and 10% critical alert, once per discharge,
  re-arming only after +5% recovery (25% / 15%). Notifications use the default interruption
  level so Focus modes are respected, and include a **Refresh Now** action. Toggle in
  Settings (default on); macOS asks for notification permission the first time.
- **Disconnect notification:** optional (default off). Fires once when the keyboard has
  been gone for 60 s, so battery-refresh blips and Keep Awake restarts never notify.
- **Battery history:** the menu shows a sparkline of the last 24 h of verified readings
  and a drain estimate (`%/h · ~time left`) once there are at least 30 min of data. Up to
  14 days are kept locally in UserDefaults.
- **Menu bar display:** Icon + Percent (default), Percent Only, Icon Only, or None
  (hidden; battery-widget-only) in Settings.
- **Asleep indicator:** when the keyboard is connected but has had no input for its
  auto-sleep timeout, the menu shows "Asleep — press a key to wake".
- **Auto-sleep setting (10 / 20 / 30 min or Never = Keep Awake):** change it in the
  **Settings window** (**After 10 minutes**, **After 20 minutes**, **After 30 minutes**,
  or **Never (Keep Awake)**). The read-only state is loaded on connect and shown in the
  menu's status area ("Auto-sleep: on — after 20 min" / "Keep Awake on — battery drains
  faster"). Changing it asks for confirmation, then writes the keyboard's own
  setting over the vendor maintenance protocol (feature `0x70` enable, one or two feature
  `0x74` single-byte EEPROM writes — `0x7e74` sleep on/off, `0x7e76` timer mode `0/1/2` —
  with readback, `0x75` restart) and verifies the live state and saved bytes after the
  module reconnects. Firmware fingerprints are checked before anything else; any mismatch
  refuses to run. Battery drains faster while Keep Awake is on. See
  [`docs/keep-awake-design.md`](docs/keep-awake-design.md) for the evidence, guards, payloads,
  the EEPROM map and failure handling.
- **Menu bar display "None":** hides the menu bar item completely for people who only want
  the Batteries widget. The app keeps running (refresh, notifications and the widget keep
  working). Reopen **K10 Studio** from Applications or Spotlight to bring up Settings
  again and switch the menu bar item back on.
- **Settings** (⌘,) opens a window styled to match Lighting Studio, with notifications,
  disconnect alerts, menu bar display mode, the auto-sleep setting, and **Appearance**
  (System / Light / Dark, default Dark; applies to both windows, alerts and the status
  menu). **Done** (Return) closes it and returns to the main menu; Esc closes it too.
- **Lighting Studio** (⌘L) opens the Lighting Studio window. Build themes while on
  Bluetooth and push them when the keyboard is plugged in via USB-C in **Cable mode**.

## Lighting Studio

Lighting control uses the Keychron **HFD** feature-report protocol over the keyboard's
USB HFD interface (USB cable mode). The Bluetooth module has no lighting channel, so
lighting is **USB cable mode only**: the studio works as a design tool on Bluetooth
(edit and save themes), and **Apply to Keyboard** becomes available when the keyboard
is plugged in via USB-C in Cable mode. No firmware is flashed; lighting writes are
ordinary HFD lighting commands and persist on the keyboard.

Open **Lighting Studio** from the menu (⌘L):

- **Themes rail:** saved library with a live mini-keyboard preview per theme; **New**,
  **Duplicate**, **Delete**. Starter themes on first run: Yellow, Warm White, Ocean
  (Horizontal gradient), Sunset (Breathing), Off. Every edit auto-saves to
  `~/Library/Application Support/K10Battery/themes.json`.
- **Live stage:** a realistic physical K10 ANSI keyboard layout (22.75 × 6 key units,
  104 keys) that animates Solid colours and all 20 HFD effects, with brightness, speed
  and direction reflected live. Follows the Settings **Appearance** choice with a
  designed light palette as well as the default dark one.
- **Solid:** colour picker + hex field + level-meter brightness (0–15) → HFD Static.
- **Per-key:** click or drag on the physical keycaps to paint with a brush colour,
  palette swatches and erase; **Fill**, two-colour **Gradient** (horizontal/vertical),
  **Randomise** from the palette and **Reset**; brightness 0–15. The right-Windows key
  has no controllable LED and is shown neutral.
- **Effect:** Static, the 18 built-in HFD effects and **Off**, with only the controls
  each mode supports: colour, brightness (0–15), speed (0–15), direction
  (L→R / R→L / D→U / U→D).
- **Apply to Keyboard:** writes the active mode of the selected theme (one write at a
  time), shows "Applied ✓" (fading after 2.5 s; errors after 5 s) and is disabled unless
  the USB HFD interface is present. A theme keeps all three mode configurations, so
  switching Solid ↔ Per-key ↔ Effect never loses edits.

Protocol reference, effect table, layout quirks and live hardware verification results:
[`docs/lighting-studio.md`](docs/lighting-studio.md).

## Requirements

- macOS 15+, Apple Silicon or Intel.
- Keychron K10-J1: VID `0x05AC`, PID `0x024F`, transport `Bluetooth` (battery) and
  `USB` cable mode (HFD lighting interface `usagePage 1 / usage 6`).
  Not for K10 QMK V2 / Pro / Max / HE.
- **Input Monitoring** permission (System Settings → Privacy & Security → Input
  Monitoring → **K10 Studio**), needed to read the Bluetooth keyboard's HID reports.
- Build: Xcode / Swift toolchain (the build script uses
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`).

## Build & install

```sh
./app/build.sh              # builds app/build/K10 Studio.app, signs with Apple Development identity
./app/build.sh --install    # also copies to /Applications/K10 Studio.app
open "/Applications/K10 Studio.app"
```

On first launch macOS opens the Input Monitoring pane; enable **K10 Studio**
(accept *Quit & Reopen* if prompted). The menu bar item then shows the battery
icon and percentage (red at ≤20%). Click it for status, battery history,
**Refresh Now**, **Lighting Studio**, **Settings**, **Launch at Login**, and **Quit**.

Tests:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app
```

## Behaviour notes / limitations

- **Refresh blip:** a refresh reboots the keyboard's Bluetooth module. The link
  drops ~5.6 s after the command and returns ~0.4 s later when the keyboard is
  awake; auto refresh is idle-gated to avoid interfering with typing. If the
  keyboard is asleep, the link returns on the next key press and the app updates
  then (no repeated commands).
- **Detach grace:** the Batteries entry is kept through short detaches (10 s), so
  the refresh blip doesn't flicker the widget. Switching the keyboard off / to
  cable withdraws the entry after 10 s, and it is republished when it returns.
- **Gauge accuracy:** the keyboard reports a voltage-derived percentage; expect
  small jitter. While charging its reading runs high. There is no charging flag
  in HID, so none is displayed.
- No custom WidgetKit widget. Battery history and settings are local only.
- **No firmware is flashed.** Normal operation only reads: the HID battery report, the
  `B2 25` version query and feature `0x71`/`0x72` memory reads (live battery percentage and
  auto-sleep state). The `B2 30` refresh is the fallback. Changing the auto-sleep setting
  (after explicit confirmation) uses the vendor maintenance feature reports `0x70`, `0x74`
  and `0x75`, which write one or two EEPROM bytes (`0x7e74` sleep on/off, `0x7e76` timer
  mode) and restart the keyboard's Bluetooth module.
- **What the writable EEPROM holds:** the Bluetooth module's 255-byte storage region
  (`0x7e00–0x7eff`) contains the sleep enable byte (`0x74`), the sleep timer mode (`0x76`),
  a selector byte (`0x00`) and three opaque 38-byte records (`0x01/0x27/0x4d`) that the
  firmware manages and factory reset clears; the rest is unused. The app only reads the
  records and only writes the two sleep setting bytes. Keymap/lighting customisation is not
  in this EEPROM; it is a USB cable-mode HFD feature of the main MCU, implemented for
  lighting themes by Lighting Studio (see [`docs/lighting-studio.md`](docs/lighting-studio.md)).
  See `docs/research.md` for the Bluetooth 0xB2 command map, the `B2 40` get-info reply and
  the EEPROM survey, [`docs/battery-monitor.md`](docs/battery-monitor.md) for the ROM
  battery-monitor reverse engineering and zero-drop live read, and
  [`docs/keep-awake-design.md`](docs/keep-awake-design.md) for the auto-sleep protocol.
