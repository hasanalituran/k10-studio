# Architecture

## Overview

```
┌──────────────────────────── K10 Studio.app ────────────────────────────┐
│  AppDelegate (main thread)                                              │
│    ├─ RefreshStateMachine (K10BatteryCore, pure)                       │
│    ├─ IdleRefreshGate (K10BatteryCore) ← SystemIdle (IOHIDSystem)      │
│    │                                   ← AwayDetector (CoreGraphics)    │
│    ├─ InputMonitoringController (IOHIDCheckAccess / settings pane)     │
│    ├─ HIDBatteryReader (IOHIDManager + serial ioQueue)                 │
│    ├─ PowerSourcePublisher (IOPS SPI; compiled out in APP_STORE_BUILD) │
│    └─ StatusMenuController (NSStatusItem + NSMenu)                     │
└─────────────────────────────────────────────────────────────────────────┘
        │ IOHIDDeviceGetReport(input, 3)        │ IOHIDDeviceSetReport(output, B2 30)
        ▼                                       ▼
  Keychron K10 (CYW20730A2)  ── ack B1 30 01 ──► module reboots (~5.6 s later)
        │ attach / detach / input reports
        ▼
  macOS: Control Center → Batteries / Batteries widget / pmset -g accps
```

## Modules

### `K10BatteryCore` (pure, unit + property tested)

| File | Responsibility |
|---|---|
| `BatteryReportParser.swift` | Parse `GetReport(3)` bytes and input report 3; match the `B1 30 01` refresh ack. Rejects values outside 0–100. |
| `RefreshStateMachine.swift` | All refresh/connection/freshness policy as a deterministic state machine returning `RefreshEffect`s. No I/O, no clock — every method takes `now: Date`. |
| `IdleRefreshGate.swift` | Arms one idle refresh per idle period once system-wide HID idle reaches the threshold while the session is not away/locked. |
| `CapabilityState.swift` | `LiveRefreshStatus` / `LiveReadFailureKind` capability and failure-kind states for the zero-drop live path. |
| `BatteryPresentation.swift` | `BatterySnapshot` → `MenuPresentation` (title, icon, tint, dimming, status/detail/note/caveat lines, relative time, USB cable-mode and capability notes). |
| `PowerSourceDetails.swift` | Accessory power-source dictionary (clamping, CFBooleans, stable identifier). |
| `BatteryHistory.swift` | Accepted verified history, persisted charging-discontinuity timestamp, legacy sanitization, `dischargeSamples` for drain estimates, sparkline/drain helpers. |

### `K10Battery` (AppKit/IOKit shell)

| File | Responsibility |
|---|---|
| `main.swift` | `NSApplication` accessory (no Dock icon) entry point. |
| `AppDelegate.swift` | Owns the state machine, applies effects, persists last-known value, caches render state, drives the 1 s tick; maps live/auto-sleep failures to capability states and tracks app-level USB cable-mode presence via `USBKeyboardMonitor`. |
| `HIDBatteryReader.swift` | `IOHIDManager` matching VID `0x05AC` / PID `0x024F` / Bluetooth / product `Keychron K10`; input-report callbacks; background serial queue for `SetReport` and `GetReport`. |
| `InputMonitoringController.swift` | Input Monitoring permission flow (request, open settings, poll until granted). |
| `AwayDetector.swift` | Screen lock / display sleep / off-console detection (`CGSessionCopyCurrentDictionary`, `CGDisplayIsAsleep`); suppresses automatic refresh while away. |
| `SystemIdle.swift` | System-wide HID idle seconds from `IOHIDSystem` `HIDIdleTime` (keyboard + mouse + trackpad). |
| `PowerSourcePublisher.swift` | `IOPSCreatePowerSource` / `IOPSSetPowerSourceDetails` / `IOPSReleasePowerSource` (IOKit SPI). No-op under `-DAPP_STORE_BUILD`. |
| `StatusMenuController.swift` | `NSStatusItem` + menu built on open; Refresh Now, Launch at Login, Grant Input Monitoring…, Quit. |
| `LoginItem.swift` | `SMAppService.mainApp` toggle. |
| `AppConfig.swift` | Bundle id, log subsystem, settings URL, idle refresh delay, stored JSON blob size cap (1 MiB), UserDefaults keys. |

