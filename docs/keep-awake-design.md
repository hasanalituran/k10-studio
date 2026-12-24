# Keep Awake (K10 auto-sleep toggle) — design & approval gate

Status: **IMPLEMENTED & VERIFIED LIVE (2026-12-24).** Every probe before the user-approved
write was read-only (`B2 25` version query and feature `0x71`/`0x72` memory reads). The
approved write test and its results are recorded under "Live verification" at the end.

## Goal

Let the user turn the keyboard's own auto-sleep on or off ("Keep Awake") from the menu bar.
Keep Awake ON means the keyboard stays awake; it drains the battery faster. The setting is
stored in the keyboard's Bluetooth-module EEPROM and survives power cycles. It is the same
setting the `Fn+S+O` key combination changes on the keyboard.

## Hardware / firmware under test

- Keychron K10 (K10-J1, ANSI US), Bluetooth module Cypress CYW20730A2.
- Firmware ID: `ITCFDsc"F.20730A2.SFKKHD009.K10_OTA_V01.06` (Keychron OTA file
  `K10_OTA_V01.06.hex`, SHA-256 `d1f6dbb69609166011adaf8cc6f84eae6f3a9cd5ca7805d71315674322990c22`).
- Live version reply: `b1 25 05 0a c0 02 "20191025"`.
- Device: VID `0x05AC`, PID `0x024F`, transport Bluetooth, serial `DC:2C:26:D1:3C:D6`
  (the design requires a non-empty serial and the same serial after the restart).

### K10 vs K2 protocol reference

The K2 project (`wretchedworm/keychron-k2-battery-sleep`, firmware 1.08 / 20210820) uses
the same maintenance object layout (same vtable `0x206794`, same feature IDs `70..75`,
same dispatcher at `0x2066a4`). K10 differs in the firmware-specific values:

| Item | K2 (1.08) | K10 (V01.06) |
| --- | --- | --- |
| Version reply | `b1 25 08 0a c0 03 "20210820"` | `b1 25 05 0a c0 02 "20191025"` |
| Live sleep byte | RAM `0x20a359` (static) | app-object `+0x124`, reached via global pointer at `0x200414` (currently `0x20c86c`, so live byte `0x20c990`) |
| App-object vtable | n/a | `0x208d5c` (constructor sets `0x208bf8`, caller replaces it with `0x208d5c`) |
| Saved sleep byte | EEPROM `0x7ebf` (offset `0xbf`) | EEPROM `0x7e74` (offset `0x74`) |
| Sleep-timer mode | unknown | EEPROM `0x7e76` (`0`→10 min, `1`→20 min, `2`→30 min) |
| EEPROM region | base `0x7e00`, size `0x1ff` | base `0x7e00`, size `0xff` |
| Toggle code fingerprint | `0x207b88` (32 B) | `0x206ebe` (32 B, sleep on/off handler) |
| Initial factory state | `live = 0x55`, EEPROM = `live` | `live = 0x55`, EEPROM `0x7e74 = 0x00` (unset → default ON) |

### Meaning of values

- `0x55` = auto-sleep **ON** (keyboard sleeps after the configured idle timer, default 10 min).
- `0xaa` = auto-sleep **OFF** = **Keep Awake**.
- EEPROM `0x00` = never saved; boot code turns any value other than `0x55`/`0xaa` into `0x55`.

## Evidence collected (read-only, live + static)

All of the following were read from the live keyboard and match the OTA image:

| Guard | Address | Expected bytes / value |
| --- | --- | --- |
| Version reply | output `B2 25` (42 B) | first 14 bytes `b1 25 05 0a c0 02 32 30 31 39 31 30 32 35` |
| Dispatcher code | `0x2066a4` (32 B) | `7c b5 15 46 1c 46 dd e9 06 23 03 2d 0e d1 06 79 a6 42 0d d0 46 79 a6 42 0a d0 c6 79 a6 42 07 d0` |
| Sleep handler code | `0x206ebe` (32 B) | `94 f8 24 01 aa 28 63 d0 aa 20 84 f8 24 01 01 22 74 21 18 46 10 f6 12 fb 4e e0 94 f8 24 01 55 28` |
| Sleep-setting boot read | `0x206b34` (32 B) | `70 b5 04 46 fa f5 29 fd ad 4d 00 21 68 6a 01 f0 09 f9 01 22 74 21 04 f5 92 70 10 f6 b1 fc 94 f8` |
| Config flags | `0x205e10` (4 B) | `(config[0] & 0x7f) >> 4 == 1` (live `11 07 02 0e`) |
| Storage base/size | `0x200a02` (9 B) | le32(vs+1) == `0x7e00`, le32(vs+5) == `0xff` (live `40 00 7e 00 00 ff 00 00 00`) |
| Selector | `0x20101c` (1 B) | `0xa0` |
| Callbacks | `0x201858` (24 B) | all zero |
| Maintenance singleton | `0x2005c0` (4 B) | aligned pointer in `[0x20b000, 0x210000-32]` (live `0x20cb1c`) |
| Maintenance object | pointer (32 B) | le32(+0) == `0x206794`, +4..+9 == `70 71 72 73 74 75`, le32(+12) == 0, le32(+16) == 0, [20] == 10, [21] == 0, [30] == 0 |
| Maintenance vtable | `0x206794` (28 B) | `a5 66 20 00 45 25 00 00 59 26 00 00 a5 26 00 00 c7 26 00 00 2b 27 00 00 79 27 00 00` |
| App-state object | pointer at `0x200414` (4 B) | aligned pointer in `[0x20b000, 0x210000-0x168]` (live `0x20c86c`); le32(+0) == `0x208d5c` |
| Live sleep byte | app object `+0x124` (1 B) | `0x55` or `0xaa` (live `0x55`) |
| Saved sleep byte | EEPROM `0xff007e74` (1 B) | `0x00`, `0x55` or `0xaa`, consistent with live byte (see below) |

