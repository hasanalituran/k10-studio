<p align="center">
  <img src="app/Resources/AppIcon-1024.png" width="128" height="128" alt="K10 Studio app icon">
</p>

# K10 Studio

A native macOS menu bar app for the **Keychron K10 (K10-J1, original 2021)** that shows the
keyboard's battery in the menu bar and in **Control Center → Batteries / the system Batteries
widget**, plus a **Lighting Studio** for designing and pushing lighting themes over USB cable
mode.

No firmware changes, no network code, and no keystrokes read or stored.
[![License: MITNC-1.1](https://img.shields.io/badge/License-MITNC--1.1-red.svg)](https://github.com/the-shop/mitnc/blob/v1.1/LICENSE)

Source-available under the [MIT + No Capture License (MITNC-1.1)](LICENSE) — MIT-style
permissive terms with an AI-capture exclusion; not OSI open source.

## Features

- **Battery in macOS:** menu bar percentage/icon and accessory power-source integration for
  the Batteries widget and `pmset -g accps`.
- **Zero-drop live refresh:** reads the firmware's live voltage-derived percentage through the
  verified vendor maintenance memory read; falls back to the `B2 30` module refresh only when
  needed.
- **Truthful status:** shows reading age, a voltage-estimate caveat, live-refresh capability,
  USB cable-mode unavailable state, and explicit fallback/unsupported notes instead of silently
  showing stale data.
- **Battery history & alerts:** 24-hour sparkline and drain estimate, low-battery notifications
  at 20% and 10%, and optional disconnect notifications. Charging-inflated jumps are excluded
  from history/drain.
- **Keyboard auto-sleep / Keep Awake:** read and change the keyboard's 10/20/30-minute auto-sleep
  or Never (Keep Awake) setting after explicit confirmation.
- **Lighting Studio:** Solid, Per-key and Built-in Effect themes with a physical K10 ANSI stage;
  applies over USB cable mode using the HFD protocol.
- **Personalisation:** menu bar display modes (icon + percent, percent only, icon only, none),
  System/Light/Dark appearance, Launch at Login.

## Screenshots

<table>
  <tr>
    <td align="center"><img src="docs/images/menu.png" width="360" alt="K10 Studio status menu"></td>
    <td align="center"><img src="docs/images/settings.png" width="320" alt="K10 Studio Settings"></td>
  </tr>
  <tr>
    <td align="center"><sub>Status menu: battery, history, estimate caveat, auto-sleep</sub></td>
    <td align="center"><sub>Settings: notifications, menu bar, auto-sleep, appearance</sub></td>
  </tr>
</table>

<table>
  <tr>
    <td align="center"><img src="docs/images/battery-widget.png" width="360" alt="macOS Batteries widget showing the Keychron K10 at 100%"></td>
    <td align="center"><img src="docs/images/notification.png" width="360" alt="Keychron K10 disconnected notification"></td>
  </tr>
  <tr>
    <td align="center"><sub>macOS Batteries widget: Keychron K10 alongside laptop and mouse</sub></td>
    <td align="center"><sub>Optional disconnect notification with last-seen battery level</sub></td>
  </tr>
</table>

<p align="center">
  <img src="docs/images/lighting-studio.jpg" width="1000" alt="K10 Studio Lighting Studio in USB cable mode">
</p>
<p align="center"><sub>Lighting Studio in USB-C cable mode — drag-to-paint per-key theme, USB cable ready</sub></p>

## Supported keyboard

**Keychron K10-J1** (original 2021 ANSI 104-key, Bluetooth module CYW20730A2, firmware
`K10_OTA_V01.06` / build `20191025`, USB VID `0x05AC` / PID `0x024F`).

> Not for K10 QMK V2, K10 Pro, K10 Max, K10 HE, or other Keychron models. The advanced
> live-battery and auto-sleep paths are guarded to this exact firmware and fail closed.

## Install

Download `K10-Studio-<version>.dmg` from
[GitHub Releases](https://github.com/hasanalituran/k10-studio/releases/latest).

1. Verify the checksum:
   ```sh
   cd ~/Downloads
   shasum -a 256 -c K10-Studio-*.dmg.sha256
   ```
2. Open the DMG and drag **K10 Studio** into **Applications**.
3. **Gatekeeper note:** current public builds are ad-hoc signed and not notarized (a paid
   Apple Developer account with a Developer ID certificate is not yet configured). On first
   launch, right-click **K10 Studio → Open**, or approve it in **System Settings → Privacy &
   Security → Open Anyway**. If macOS still shows “Apple could not verify …”, clear the
   downloaded quarantine flag:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/K10 Studio.app"
   open "/Applications/K10 Studio.app"
   ```
   Future releases will sign and notarize automatically when signing credentials are configured.
4. Launch **K10 Studio** from Applications. macOS prompts for **Input Monitoring** (required to
   read the keyboard's HID battery/status reports); enable it in **System Settings → Privacy &
   Security → Input Monitoring** and reopen the app if prompted.

Build from source: see [CONTRIBUTING.md](CONTRIBUTING.md).

### Input Monitoring stuck after an update

If System Settings shows Input Monitoring enabled for K10 Studio but the app still asks for
permission (for example after switching from an older development-signed or ad-hoc build),
macOS is holding a stale permission record for the app's previous signature. Clear it and
re-enable K10 Studio:

```sh
tccutil reset ListenEvent dev.hasanalituran.k10battery
open "/Applications/K10 Studio.app"
```

When permission is missing, the menu bar menu also offers **Reset Input Monitoring
Permission…** (confirmation required) which does the same reset and reopens the Settings pane.

## Usage

- **Menu bar:** click the K10 Studio item for battery status, updated age, auto-sleep state,
  battery history, **Refresh Now**, **Lighting Studio**, **Settings**, **Launch at Login**, and
  **Quit**. The menu bar display mode is configurable in Settings.
- **Refresh Now:** requests a fresh zero-drop live reading. If the live read is unavailable on
  the connected firmware, it uses the verified `B2 30` fallback, which reboots the Bluetooth
  module briefly (~5.6 s disconnect).
- **History & notifications:** local 24-hour battery history and drain estimate; low-battery
  alerts at 20% and 10% (once per discharge, re-armed after recovery); optional disconnect alert
  after 60 s. Alerts are evaluated when a fresh reading arrives and cannot wake a sleeping or
  disconnected keyboard.
- **Settings (⌘,):** notification toggles, menu bar display mode, keyboard auto-sleep / Keep
  Awake, and System/Light/Dark appearance. Auto-sleep changes require confirmation and are
  verified by reading back the keyboard's EEPROM state.
- **Lighting Studio (⌘L):** design Solid, Per-key and Built-in Effect themes while on Bluetooth;
  **Apply to Keyboard** becomes available in **USB-C Cable mode** (the Bluetooth module has no
  lighting channel).
- **USB cable mode:** battery level is not exposed by the keyboard over USB; the menu shows an
  explicit “USB cable mode — battery level unavailable” state instead of disappearing.

## Privacy & safety

- **No network code.** Nothing leaves your Mac.
- **No keystrokes read or stored.** Key/consumer reports only mark keyboard activity timestamps;
  their content is never inspected or logged.
- **Local only:** battery history/settings in `UserDefaults`; Lighting Studio themes in
  `~/Library/Application Support/K10Battery/themes.json`.
- **No firmware flashing or patching.** Battery refresh uses the verified `B2 30` fallback and
  read-only vendor maintenance memory reads (`0x71`/`0x72`); auto-sleep changes use
  confirmation-gated EEPROM byte writes (`0x70`/`0x74`/`0x75`) with readback verification and
  fail-closed firmware guards.
- **Power-source publishing** uses IOKit SPI (`IOPSCreatePowerSource`); the `APP_STORE_BUILD`
  variant compiles it out and is menu-bar only.

## Limitations

- **Voltage-based gauge:** the percentage is derived from battery voltage and reads high while
  charging; there is no charging flag in HID, so charging is not inferred. Charging-inflated
  upward jumps are excluded from history/drain estimates.
- **No USB battery telemetry:** battery monitoring requires Bluetooth mode; cable mode shows an
  explicit unavailable state and cannot publish a battery percentage to macOS.
- **Exact firmware guards:** other K10 firmware builds/variants are rejected on advanced paths;
  the app falls back to stored HID report / `B2 30` where possible and shows capability notes.
- **Bluetooth lighting unavailable:** Lighting Studio requires USB cable mode.
- **macOS accessory integration:** private IOKit SPI means an App Store build would lose the
  Control Center/Batteries integration (see [docs/app-store.md](docs/app-store.md)).

## Documentation

- [Battery monitor: ROM reverse engineering & zero-drop live read](docs/battery-monitor.md)
- [Keep Awake / auto-sleep protocol and EEPROM map](docs/keep-awake-design.md)
- [Lighting Studio protocol reference & usage](docs/lighting-studio.md)
- [Architecture](docs/architecture.md)
- [States and event hooks](docs/states.md)
- [Hardware & firmware research](docs/research.md)
- [App Store readiness](docs/app-store.md)
- [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Changelog](CHANGELOG.md)

## License

[MIT + No Capture License (MITNC-1.1)](LICENSE) © 2026 Hasan TURAN

MIT-style permissive terms for everyone except the excluded AI-capture parties defined in
the license. Not OSI open source; see [the upstream MITNC license](https://github.com/the-shop/mitnc)
for details.