## Threading

- Main thread: `IOHIDManager` callbacks (scheduled on the main run loop), state machine,
  UI, timers.
- `HIDBatteryReader.ioQueue` (serial, utility): `IOHIDDeviceSetReport` and
  `IOHIDDeviceGetReport`; results hop back to the main thread. The first `GetReport`
  after a module reboot can block ~4–5 s, so it must never run on main.
- No locks or shared mutable state across threads beyond the reader's captured device
  reference.

## Freshness model

- A value is **current** only after a successful read in the current connection:
  - **Connect read:** every attach triggers `GetReport(3)` with **no** `B2 30` command.
    The keyboard measures its battery at power-on, so a connect after power-on is fresh;
    an attach completing a pending refresh reads the post-refresh value.
  - **Refresh read:** after `B2 30` → ack → detach → attach, `GetReport(3)` is retried up
    to 5 times (1 s apart, 15 s timeout each).
- Persisted last-known values (UserDefaults `lastPercent` / `lastUpdated`) are shown
  dimmed only until the connect read succeeds and are never published as current.
- `verified` is true only while connected with a successful read in this connection;
  detach clears it.
- `liveRefreshStatus` distinguishes `.unknown`, `.live`, `.unsupported(reason)` and
  `.failed(reason)`; `lastReadWasLive` records whether the last verified value came from
  the live path or a fallback report. The menu shows reading age, a voltage-estimate
  caveat, and passive notes for fallback/unsupported/failed live reads. Unsupported or
  failed auto-sleep reads show their own status instead of cached EEPROM state.
- A reading more than 1 point above the last accepted sample is rejected as charging-
  inflated; `BatteryHistory.discontinuityAt` is persisted and `BatteryDrain` ignores
  samples before it. Legacy stored history is sanitized on decode with the same rule.
- USB HFD presence while Bluetooth is disconnected is shown as an explicit “USB cable
  mode — battery level unavailable” state; no battery percentage is fabricated and the
  accessory power source is withdrawn after the detach grace.

## Refresh triggers

| Trigger | When | Sends `B2 30`? |
|---|---|---|
| Connect / launch | Device attach (keyboard on, cable mode back, wake/reconnect) | No — plain `GetReport` only |
| Manual | User clicks **Refresh Now** (connected, idle phase; never blocked by backoff) | Yes |
| Idle | System-wide HID idle ≥ 5 min (keyboard + mouse), session unlocked/on-console/display awake, keyboard awake (last K10 activity/attach ≤ 8 min), connected, idle phase, not within 120 s of a failure | Yes, once per idle period |

There is **no timer-based refresh during active use**: the module's ~5.6 s reboot fuse
after the ack cannot be cancelled, so resuming typing in that window would drop keys.
Any keyboard or mouse input resets the idle gate, so typing always defers the refresh.
The keyboard-awake window keeps automatic refresh before the keyboard's auto-sleep
(manual: 10 min; configurable 10/20/30 min or disabled with Fn+S+O) because a sleeping
keyboard does not auto-reattach after the module reboot until a key is pressed.

### Why not refresh while locked?

macOS denies `IOHIDDeviceSetReport` to the keyboard while the screen is locked
(`kIOReturnNotPermitted`, 0xe00002e2), so a lock-time refresh can never succeed. The
app suppresses automatic refresh whenever `AwayDetector.isAwayFromMac()` is true. If a
lock races with a refresh command, the error is classified as `.notPermitted` and the
state machine returns to idle via `refreshDeferred(at:)` without marking a failure or
starting the backoff. Device-gone errors are deferred the same way (the detach callback
drives the state); other errors mark a failure with the 120 s backoff.

### Refresh latency