EEPROM window read: `0xff007e70` (32 B). Byte 4 is the sleep setting (`0x7e74`), byte 6 the
timer mode (`0x7e76`). Live window: mostly zero, `0x7e74 = 0x00`, `0x7e76 = 0x00`,
`0x7e71 = 0x08`.

Consistency rule for the pre-write state:

- `live == 0xaa` → EEPROM `0x7e74` must be `0xaa` (Keep Awake saved);
- `live == 0x55` → EEPROM `0x7e74` must be `0x00` (factory default) or `0x55` (saved ON);
- any other combination is rejected (fail closed).

## Write sequence (only after explicit approval)

All writes go through the vendor maintenance protocol on feature reports; nothing is
flashed and no firmware is modified. Serialize with battery refresh (single maintenance
operation at a time, same HID connection/serial; pause idle refresh while mutating).

1. **Preconditions** (all read-only, any failure aborts before enabling):
   - single matching device (VID/PID/transport "Bluetooth"), non-empty serial; remember it;
   - version query returns the exact K10 version reply;
   - all fingerprints and guard reads in the table above match (including app object
     vtable, live byte valid, EEPROM consistency rule);
   - `live == desired` → nothing to do (already in the requested state).
2. **Enable maintenance protocol**: `SetReport(feature, 0x70, [0x70], 1)`.
3. **Write exactly one EEPROM byte**:
   `SetReport(feature, 0x74, [0x74, 0x74, 0x7e, 0x00, 0x00, 0x01, 0x00, desired, checksum], 9)`
   where `checksum = (-sum(first 8 bytes)) & 0xff` (`0xef` for `0xaa`, `0x44` for `0x55`).
   Address bytes are the little-endian EEPROM address `0x00007e74`.
4. **Readback**: read `0xff007e70` (32 B) and require byte 4 == desired and all other 31
   bytes identical to the pre-write window. If this fails → stop, report
   `verificationFailed`; do **not** retry automatically.
5. **Restart module**: `SetReport(feature, 0x75, [0x75, 0, 0, 0, 0, 0, 0, 0x8b], 8)`. The
   acknowledgement may be lost; success is never inferred from this call.
6. **Wait for reconnect** (up to 45 s, polling every ~0.3 s; same serial only). A wake
   keyboard reattaches in a few seconds; when the keyboard was asleep at restart time the
   module waits for a key press (observed ~47 s after the restart command; the app also
   re-checks the state read-only on the next attach). Once reconnected:
   - version query exact match;
   - guard fingerprints still match (module rebooted into the same firmware);
   - app object pointer at `0x200414` → vtable `0x208d5c`; live byte `+0x124 == desired`;
   - EEPROM window: byte 4 == desired, all other bytes identical to the pre-write window.
   Success only if all checks pass. Otherwise report `verificationFailed` with the last
   observed values; no automatic retry. (Re-reading later is safe and can confirm.)
7. **HID object handling**: after `0x75` the device detaches and reattaches; the controller
   closes the old `IOHIDManager` and opens a new one for verification, and the normal
   battery reader reattaches. Battery snapshot after restart is read via plain report 3.

Timeout: once step 2 starts, an uncertain outcome is reported as failure and never retried
in the same operation. A reconnect timeout after a successful readback means the keyboard
is probably asleep (the setting is already saved; the attach handler re-verifies it
read-only when the keyboard comes back). A manual retry is allowed only
after read-only verification shows the state did not change.

## Failure / risk analysis

- **Single-byte EEPROM write with checksum + readback** — no code injection, no firmware
  replacement, no erase. The same protocol is proven on the K2 hardware.
