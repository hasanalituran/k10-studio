# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.0.1] - 2026-12-26

### Fixed

- Stale Input Monitoring after app-signing changes: README/release notes now explain
  clearing `kTCCServiceListenEvent` with
  `tccutil reset ListenEvent dev.hasanalituran.k10battery`, and the status menu offers a
  confirmation-gated **Reset Input Monitoring Permission…** action when permission is
  missing.

### Changed

- CI push runs are limited to `main` with superseded-run cancellation, avoiding duplicate
  `push` + `pull_request` checks on PR branches.
- Repository is public and links point to `hasanalituran/k10-studio`.

## [1.0.0] - 2026-12-26

### Fixed

- Review minor cleanup: auto-sleep picker shows a neutral `—` placeholder while
  unverified, Keep Awake/asleep policy inputs and selection use verified read state only,
  the release workflow removes a temporary `.p12` on failure, and the settings window
  test fixture uses verified auto-sleep state. README Gatekeeper wording clarified.
- Charging-inflated battery history: verified readings more than 1 percentage point above
  the last accepted sample are rejected as charging spikes, a persisted discontinuity is
  recorded, `BatteryDrain` ignores pre-discontinuity samples, and legacy history (including
  the old `68% → 100%` plateau) is sanitized on decode.
- Verified menu now shows reading age (`Updated: …`), a voltage-estimate caveat, and
  passive live-refresh capability notes instead of silently treating stale/fallback readings
  as current. Auto-sleep no longer presents cached EEPROM state as current when the firmware
  is unsupported, unreadable or in USB cable mode. Open menus rebuild when a live refresh
  completes. USB cable mode shows an explicit “battery level unavailable over USB” state.
- “Last seen” in the disconnected menu (and in disconnect notifications) showed the last
  battery-read time (`updatedAt`), which could be hours old, instead of when the keyboard
  was last connected/seen. `RefreshStateMachine` now tracks `lastSeenAt` (updated on
  attach, detach, keyboard activity and successful reads) and the app persists it as
  `lastSeen` in UserDefaults; older installs migrate from `lastUpdated`. Live-read
  success and detach persist the paired percent/updatedAt/lastSeen together; key
  activity throttles `lastSeen` writes to once per 30 s; when percent is unknown the
  menu and notification still show the last-seen time; seeding prefers the newer of
  `lastSeen` and a downgrade-updated `lastUpdated`.
- Studio polish fixes from review: the hex field syncs external colour changes even
  while focused (no stale-text overwrite); the animated keyboard lowers its frame rate
  (12 fps Solid, 24 fps Effect), respects Reduce Motion and releases its window/timelines
  on close; sliders take keyboard arrows and VoiceOver adjustment; swatches are
  labelled; Back and forth preview honours direction; bottom-bar controls keep their
  width at the minimum window size; menu titles in docs/comments match the UI.
- Second review pass: light-mode muted text darkened for readable contrast, palette
  swatches keep a visible border on light surfaces, Settings switches get a darker green
  on-track with a visible off-track outline and native switch accessibility semantics,
  segmented/direction controls expose selected state, menu pickers announce their row
  label and value, `SettingsStore.sync` requires appearance, quit resets and persists
  the last-seen state, persistence/throttle and disconnect-body helpers are tested, and
  CI runs the app-store-flag tests, single-build packaging and uploads the package
  artifact (checkout action bumped to v5).
- Theme loading is bounded: a `themes.json` larger than 1 MiB is rejected without being
  read in full (bounded `FileHandle` read, falls back to starters) and a per-key palette
  with more than 144 entries fails decode, so a huge or corrupt file cannot cause
  unbounded memory allocation.
- Closed the deferred hardening items: `ThemeLibrary` encoding now refuses more than 150
  themes (matching the loader), theme names are capped at 200 characters during editing
  too and `Duplicate` always keeps its " Copy" suffix, standalone `BatteryHistorySample`
  decoding clamps percent and `BatteryDrain.summary` returns a safe fallback instead of
  trapping on non-finite estimates or huge hours, and UserDefaults JSON blobs (history/
  alert policy) are decoded only up to 1 MiB.