Measured on the live keyboard: command ack ~0.2 s, module detach ~5.6 s after the ack,
auto-reattach ~0.4 s when the keyboard is awake, first `GetReport` after reattach
~4.6 s (the module needs that long to answer the first HID request after boot). So the
fastest possible refresh while awake is ~10.6 s. If the keyboard is asleep the module
waits for a key press before reattaching (observed 19 s until the next key press), which
is why automatic refresh is gated on the keyboard being awake.

## Power source lifecycle

- Published after a successful read in the current connection; updated on each read.
- Kept through detaches of ≤10 s (so the refresh blip does not flicker the widget).
- Withdrawn after 10 s still detached, on confirmed disconnect/cable-mode, and on quit.
- USB cable mode has no battery telemetry; the menu shows an explicit unavailable state
  and no fabricated power-source entry is published.
- `APP_STORE_BUILD` compiles the IOPS SPI out; the app then runs menu-bar-only.

## Permissions & privacy

- Input Monitoring (TCC) is required to open the Bluetooth keyboard's HID device.
- No Bluetooth/CoreBluetooth permission, no network code, no sandbox in the developer
  build, no keystroke content read or stored.
- Battery refresh sends only the verified `B2 30` vendor command. Keep Awake additionally
  reads state with `B2 25` + feature `0x71`/`0x72` (read-only) and, only after explicit
  confirmation in the UI, writes one EEPROM byte with feature `0x70`/`0x74`/`0x75`.
  Notification permission is requested via UserNotifications only when low-battery or
  disconnect alerts are enabled.
- Local storage (UserDefaults): last known percent/time, battery history (≤14 days),
  alert policy state, display/notification preferences, and cached Keep Awake state.

## Lighting Studio (added 2026-12-25)

```
┌──────────────────────────── K10 Studio.app ────────────────────────────┐
│  AppDelegate ── LightingStudioModel (ObservableObject, main thread)     │
│                   ├─ ThemeStore ── ~/Library/Application Support/...   │
│                   ├─ USBKeyboardMonitor (IOHIDManager: USB HFD device)  │
│                   ├─ LightingWriter ── HFDSession                       │
│                   └─ LightingStudioWindowController ── LightingStudioView│
│  HFDProtocol (K10BatteryCore, pure) → 22 × 64-byte feature reports     │
└─────────────────────────────────────────────────────────────────────────┘
        │ IOHIDDeviceSetReport(feature, reportID 0, 64 bytes) on USB cable mode
        ▼
  Keychron K10 main MCU (HFD lighting interface usagePage 1 / usage 6)
```

### `K10BatteryCore` lighting modules (pure, tested)

| File | Responsibility |
|---|---|
| `LightingColor.swift` | RGB colour value with hex parsing/formatting (named `LightingColor` to avoid colliding with the system `RGBColor`); JSON form is a single `"RRGGBB"` hex string. |
| `EffectCatalog.swift` | HFD mode table — Static, 18 built-in effects (`0x01…0x13`) and Off (`0x80`) — with capability flags (colour, brightness, speed, direction). |
| `K10Layout.swift` | K10 6 × 22 key matrix, 104 key definitions (legend + LED slot), grid ↔ key lookup; physical ANSI `keyFrames` (22.75 × 6 key units) and hit-testing `keyIndex(atUnitX:unitY:)`; key 62 has no LED, key 83 = slot 115. |
| `LightingTheme.swift` | `LightingTheme` (keeps solid + per-key + effect configs and `activeMode`), `SolidConfig`, `PerKeyConfig` (normalises to 144 slots; v2 JSON packs colours as first-seen palette ≤ 144 entries + run-length `index:count` tokens ≤ 2,048 chars covering exactly 144 slots), `BuiltInEffect`, `ThemeLibrary` + starter themes (requires `"format": 2`; ≤ 150 themes on decode and encode; theme names ≤ 200 chars; older files rejected). Decode/encode clamp brightness/speed/direction (any integer input) and normalise unknown effect values to Off. |
| `ThemeStore.swift` | JSON load/save of the theme library (atomic write, pretty-printed v2, starters on missing/corrupt/legacy/oversized file; reads at most 1 MiB via `FileHandle`; `save` refuses > 150 themes or > 1 MiB). |
| `ThemeGenerators.swift` | Per-key helpers: fill, horizontal/vertical gradient, deterministic randomise, paint key, brightness/speed/direction clamping. |
| `HFDProtocol.swift` | Packet builder: customisation on/off → start effect page → 5 effect-page packets → 3 empty → 9 colour blocks → selected page → end → start effect. |