- **Wrong write routing would be caught by readback**: if the EEPROM window does not show
  exactly the one expected byte change, we do not restart and report failure. The device
  keeps running on unchanged RAM state; the EEPROM byte may or may not have changed.
- **Power loss between write and restart** is harmless: the stored byte only takes effect
  on the next module boot.
- **Timer mode byte** (`0x7e76`) is never written and is verified unchanged by the
  neighbors check.
- **Bluetooth drop / lost ack** during restart: handled by "success is only fresh
  readback"; the operation reports failure and can be re-checked read-only.
- **Battery drain trade-off**: Keep Awake ON disables the keyboard's 10-min auto-sleep;
  the app's UI will state that it drains the battery faster. The host app never sends
  keep-alive HID traffic (Option B fallback stays unimplemented unless this is rejected).
- **Warranty/consumer risk**: the write uses the vendor's maintenance protocol with
  fingerprint checks, same class of action as pressing `Fn+S+O`, but through the host.
  Fail-closed guards refuse any firmware that does not match the analyzed build.

## Implementation plan

- **Core (pure, unit-tested)**: `KeepAwakePolicy` / payload builders / guard evaluation over
  injected memory-read results, and a `KeepAwakeStateMachine` (idle → checking → enabling →
  writing → readback → restarting → reconnecting → verifying → done/failed) with explicit
  effects so hooks and tests cover every branch. TearPBT properties for checksum, payload,
  readback (single-byte delta), and fail-closed on any guard mismatch.
- **App**: `KeepAwakeController` using `IOHIDDeviceSetReport` / `GetReport` feature
  reports + `B2 25` version query; menu item checkbox "Keep Awake" with confirmation dialog
  before the first write; status text for auto-sleep timer (10/20/30 min from `0x7e76`);
  disabled when keyboard is disconnected or unsupported.
- **Verification**: unit tests with fake memory (no device), then after approval:
  1. read-only probe: state report shows `sleep on`, live `0x55`;
  2. toggle Keep Awake ON: write `0xaa`, readback, restart, verify `live == 0xaa`,
     `EEPROM 0x7e74 == 0xaa`; optional physical check that the keyboard does not sleep
     (long idle is slow, so rely on the flag + user can confirm over time);
  3. toggle back OFF: write `0x55`, restart, verify `live == 0x55`, EEPROM `0x55`.
  Report actual results; if anything is unexpected, stop and leave the keyboard in a
  verified state.


## Live verification (2026-12-24)

Approved by the user and executed through `KeepAwakeCLI` (`--keep-awake-on` /
`--keep-awake-off`), which calls the same `KeepAwakeController` as the app.

- Pre-check (read-only): `live=0x55 saved=0x00 timerMode=0 autoSleep=true appObj=0x20c86c
  maint=0x20cb1c`.
- **Keep Awake ON** (`--keep-awake-on`): guards passed; feature `0x70` enable; feature
  `0x74` wrote `0xaa` to `0x7e74`; EEPROM readback showed only the sleep byte changed;
  feature `0x75` restarted the module. The keyboard was asleep at that moment, so it only
  reattached after waking (~47 s after the restart command) — beyond the original 23 s
  verification window, which reported `restartTimeout`. A fresh read-only query after
  reconnect showed `live=0xaa saved=0xaa timerMode=0 keepAwake=true autoSleep=false`, so
  the write, readback and post-reboot load were all confirmed.
- **Keep Awake OFF** (`--keep-awake-off`, reconnect window widened to 45 s):
  `set off: ok changed=true elapsed=41.1s live=0x55 saved=0x55 timerMode=0 keepAwake=false
  autoSleep=true`. Bluetooth log: ACL down 22:55:38.759 → back 22:56:08.570 (~30 s) →
  HID ready 22:56:08.784.
- Final state: auto-sleep ON (10 min), `live=0x55`, saved `0x7e74=0x55`, timer mode 0;
  every readback confirmed the other 31 EEPROM window bytes were unchanged.
- Lesson: when the keyboard is asleep at restart time the module waits for a key press
  before reattaching. The app uses a 45 s reconnect window and its attach handler re-queries
  the state read-only, so a late wake still confirms the setting and updates the UI.

## Approval checklist

- [x] Approve writing exactly one EEPROM byte (`0x7e74`) via feature `0x74`, restarting the
      Bluetooth module via `0x75`, and verifying the result (live + saved) after reconnect.
      (approved 2026-12-24)
- [x] Understand the battery trade-off of Keep Awake and that the setting is shared with
      the keyboard's `Fn+S+O` shortcut.
- [x] Approve leaving the keyboard in the verified requested state after the test.

**No further write is performed without user action (the Keep Awake toggle + confirmation
dialog).**
