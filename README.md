# K10 Battery

A tiny macOS menu bar app that shows the battery level of the **Keychron K10
(K10-J1, original 2021, Bluetooth)** and registers it with macOS so it appears in
**Control Center → Batteries / the system Batteries widget** alongside your mouse
and AirPods.

No firmware changes, no flashing, no network code, no keystrokes read or stored.

## How it works

- Reads the keyboard's HID **Battery Strength** field (input report 3) via IOKit.
  On stock firmware that value is **frozen between power-ons** (it only gets
  refreshed when the Bluetooth module boots).
- Keeps it fresh with the vendor's **`B2 30`** output report — the same
  "Rebooting Device" command the official OTA tool sends. The module
  acknowledges (`B1 30 01`), reboots itself ~5.6 s later, drops the Bluetooth link
  briefly and reconnects automatically (~0.4 s observed while the keyboard is
  awake). The next read returns a freshly measured percentage.
- Refresh triggers (never during active use — the ~5.6 s module reboot fuse after
  the ack cannot be cancelled, so a mistimed refresh would drop keys):
  - **Refresh Now** in the menu (always available while connected; user-initiated).
  - **Idle refresh:** once you have been completely idle (no keyboard or mouse input
    system-wide) for 5 minutes, the session is unlocked, and the keyboard is awake
    (last activity/attach within 8 min), one refresh runs. Any input resets the idle
    timer, so typing always defers it.
  - No timer-based refresh while you are using the Mac, and none on connect/launch.
- **Why not while locked:** macOS denies HID output reports to the keyboard while the
  screen is locked (`kIOReturnNotPermitted`), so lock-time refresh is suppressed and
  such an error is deferred without marking a failure.
- **Refresh latency:** ~10.6 s when the keyboard is awake (0.2 s ack, 5.6 s fuse,
  0.4 s reconnect, 4.6 s first read after module boot). If the keyboard has auto-slept
  (manual: 10 min idle), the module waits for a key press before reattaching, so
  automatic refresh is gated on the keyboard being awake.
- **Connect/disconnect hooks:** when the keyboard connects (e.g. turned on) the app
  performs a plain `GetReport(3)` read — no refresh command, no blip. The keyboard
  measures its battery at power-on, so that value is fresh. On disconnect the menu
  value dims and the Batteries entry is withdrawn after a 10 s grace.
- The app tracks keyboard HID activity timestamps (report IDs 1/2/12/17; content
  never inspected) to know whether the keyboard is awake (last activity/attach
  within 8 min, inside its 10-min auto-sleep window).
- Registers an accessory power source (`IOPSCreatePowerSource`) so macOS shows the
  keyboard in its Batteries surfaces and `pmset -g accps`.
- Nothing is shown as current or published to macOS until a refresh has verified
  it; before that a persisted last-known value is shown dimmed only.

## Requirements

- macOS 14+, Apple Silicon or Intel.
- Keychron K10-J1: VID `0x05AC`, PID `0x024F`, transport `Bluetooth`.
  Not for K10 QMK V2 / Pro / Max / HE.
- **Input Monitoring** permission (System Settings → Privacy & Security → Input
  Monitoring → **K10 Battery**), needed to read the Bluetooth keyboard's HID reports.
- Build: Xcode / Swift toolchain (the build script uses
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`).

## Build & install

```sh
./app/build.sh              # builds app/build/K10 Battery.app, signs with Apple Development identity
./app/build.sh --install    # also copies to /Applications/K10 Battery.app
open "/Applications/K10 Battery.app"
```

On first launch macOS opens the Input Monitoring pane; enable **K10 Battery**
(accept *Quit & Reopen* if prompted). The menu bar item then shows the battery
icon and percentage (red at ≤20%). Click it for status, updated time, **Refresh
Now**, **Launch at Login**, and **Quit**.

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
- No battery history, notifications, or custom WidgetKit widget in v1.
- Only the `B2 30` vendor command is ever sent; nothing is flashed.