Lighting protocol details, effect table, layout quirks and hardware verification results:
[`docs/lighting-studio.md`](lighting-studio.md).

### `K10Battery` lighting shell

| File | Responsibility |
|---|---|
| `HFDSession.swift` | Opens the USB cable-mode K10 HFD interface (VID `0x05AC` / PID `0x024F`, transport USB, usage page 1 / usage 6, max feature report ≥ 64) and sends packets with 12 ms pacing and ack reads at packet indices 0, 1, 20. |
| `USBKeyboardMonitor.swift` | `IOHIDManager` attach/removal callbacks publishing whether the USB HFD interface is present (`usbReady`). |
| `LightingWriter.swift` | One write at a time; snapshots `HFDProtocol.packets(for:)`, sends on a private queue, reports result on main. |
| `LightingSeams.swift` | `LightingWriting` / `USBPresenceMonitoring` protocols; `LightingWriter` and `USBKeyboardMonitor` conform so `LightingStudioModel` can be driven by fakes in tests. |
| `LightingStudioModel.swift` | Owns the theme library, selection, editing state (brush, palette, gradient, erase), USB presence, apply state and last result (auto-dismissed after 2.5 s success / 5 s error, cleared on edit/selection/new apply); auto-saves every edit. |
| `LightingPreview.swift` | Pure per-key colour sampler for Solid (brightness-scaled) and every EffectCatalog value at a given time (`solidColors`, `effectColors`); drives the animated stage and mini previews. |
| `LightingStudioView.swift` | Spotlight Stage shell: theme rail with `MiniThemePreview` cards, editable title + mode tabs, live stage, bottom USB/Apply bar, delete alert. |
| `LightingKeyboardStage.swift` | Physical keycap `KeyboardCanvas` (`TimelineView` animated for Solid/Effect), interactive `PerKeyKeyboardView` (drag paint, hover, eraser) and `MiniThemePreview`. |
| `LightingStudioInspector.swift` | Context inspector for Solid / Per-key / Effect controls (colour wells, hex fields, swatches, level-meter sliders, effect list, per-key tools, gradients). |
| `StudioTheme.swift` | Shared semantic light/dark tokens (dynamic `NSColor` providers), colour bridging, level-meter `StudioSlider`, segmented control, swatch, inspector group, toggle and button styles. |
| `AppAppearance.swift` | User-selectable appearance (System / Light / Dark, default Dark), UserDefaults key `appearance`, `NSAppearance` mapping. |
| `LightingStudioWindowController.swift` | Single window "K10 Studio — Lighting Studio" (1280 × 800, min 1140 × 700) hosting the SwiftUI view; follows the app appearance and releases itself on close. |
| `HFDProbe.swift` | CLI diagnostics (`--hfd-probe`, `--hfd-yellow`, `--hfd-effect`, `--hfd-test-key`), logged to `/tmp/k10-hfd-probe.log`. |
| `StatusMenuController.swift` / `AppDelegate.swift` | **Lighting Studio** (⌘L) menu item and window wiring; battery logic unchanged (cable mode shows the Bluetooth reader disconnected, as before). |

The USB lighting path never touches the Bluetooth keyboard device; writes only occur on
the USB HFD interface when the user presses Apply. `USBKeyboardMonitor` and
`LightingWriter` are independent of the battery reader and Keep Awake controllers.

