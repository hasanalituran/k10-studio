# K10 Battery — native macOS battery display for the Keychron K10 (K10-J1)

Date: 2026-12-24
Status: Approved; amended by rev 4 (2026-12-24): lock-time refresh removed because macOS denies HID writes while locked; automatic refresh is now idle-based (system-wide HID idle ≥ 5 min, unlocked, keyboard awake) with `refreshDeferred` for environmental errors. See docs/architecture.md and docs/states.md.

## Intent

The user has the original Keychron K10 (K10-J1, 2021) and wants the battery level
**up to date** on macOS — in the menu bar and in the system Batteries widget / Control
Center → Batteries — without pressing Fn+B or power-cycling the keyboard. They asked
for official docs and community repos to settle whether firmware changes are needed.
They explicitly require a *confirmed working way to read fresh battery regularly*
before any app is built.

The previous version of this design assumed HID reads were enough. A live probe showed
they are not (the value freezes between keyboard power-ons), so the user paused the
design. This revision adds a verified software refresh mechanism found afterwards.

## Verified findings (live probes on this Mac, macOS 27.2.1, arm64)

### Device

- Connected over Bluetooth Classic HID as **"Keychron K10"**, VID `0x05AC`,
  PID `0x024F`, BT address `DC:2C:26:D1:3C:D6`, Bluetooth firmware `1.0.6`,
  HID transport `Bluetooth`.
- Original **K10-J1 (2021)**, not K10 QMK V2 / Pro / Max / HE:
  - no K10 V1 board in Keychron's official QMK firmware repo;
  - official K10 V1 firmware (2021) and BT OTA `K10_OTA_V01.06` are stock-only; the
    installed BT firmware is already `1.0.6`;
  - main MCU is a Sonix SN32F24xB (closed firmware); the Bluetooth module is a
    Cypress/Infineon CYW20730A2 running the 14.9 KB OTA patch image over its ROM.
- No firmware change is needed for the chosen approach; none is practical.

### HID battery field (stale until refresh)

- The HID report descriptor declares Report ID `3`: Generic Device Controls
  (`0x06:0x20`) Battery Strength, 1 byte, logical 0–100.
- `IOHIDDeviceGetReport(device, kIOHIDReportTypeInput, 3)` returns
  `03 <percent> dc 2c 26 d1 3c d6` (8 bytes; report ID, percentage, then the BT
  address). `IOHIDDeviceGetValue` on the Battery Strength element returns the same
  percentage.
- This value is **stored in the Bluetooth module and frozen** between refreshes:
  charging for 10+ minutes, typing, Fn+B, direct gets and Bluetooth-only reconnects
  never changed it (stayed 10%). The keyboard's own Fn+B gauge is live (was red,
  ≤30%, while the HID value still said 100% before a power cycle).
- macOS itself shows nothing for the keyboard (no `Battery Level:` in System
  Settings, nothing in `pmset -g accps`).

### Verified software refresh (new)

- Output report **`B2 30`** — the official iTon/Keychron OTA tool's final
  "Rebooting Device" command, 42-byte report `[0xB2, 0x30, 0…0]` — is accepted in
  normal use. Sent with `IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0xB2,
  cmd, 42)` → `kIOReturnSuccess`.
- The module replies with an input report **`B1 30 01 00 …`** (42 bytes) within
  ~30 ms, then **the Bluetooth module reboots**: IOHID detaches **~5.6 s** after the
  ack.
- When the keyboard is awake it **re-attaches automatically ~0.4 s after detaching**
  (measured 0.41 s; no key press, no switch flip, no key/consumer reports received).
  The first `GetReport` after re-attach can block ~4.6 s; subsequent reads are fast.