- Remaining input sanitisation: `themes.json` decode/encode caps the theme count at 150
  (worst-case library still fits the 1 MiB file cap; `ThemeStore.save` refuses > 150
  themes or > 1 MiB so the app never writes a file its loader rejects), `runs` length at
  2,048 chars and theme names at 200 chars (truncated), clamps negative/>255
  brightness/speed/direction integers on decode/encode and normalises unknown effect
  values to Off; persisted battery history is percent-clamped, date-sorted and capped
  on decode; the studio colour conversion and keyboard-map drag gesture guard
  non-finite/out-of-range values (no `Double`→`Int` traps).
- Stuck floating tooltip after closing the menu: stopped setting
  `NSStatusItem.button.toolTip` (macOS 27.x can orphan that tooltip window on screen,
  especially when the text changes while the menu is open). The same detail remains
  available to VoiceOver as accessibility help; the menu itself shows the full status.
- Any refresh (including manual Refresh Now) now consumes the current idle period, so a
  manual refresh while already idle cannot be followed immediately by a second idle
  refresh.

### Changed

- Project license changed from MIT to the **MIT + No Capture License (MITNC-1.1)** with
  Copyright © 2026 Hasan TURAN; README/docs now describe the project as source-available
  rather than OSI open source.
- Periodic zero-drop live refresh shortens from 60 s to 30 s when the last verified battery
  level is at or below 20% (never uses the `B2 30` fallback on periodic polls). Live-read
  failures now carry capability status (`unsupported` vs temporary failure) and fallback
  reads are marked as non-live.
- Release packaging now produces `dist/K10-Studio-<version>.dmg` with a
  drag-to-Applications layout and `K10-Studio-<version>.dmg.sha256` checksum instead of a
  stale zip. CI uploads the DMG artifact; a separate tag-triggered release workflow
  publishes GitHub Releases and automatically uses Developer ID signing + notarization once
  all signing secrets are configured (all-or-nothing gate).
- Open-source documentation refresh: concise third-party README with real status
  menu/settings/Lighting Studio screenshots, install/Gatekeeper instructions, privacy and
  limitations links, SECURITY.md, and updated contributing/architecture/state/App Store docs.
- Settings window matches the Studio design: shared semantic light/dark tokens, brand
  header, quiet section groups with inset rows, Studio toggle switches, compact menu
  pickers, the same 58 pt footer with hairline and primary Done button. Added an
  **Appearance** section (**System / Light / Dark**, default Dark) persisted in
  UserDefaults and applied app-wide via `NSApp.appearance`, including the status menu
  and alerts. Lighting Studio now has a real light palette (light chrome, white
  keycaps on a soft grey deck, dark primary button) and no longer forces dark.