Tests: `app/Tests/K10BatteryCoreTests` covers the pure core (including the physical K10
key frames, bounds/overlap/hit-testing and last-seen state-machine tracking);
`app/Tests/K10BatteryTests` depends on the `K10Battery` executable and covers
`LightingStudioModel` (Apply gating on USB presence, one write at a time, failure/retry,
theme add/duplicate/select/delete, mode switching keeps all configs, per-key editing,
persistence and corrupt/legacy file fallback, result auto-dismiss), `LightingPreview`
(all effects, Solid scaling, direction/speed) and last-seen persistence seeding, using
`FakeLightingWriter` / `FakeUSBMonitor` — no USB/IOKit access.

## Feature modules (added 2026-12-24)

`K10BatteryCore` (pure, tested): `LiveBattery` (zero-drop live % guards/payloads, see
`docs/battery-monitor.md`), `CapabilityState` (`LiveRefreshStatus`/`LiveReadFailureKind`),
`BatteryAlertPolicy` (20%/10% alerts, +5% hysteresis, once per discharge),
`BatteryHistory` + `BatterySparkline` + `BatteryDrain` (24 h window, 30 min minimum span,
positive drain only, rejected charging-inflated upward jumps with persisted discontinuity),
`IdleRefreshGate` adaptive threshold
(2 min at ≤25%, else 5 min), `DisconnectNotificationPolicy` (opt-in, 60 s delay, once per
episode), `AsleepPolicy` (connected + idle ≥ auto-sleep timeout), `MenuBarDisplayMode`
(icon+percent / percent / icon / none), `AutoSleepSetting` (10/20/30 min, never) and
`KeepAwake` (K10 fingerprints, guard evaluation, byte writes, planned-writes/readback and
post-restart verification).

`K10Battery` shell: `BatteryLiveReader` (feature 0x71/0x72 live percentage with guards,
read-only), `BatteryNotifier` (UserNotifications: low-battery + disconnect
notifications, `Refresh Now` action, foreground banners, Focus respected via default
interruption level), `KeepAwakeController` (separate `IOHIDManager`, main-thread
non-blocking steps: connect → version query → guard reads → planned 1–2 byte EEPROM writes
→ readback → restart → reconnect verification), `SettingsWindowController`/
`SettingsStore`/`SettingsView` (Studio-styled settings window: Notifications, Menu Bar,
Keyboard, Appearance System/Light/Dark) and `AppAppearance`, and `StatusMenuController`
(display modes including hidden/None, sparkline menu item, auto-sleep status line in the
top status block; the Auto-sleep setting itself lives in Settings). Reopening the app
(`applicationShouldHandleReopen`) opens Settings, which is the way back when the menu
bar item is hidden; Settings has an explicit Done button (Return) that closes the window
and reopens the main menu (Esc closes it too).

### Refresh state machine (live-read first)

`idle → awaitingLiveRead(deadline, fallback) → [liveReadSucceeded ⇒ publish + idle]` or
live-read failure/timeout → fallback: `.refreshCommand` sends the verified `B2 30` refresh
(manual/idle), `.readBattery` does the plain stored-report read (connect; never `B2 30`),
`.none` returns quietly to idle (periodic / menu-open auto refresh; never `B2 30`). The
legacy `awaitingAck → awaitingReconnect/pendingReconnect → awaitingRead → idle` path is
unchanged as the fallback. Triggers: attach/connect, periodic auto every 60 s while
connected (shortened to 30 s when the last verified percent is ≤20%), menu open (the open
menu rebuilds when the async live result updates the context), manual Refresh Now, and
the legacy idle-gated trigger (which only matters when the live read fails). Manual
Refresh Now and auto refresh are instant and drop-free when the live guards match, and
connect shows the fresh live percentage immediately. The idle/awake/backoff hooks protect
only the `B2 30` fallback path. Live capability/freshness shows `liveRefreshStatus`
(`unknown`/`live`/`unsupported`/`failed`) and `lastReadWasLive`; entering a fallback read
clears a prior `.live` status and fallback reads are marked non-live so they never look
like live readings. The verified connected menu state shows `Updated: <relative age>` plus
the voltage-estimate caveat and passive capability notes; the unverified "Last known/Last
seen" lines remain. USB cable mode shows an explicit unavailable state. The disconnected
"Last seen" line uses `lastSeenAt` (last attach/detach/activity/read) rather than the
battery-read time `updatedAt`, and is persisted as `lastSeen` in UserDefaults (migrating
from `lastUpdated` on older installs).