- After re-attach the percentage is **fresh**: stale 10% → 56% → 72% → 75% as the
  battery charged (the keyboard's voltage-based gauge reads high while charging).
- If the keyboard has auto-slept (10 min idle), the rebooted module did **not**
  auto-reattach for 6 minutes until the user interacted. So automatic refresh must
  only run while the keyboard is awake (checked via last HID activity); a pending
  refresh simply completes on the next attach.
- Repeating the command worked twice cleanly (07:42 and 07:51 UTC). The main MCU
  state (backlight etc.) is untouched; the pairing stays intact.

### Host environment

- macOS 27.2.1 arm64, Xcode 27.3 (`/Applications/Xcode.app`), Swift 6.4.
- Apple Development identity `Apple Development: hasanalituran9@icloud.com
  (2A3T9M378G)`, team `9QMM2XD9X8`; the probe kept its Input Monitoring grant across
  rebuilds signed with it.
- Input Monitoring is required for `IOHIDManagerOpen`/reads on this keyboard
  (otherwise `0xe00002e2`). No Bluetooth permission is needed (no CoreBluetooth).
- Accessory power source publishing works via IOKit SPI `IOPSCreatePowerSource` /
  `IOPSSetPowerSourceDetails` / `IOPSReleasePowerSource` (proven by community
  projects on macOS 27.2).
- Community/Codex research (repos: ljbergmann/k10-battery, bkovacev/keychron-macos,
  sebflorent/keychron-battery-monitor, OnFireByte/k6qmk, and the user's preserved
  `tinkering/keychron-k10-battery-monitor` investigation) confirms no host-only
  refresh path exists and no safe CYW20730 firmware patch is known.

## Goals

- Show the keyboard's battery percentage in the menu bar and register it as an
  accessory power source so it appears in the system Batteries widget and Control
  Center → Batteries while connected.
- Keep readings fresh using the verified refresh command, without interrupting
  typing: automatic refresh (idle-gated) plus a manual **Refresh Now**.
- Be truthful about state: connected / refreshing / reconnecting / disconnected,
  percentage with last-updated time; greyed last-known value when disconnected.
- Survive rebuilds (stable bundle ID + Apple Development signing keeps Input
  Monitoring granted).

## Non-goals / anti-goals

- Never flash, patch or OTA the keyboard firmware; never send any vendor command
  other than the verified `B2 30` refresh.
- No custom WidgetKit extension or Control Center controls in v1 (system Batteries
  widget/Control Center via the power source is the integration).
- No charging flag, low-battery notifications, history chart or drain estimate in
  v1. The HID field is percentage only and the gauge is voltage-based (inflated
  while charging).
- No USB/cable-mode battery reading (no telemetry there); Bluetooth transport only.
- Not for other Keychron models; personal use, not sandboxed/notarized.
- Never log or store keystrokes; never seize the keyboard; never auto-refresh while
  the user is actively typing or when the keyboard is likely asleep.

## Approaches considered

1. **Passive HID read only (rejected):** value freezes at power-on; unacceptable to
   the user.
2. **Firmware patch (rejected):** closed Sonix main firmware and CYW20730 ROM-based
   Bluetooth firmware with no public SDK/symbols; only official BT flasher is a
   Windows updater; brick risk. Not needed now.
3. **HID read + vendor `B2 30` module refresh (chosen):** verified working on the
   live unit; brief Bluetooth blip; software-only.
4. **Surfaces:** menu bar + accessory power source (chosen); custom widget deferred.

## Design

### Product shape

- App **K10 Battery**, bundle id `dev.hasanalituran.k10battery`, installed at
  `/Applications/K10 Battery.app`; menu bar only (`LSUIElement`, no Dock icon).
- SwiftPM package under `app/` (core logic + executable + tests), assembled into an
  `.app` by `app/build.sh`, signed with the Apple Development identity. No Xcode
  project, no sandbox.
- Info.plist: LSUIElement, minimum macOS 14.0, NSPrincipalClass NSApplication.

### Battery source and refresh state machine (`HIDBatteryReader`)

- `IOHIDManager` matches VID `0x05AC` + PID `0x024F` + transport `Bluetooth`
  (and product "Keychron K10" guard). Input Monitoring flow as the probe: check
  access; if missing, request, open the Input Monitoring settings pane once, poll
  every 1 s until granted; menu shows "Grant Input Monitoring…".
- **Freshness gate:** a percentage is shown as current and published to macOS after
  any successful read **in the current connected session** — either the plain read
  done on connect, or the read taken after a `B2 30` refresh cycle. A persisted
  value from a previous connection is shown dimmed only until the connect read
  completes and is never published. If the keyboard is detached while a refresh is
  pending, the app simply waits for it to reconnect and completes the refresh then
  — no "press a key" prompt is shown.
- Read: `IOHIDDeviceGetReport(device, kIOHIDReportTypeInput, 3)`, parse
  `[0x03, percent, …]` (also accept `[percent]` / `[0x03, percent]` short forms;
  reject outside 0–100). All HID reads and `SetReport` calls run on a background
  serial queue; results hop to the main actor. Only one read/refresh at a time.
- Activity tracking: input-report callbacks for report IDs 1, 2, 12, 17 update
  `lastActivityAt` only (counts/timestamps; content never inspected, logged or
  stored). Report ID `0xB1` replies are inspected only for the `B1 30 01` refresh
  ack. Report ID 3 updates the percentage. `isKeyboardAwake(at:)` is true while the
  latest of `lastAttachAt` / `lastActivityAt` is within 8 min (inside the keyboard's
  10-min auto-sleep window).
- **Connect/disconnect hooks:** every attach (keyboard powered on, cable mode back,
  wake/reconnect, or completion of our own refresh) starts a plain `GetReport(3)`
  read — **no `B2 30` is sent on connect or on app launch**. The keyboard measures its
  battery at power-on, so a connect after power-on already reports a fresh value;
  an attach that completes a pending refresh reads the fresh post-refresh value.
  Detach marks the device away and schedules the 10 s grace below. Keyboard
  auto-sleep does not detach in practice.
- **Refresh Now (manual)** and **away refresh** share one refresh state machine:
  1. Guard: matched device attached, phase idle. Away additionally requires: not
     within 120 s of a failure, keyboard awake, and the user provably away (below).
     Manual is never gated by backoff or away-ness.
  2. Send output report `B2 30` (42 bytes, `[0xB2, 0x30, 0…]`, report ID `0xB2`).
     `SetReport` failure → `refreshFailed` (see failure rule).
  3. Expect ack `B1 30 01` within ~3 s (input callback). Failure → `refreshFailed`.
  4. Expect detach then attach within 20 s. This detach is expected (see Power
     source). If no attach by timeout → pending refresh; stop sending commands and
     wait silently — the next attach completes it with a read. No prompt is shown.
  5. After the attach caused by the refresh, retry `GetReport(3)` up to 5 times over
     ~10 s (the first call can block ~4–5 s during module boot). Success → update
     percentage, `updatedAt`, `lastRefreshAt`, clear failure/backoff, publish the
     power source, return to idle.
- **Failure rule (ack/send failure or read retries exhausted):** back to idle with
  `failure`; keep the last value and its timestamp (or the dimmed persisted value if
  none). An existing power source entry stays as-is if the device is still attached;
  a new/withdrawn entry is not created on failure. The 120 s backoff blocks only the
  away trigger; manual Refresh Now is never blocked (only by no device/in-flight).
- **Away refresh (the only automatic trigger):** the 1 s tick treats the user as
  away when the screen is locked (`CGSSessionScreenIsLocked`), the display is asleep
  (`CGDisplayIsAsleep`), or the session is off-console (`kCGSSessionOnConsoleKey`
  false). After the user has been continuously away for **20 s**, if connected, idle
  and the keyboard is awake, send a refresh; mark it attempted for this away period
  (no repeats). Any return before 20 s cancels it. This lets the module reboot while
  nobody can be typing; there is **no timer-based refresh during active use**
  because the module's ~5.6 s reboot fuse after the ack cannot be cancelled and
  resuming typing in that window loses keys.
- **Typing detection:** the app tracks K10 HID activity timestamps (no content) and
  gates away refresh on the keyboard being awake; system-wide idle is also available
  (`IOHIDSystem` `HIDIdleTime`, `CGEventSource.secondsSinceLastEventType`) but no
  idle timer is used, since away-ness is the only guaranteed-safe moment.
- **Launch:** no refresh command; if connected, the attach/start read supplies the
  value; if disconnected, show the persisted last-known dimmed and wait for attach
  (which reads).
- **Detach grace:** on any detach (refresh-caused or not) keep the power source for
  10 s; a reattach within grace cancels withdrawal and completes/restarts the state
  as above. If still detached after 10 s, withdraw the power source and mark
  disconnected; the menu keeps the last value dimmed while a pending refresh keeps
  waiting for the keyboard to return.
- Errors are logged with `os.Logger` (subsystem `dev.hasanalituran.k10battery`);
  no keystroke data is ever logged.

### Power source (`PowerSourcePublisher`)

- Publish only after a successful read in the current connection (connect read or
  refresh read); update on every new read; never publish a persisted value. Keep the
  entry through the brief refresh detach (10 s grace; no flicker in the widget).
  Withdraw after 10 s still detached, on confirmed disconnect, and on quit.
- Details: `Type: Accessory Source`, `Accessory Category: Keyboard`,
  `Accessory Identifier: DC:2C:26:D1:3C:D6`, `Name: Keychron K10`,
  `Current Capacity: <percent>`, `Max Capacity: 100`,
  `Power Source State: Battery Power`, `Is Charging: kCFBooleanFalse`,
  `Is Present: kCFBooleanTrue`, `Transport Type: Bluetooth`, `Vendor ID: 1452`,
  `Product ID: 591`, `Vendor ID Source: 2`, `Low Warn Level: 15`.
- `IOPSPowerSourceID` held as `OpaquePointer` (not a CF object); create once, update
  in place, release on withdraw.

### Menu bar UI (`StatusMenuController`)

- Title: battery SF Symbol + ` " NN%"`; red tint at ≤20% while connected; dimmed
  last-known value (or `—`) while waiting/disconnected; `↻`/unchanged icon while
  refreshing. Tooltip: "Keychron K10 — NN%, updated X ago".
- Menu (rebuilt when opened):
  - "Keychron K10 — NN%" or "Keychron K10 — not connected" / "Input Monitoring needed".
  - "Updated: just now / N min ago" (or "Last seen …" when disconnected).
  - While a refresh is in flight: "Refreshing battery…" (disabled). When the
    keyboard is detached awaiting reconnect there is no extra prompt; the menu
    shows the dimmed last value with its updated time and the pending refresh
    completes when the keyboard reattaches.
  - **Refresh Now** (disabled unless connected and not refreshing).
  - **Launch at Login** toggle (`SMAppService.mainApp`).
  - "Grant Input Monitoring…" only when permission missing.
  - **Quit K10 Battery**.
- Persist last known percentage + timestamp in UserDefaults for display before the
  first read (never published as a current power source).

### Code layout

```
docs/superpowers/specs/2026-12-24-k10-battery-design.md   this document
docs/superpowers/plans/2026-12-24-k10-battery.md          implementation plan (next)
app/
  Package.swift
  Sources/K10BatteryCore/        pure, testable logic:
    BatteryReportParser.swift     GetReport / B1 ack parsing
    RefreshStateMachine.swift     states, events, eligibility/timers (injected clock)
    BatteryState.swift            formatting, icon/tint choice, relative time
    PowerSourceDetails.swift      details dictionary builder
  Sources/K10Battery/            AppKit executable:
    main.swift, AppDelegate.swift, StatusMenuController.swift,
    HIDBatteryReader.swift, PowerSourcePublisher.swift, LoginItem.swift
  Tests/K10BatteryCoreTests/
  Resources/Info.plist
  build.sh
```

### Verification

- Unit tests (`swift test`): parser fixtures (fresh % forms, invalid values, ack
  matches/rejects); refresh state machine transitions (attach read without command,
  send ok, `SetReport` failure, ack success/timeout, detach/attach, read
  success/retry, retries exhausted → `refreshFailed`, reconnect timeout → pending
  reconnect, pending refresh completed by a later attach, away backoff never
  blocking manual, 10 s detach grace, ticks never start a refresh on their own,
  keyboard-awake window, persisted value dimmed until read); power-source details
  (clamping, CFBoolean, identifier/name); title/icon/tint and relative-time
  formatting.
- Build, sign, install to `/Applications`, launch (manual end-to-end):
  - menu bar shows fresh percentage; `pmset -g accps` lists Keychron K10 at that %;
  - Control Center → Batteries and the system Batteries widget show it;
  - **Refresh Now** produces ack → detach/attach (~6 s total) → updated value, and
    the `pmset -g accps` entry persists through the refresh;
  - charging in BT mode for a few minutes → refresh shows the higher percentage;
  - no refresh happens on a timer or while keys are being pressed; locking the screen
    (or display asleep) for ≥20 s triggers one away refresh while away; unlocking
    within 20 s triggers none;
  - keyboard switched off / cable mode → entry withdrawn, menu greyed; switch back →
    re-reads and republishes;
  - rebuild + relaunch keeps Input Monitoring; Launch at Login toggles; Quit withdraws
    the entry.
- Visual widget/Control Center confirmation left to the user if screenshots are not
  available to automation.

## Calls made (check these)

- App name/bundle/install: **K10 Battery**, `dev.hasanalituran.k10battery`,
  `/Applications/K10 Battery.app`; Apple Development signed.
- Refresh command: only `B2 30`; manual Refresh Now stays, plus the automatic away
  refresh (screen locked / display asleep / off-console for ≥20 s, keyboard awake,
  120 s failure backoff for away only). No timer-based refresh during active use.
- Connect/disconnect hooks: attach reads `GetReport(3)` with no refresh command;
  detach dims/keeps value, withdraws the power source after the 10 s grace.
- On refresh the power source stays published through detaches of ≤10 s; it is
  withdrawn after 10 s detached (including a pending refresh waiting for the
  keyboard), on real disconnect, or on quit.
- A pending refresh waits silently for the next attach (no prompt, no repeated
  commands).
- Send/ack failures or exhausted post-attach read retries → `refreshFailed`, last
  value kept, away backoff 2 min, manual retry still available.
- No charging indicator, notifications, history, or custom widget in v1.
- Last-known value persisted for display only (dimmed); power source published only
  after a verified refresh in the current session.

## Left to the builder

Exact Swift concurrency/queues for HID I/O, timer details, menu wording, logging
messages, and test scaffolding. `probe/` is throwaway and not part of the app.