- Lighting Studio redesigned as **Spotlight Stage**: a charcoal dark three-pane window
  (theme rail with live mini-keyboard previews, centre live stage, context inspector,
  and matching 58 pt footers in the sidebar and main pane). The stage renders the real
  K10 ANSI physical layout (22.75 × 6 key units: F-row groups, 2u Backspace, 1.5u Tab
  and `\`, 1.75u Caps, 2.25u Enter, 2.25u/2.75u Shifts, 6.25u Space, nav cluster and a
  numpad with tall `+`/Enter and wide `0`) instead of an equal-cell grid, with animated
  previews for every Solid colour and all 20 HFD effects; per-key editing paints on the
  physical keycaps. Sliders use a 16-segment level-meter strip. The “Applied ✓” result
  fades after 2.5 s (errors after 5 s) and clears immediately on edit, selection or a
  new apply. Menu items read “Lighting Studio” and “Settings” without trailing ellipses.
- Renamed the app to **K10 Studio**: display/bundle name, app bundle
  (`/Applications/K10 Studio.app`), window/menu strings and docs. The bundle id
  (`dev.hasanalituran.k10battery`), executable target, UserDefaults and Application
  Support folder (`~/Library/Application Support/K10Battery/`) are unchanged so
  themes/settings survive; after the path change Input Monitoring may need re-granting
  and Launch at Login retoggling.
- Settings window: added an explicit **Done** button (Return) that closes Settings and
  reopens the main menu (Esc closes it too); removed the Keyboard section's bottom
  explanatory footnote and its redundant auto-sleep status line (the line now shows only
  while updating, waiting for verification or before the state is read).
- Main menu: status/info lines now draw in the normal menu text colour instead of the
  dimmed disabled style; the read-only auto-sleep state sits in the top status block
  with the battery status, and the Auto-sleep submenu and read-only auto-sleep menu item
  were removed — change auto-sleep in **Settings…**.
- Compact theme file format v2: `themes.json` stores colours as `RRGGBB` hex strings and
  per-key colours as a first-seen palette plus run-length tokens
  (`{"palette":[…],"runs":"0:41 1:103"}`) behind a required `"format": 2` marker
  (~66 KB → a few KB for five themes, still pretty-printed and readable). No v1
  compatibility: old, malformed or unsupported-format files fall back to the starter
  themes.

### Added

- Capability/freshness state in `K10BatteryCore`: `LiveRefreshStatus`/`LiveReadFailureKind`,
  `BatterySnapshot` live-status/last-read fields, `BatteryHistory.discontinuityAt` and
  `dischargeSamples`, adaptive `RefreshConfig.liveRefreshInterval(for:)`, plus cable-mode
  and auto-sleep capability view states with app wiring (`USBKeyboardMonitor` at app level,
  `AppDelegate.liveFailureClassification` / `autoSleepFailureStatus`).
- Source-available release assets: `docs/images/menu.png`, `docs/images/settings.png`,
  `docs/images/battery-widget.png`, `docs/images/notification.png`,
  `docs/images/lighting-studio.jpg`, `SECURITY.md`, and `.github/workflows/release.yml`
  (tag-driven publish with all-or-nothing developer signing secrets).
- `AppAppearance` (System / Light / Dark) with UserDefaults persistence, dynamic
  `StudioTheme` tokens for both appearances, and a rebuilt `SettingsView` using shared
  Studio components. Tests cover appearance defaults/round-trip/fallback, dynamic token
  resolution for light and dark, SettingsStore appearance sync, unknown-percent
  last-seen presentation, back-and-forth direction preview and failure result
  auto-dismiss.
- Lighting Studio presentation modules: physical `K10Layout.keyFrames` /
  `keyIndex(atUnitX:unitY:)`, `LightingPreview` (per-key colour sampling for Solid and
  every EffectCatalog value), `StudioTheme`, `LightingKeyboardStage`,
  `LightingStudioInspector`; tests cover the physical layout (row widths, bounds,
  overlap, hit-testing), every effect's 104-colour output, result auto-dismiss, and
  last-seen tracking/presentation/persistence seeding.
- App icon: charcoal macOS icon tile with a bold white “K10” wordmark for K10 Studio —
  the 1 is an upright battery outline with green charge and a terminal nub, the 0 is a
  full-colour RGB hue ring (`AppIcon.icns`, 16–1024 px, wired via `CFBundleIconFile`).
- App-layer test target `K10BatteryTests` (depends on the `K10Battery` executable)
  covering `LightingStudioModel` through `LightingWriting` / `USBPresenceMonitoring`
  seams and fake writer/monitor: Apply gating on USB presence, one write at a time and
  in-flight double-click, failure/retry, apply with no selection, monitor updates,
  add/duplicate/select/delete, mode switch keeps all configs, paint/erase/fill/gradient/
  randomise/reset, persistence and corrupt/legacy file fallback.
- **Lighting Studio** window (menu **Lighting Studio…**, ⌘L): build colour themes
  (Solid, Per-key custom with palette/fill/gradient/randomise/reset, and the HFD mode
  table — Static, 18 built-in effects and Off — with per-mode
  brightness/speed/direction/colour controls) and push
  them to the keyboard over USB cable mode using the Keychron HFD feature-report
  protocol. Themes (all three mode configs + active mode) auto-save to
  `~/Library/Application Support/K10Battery/themes.json` with five starter themes
  (Yellow, Warm White, Ocean, Sunset, Off); Apply is disabled with a plug-in hint
  while the keyboard is on Bluetooth, where designing still works. No firmware
  flashing; lighting writes are HFD lighting commands only. Verified live on K10-J1:
  static yellow, orange Breathing effect, Esc-red per-key custom, studio apply and
  persistence. Protocol reference: `docs/lighting-studio.md`.
- Core lighting modules: `LightingColor` (hex parsing), `EffectCatalog` (Static + 18
  built-in effects + Off with capabilities), `K10Layout` (6 × 22 key matrix, 104 keys, LED slot mapping from
  OpenRGB MR !1447), `LightingTheme`/`ThemeLibrary`/`ThemeStore`, `ThemeGenerators`
  (fill, gradient, deterministic randomise, clamping) and `HFDProtocol` (22 × 64-byte
  packet builder with golden static-yellow test). App layer: `HFDSession`,
  `USBKeyboardMonitor`, `LightingWriter`, `LightingStudioModel`, `LightingStudioView`
  and `LightingStudioWindowController`; CLI hardware-gate flags `--hfd-effect` and
  `--hfd-test-key`.
- Low-battery notifications: 20% warning and 10% critical alert, once per discharge with
  +5% hysteresis re-arm, Focus-respecting, with a Refresh Now notification action and a
  Settings toggle.
- Adaptive idle refresh: the idle threshold drops from 5 minutes to 2 minutes while the
  last known battery is 25% or below.
- Battery history sparkline (last 24 h, 14-day retention) with a drain estimate
  (`%/h · ~time left`).
- Menu bar display options: Icon + Percent, Percent Only, Icon Only.
- Asleep indicator when the keyboard is connected but idle past its auto-sleep timeout.
- Optional disconnect notification (off by default, 60 s grace so refresh/Keep Awake
  restarts never notify).
- Settings window (⌘,) for notifications, disconnect alert, menu bar display and Keep
  Awake.
- Auto-sleep setting selector: **After 10 minutes / After 20 minutes / After 30 minutes /
  Never (Keep Awake)** in the menu's Auto-sleep submenu and in Settings. Read-only state is
  loaded on connect; changing it is confirmation-gated and writes the keyboard's own
  setting via the vendor maintenance protocol (`0x70` enable, one or two `0x74` single-byte
  EEPROM writes — `0x7e74` sleep on/off, `0x7e76` timer mode `0/1/2` — with readback, `0x75`
  restart) with K10 firmware fingerprints, post-reconnect verification and no automatic
  retry. Verified live on 2026-12-24: Keep Awake ON (`0xaa`) and OFF (`0x55`) confirmed
  from fresh post-reboot reads; reconnect window 45 s because a sleeping keyboard
  reattaches only after waking. Design and evidence: `docs/keep-awake-design.md`.
- Menu bar display option **None**: hides the status item completely (Batteries-widget-only
  use); reopening K10 Studio from Applications/Spotlight opens Settings.
- Settings window polish: compact form with dropdown pickers for menu bar display and
  auto-sleep, status symbol, shorter footnotes.
- EEPROM survey: the module's 255-byte storage map (sleep enable, timer mode, selector and
  three per-Bluetooth-channel 38-byte state records; the app only reads the records).
- Refresh cadence with zero-drop live reads: periodic live refresh every 60 s while
  connected + a live refresh when the menu opens (plus attach and Refresh Now). Auto live
  reads never fall back to `B2 30`; the idle/awake/backoff hooks now only protect the
  `B2 30` fallback path. Removed the "Updated: …" line from the verified connected menu
  state (stale "Last known/Last seen" lines remain for unverified states).
- Removed the transient "Refreshing battery…" menu note (an open menu never re-rendered,
  so the note looked stuck after the menu-open live refresh).
- Auto-sleep restart timeout (keyboard asleep after the restart) no longer shows a modal:
  the menu/Settings show "waiting for the keyboard to wake to verify" and the state is
  confirmed read-only on the next connect.
- Zero-drop live battery refresh: `BatteryLiveReader` reads the ROM battery monitor's live
  percentage (battery object `+0x14`) over feature `0x71`/`0x72` in milliseconds with no
  reboot and no Bluetooth drop, guarded by firmware fingerprints; refresh state machine
  tries the live read first and falls back to `B2 30` (manual/idle) or the plain stored
  report read (connect). `--live-battery` CLI diagnostic.
- New reference doc `docs/battery-monitor.md` (ROM battery monitor reverse engineering,
  zero-drop live read, formula, guards, evidence).
- Read-only `--dump-ram <hex-address> <length>` diagnostic CLI mode (reads RAM, EEPROM and
  the CYW20730 mask ROM through feature 0x71/0x72).
- Research: reversed the ROM battery monitor (`hidd/app/hidbattmonitor.cpp`): timer every
  3000 ms, 8-sample rounded ADC average, percent = (avg − 1545) × 100 / 265 clamped, live
  percentage at battery object `+0x14` (`0x20ca48`), report-on-change flag `config[0x13] = 0`
  on K10 (why HID report 3 is frozen). Verified live: charging while connected raised the
  live byte 68 → 82 → 100 with no reboot while HID stayed at 68. See `docs/research.md`.
- Live-verified timer selection (30 min from Keep Awake = two writes; 10 min = timer byte
  only) and the Settings UI write path.
- Headless `--keep-awake-state`, `--keep-awake-on`, `--keep-awake-off` and
  `--auto-sleep-10|20|30` diagnostic modes for the app binary (results in
  `/tmp/k10-keep-awake.log`).
- Core modules: `BatteryAlertPolicy`, `BatteryHistory`/`BatterySparkline`/`BatteryDrain`,
  adaptive `IdleRefreshGate`, `DisconnectNotificationPolicy`, `AsleepPolicy`,
  `MenuBarDisplayMode`, and `KeepAwake` protocol guards/payloads.
- Protocol research notes for the Bluetooth vendor report `0xB2` command map, the
  `B2 40` get-info reply, the maintenance protocol (feature reports `0x70–0x75`) and the
  USB cable-mode HFD lighting path.
- Expanded `tools/k10-hid-probe` diagnostic modes (`b2`, `get`, `feature-set`) and README.
- Tests: 150 XCTest cases including TearPBT properties for Keep Awake checksum/payloads,
  readback single-byte delta, fingerprint fail-closed, alert hysteresis, disconnect policy
  and sparkline bounds.

## [1.0.0] - 2026-12-24

### Added

- Menu bar app showing the Keychron K10 (K10-J1) battery percentage with battery icon,
  low-battery tint (≤20%), last-updated time, Refresh Now, Launch at Login and Quit.
- Accessory power-source registration so the keyboard appears in Control Center →
  Batteries, the system Batteries widget and `pmset -g accps`.
- Verified `B2 30` module refresh for fresh readings; connect/launch reads use plain
  `GetReport(3)` with no refresh command.
- Away refresh: one refresh after the screen is locked / display asleep / session
  off-console for 20 s while the keyboard is awake. No timer-based refresh during
  active use.
- Input Monitoring permission flow, persisted last-known value, 10 s detach grace.
- `K10BatteryCore` library with parser, refresh state machine, away monitor,
  presentation and power-source details; 73 XCTest tests including TearPBT property
  tests.
- Production repo scaffolding: `Makefile`, `scripts/package.sh`, CI workflow, privacy
  manifest, `--app-store` build flag (compiles out IOKit SPI), docs.