### Keep Awake operation states

`idle → connecting → versionQuery → guardCheck → (plannedWrites empty ⇒ done, unchanged) →
enabling → writing (1–2 single-byte 0x74 writes) → readback → restarting → reconnecting
(≤45 s, 0.3 s polls) → verifying → done` or `failed(reason)`. Readback requires the EEPROM
window to equal the pre-write window with exactly the planned writes applied; any other
change stops before restart. After restart, verification requires the same serial, the
exact version reply, all fingerprints/guards, the live state representing the requested
setting, and the window equal to before+writes. Verification mismatches are retried only
by polling until the 45 s deadline; the write itself is never retried automatically. The
operation is serialized with battery refresh (`isBusy` blocks manual/idle refresh and the
idle gate is paused while the confirmation dialog is open). Idle refresh remains disabled
while the operation runs.

### Notifications & hooks

- `hidReaderBatteryReadSucceeded` (verified read) → persist last known → record history →
  `BatteryAlertPolicy.observe` → `BatteryNotifier.postBatteryAlert`.
- `notifier.onAuthorizationChange(true)` → evaluate the current verified percent so a
  low reading observed before permission was granted still alerts.
- `tick` → `DisconnectNotificationPolicy.tick` → `postDisconnect` after 60 s detached;
  attach removes any delivered disconnect notification.
- `render` → `AsleepPolicy.state` using cached Keep Awake state (auto-sleep flag + timer
  mode from the last read-only query) → `BatterySnapshot.isAsleep` → menu note.
- `KeepAwakeController.readState` runs read-only on attach (0.8 s later) and on opening
  Settings; the toggle is confirmation-gated and disabled while disconnected/refreshing.

## Release packaging and distribution

- `scripts/package.sh` builds `app/build/K10 Studio.app`, copies it with an `/Applications`
  symlink into a staging folder, creates `dist/K10-Studio-<version>.dmg` with `hdiutil`
  (`UDZO`), signs the DMG, and writes `K10-Studio-<version>.dmg.sha256`.
- Signing uses `SIGN_IDENTITY`: ad-hoc (`-`) or Apple Development locally by default;
  `Developer ID Application…` adds hardened runtime + timestamp and, when
  `NOTARY_APPLE_ID` / `NOTARY_TEAM_ID` / `NOTARY_PASSWORD` are present, runs
  `notarytool submit --wait`, `stapler staple/validate`, and `spctl` assessment.
- `REQUIRE_NOTARIZATION=1` / `--require-notarization` fails if notarization prerequisites
  are missing; otherwise an ad-hoc/development DMG is produced with a warning.
- `.github/workflows/ci.yml` is read-only: tests, app-store build/test, packages the ad-hoc
  DMG and uploads `dist/*.dmg` + `dist/*.sha256` as artifacts.
- `.github/workflows/release.yml` runs only on `v*` tags with `contents: write`. Its
  signing secrets are all-or-nothing (`DEVELOPER_ID_P12_BASE64`,
  `DEVELOPER_ID_P12_PASSWORD`, `NOTARY_APPLE_ID`, `NOTARY_TEAM_ID`, `NOTARY_PASSWORD`):
  none set → publish ad-hoc DMG with a visible “not notarized” release note; any set but
  incomplete → fail before publishing; all set → import cert into a temporary keychain,
  run notarization-required packaging, clean up the keychain, and publish the notarized
  DMG + checksum.
- Docs/screenshots live in `README.md` and `docs/images/` (`menu.png`, `settings.png`,
  `lighting-studio.png`); `SECURITY.md` covers private vulnerability reporting.
