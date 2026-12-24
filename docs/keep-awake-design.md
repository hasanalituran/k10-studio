# Keep Awake / auto-sleep setting (K10) — design, EEPROM map & verification

Status: **IMPLEMENTED & VERIFIED LIVE (2026-12-24).** Every probe before the user-approved
write was read-only (`B2 25` version query and feature `0x71`/`0x72` memory reads). The
approved write test and its results are recorded under "Live verification" at the end.

## Goal

Let the user choose the keyboard's own auto-sleep setting from the menu bar or Settings:
**After 10 minutes**, **After 20 minutes**, **After 30 minutes**, or **Never (Keep Awake)**.
Keep Awake means the keyboard stays awake; it drains the battery faster. The setting is
stored in the keyboard's Bluetooth-module EEPROM and survives power cycles. It is the same
setting the `Fn+S+O` (sleep on/off) and `Fn+S+L/R/T/Y` (timer) key combinations change on
the keyboard.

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
- Saved timer mode at EEPROM `0x7e76`: `0` → 10 min, `1` → 20 min, `2` → 30 min; other
  values fall back to 10 min. Boot copies it to RAM `0x208ede` and writes the timeout
  (600/1200/1800 s). The firmware's timer key handler (`0x206f20`) refuses to change the
  timer while the live sleep byte is `0xaa` (Keep Awake).

### Auto-sleep setting model

| Setting | Live/saved sleep byte (`0x7e74`) | Timer mode (`0x7e76`) |
| --- | --- | --- |
| After 10 minutes | `0x55` (or `0x00` = unset default on disk) | `0` |
| After 20 minutes | `0x55` (or `0x00` on disk) | `1` |
| After 30 minutes | `0x55` (or `0x00` on disk) | `2` |
| Never (Keep Awake) | `0xaa` | unchanged / unused |

The core `KeepAwake.plannedWrites(from:to:)` turns the current state plus the requested
setting into zero, one or two single-byte writes:

- `.never` from auto-sleep on → write `0x7e74 = 0xaa`; from Keep Awake → no writes.
- timer setting → write `0x7e76 = 0/1/2` if the timer byte differs; if Keep Awake is
  active, also write `0x7e74 = 0x55` first. If both already match → no writes (no-op).

```mermaid
stateDiagram-v2
    [*] --> Inspect: connect + version + guards
    Inspect --> Done: setting already active (no writes)
    Inspect --> Enable: plannedWrites 1..2 bytes
    Enable --> Write: feature 0x70
    Write --> Readback: feature 0x74 per planned byte (addr, 1, value, checksum)
    Readback --> Failed: window != before + planned writes (no restart)
    Readback --> Restart: readback matches
    Restart --> Reconnect: feature 0x75
    Reconnect --> Verify: same serial reattached (<= 45 s)
    Verify --> Done: state.setting == requested && window == before + writes
    Verify --> Reconnect: post-restart mismatch, poll until deadline
    Reconnect --> Failed: timeout or permanent guard mismatch
    Done --> [*]
    Failed --> [*]
```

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
3. **Write the planned EEPROM bytes** (one or two single-byte feature `0x74` writes):
   `SetReport(feature, 0x74, [0x74, addr0, addr1, addr2, addr3, 0x01, 0x00, value, checksum], 9)`
   where the address is little-endian (`0x7e74` = `74 7e 00 00`, `0x7e76` = `76 7e 00 00`)
   and `checksum = (-sum(first 8 bytes)) & 0xff` (`0xef` for `0xaa`, `0x44` for `0x55`; the
   timer payloads are computed the same way). Planned writes are applied in order: sleep
   byte (`0x7e74`) first, then timer byte (`0x7e76`).
4. **Readback**: read `0xff007e70` (32 B) and require it to equal the pre-write window with
   exactly the planned writes applied (`validateWindowReadback`). If this fails → stop,
   report `readbackFailed`; do **not** restart or retry automatically.
5. **Restart module**: `SetReport(feature, 0x75, [0x75, 0, 0, 0, 0, 0, 0, 0x8b], 8)`. The
   acknowledgement may be lost; success is never inferred from this call.
6. **Wait for reconnect** (up to 45 s, polling every ~0.3 s; same serial only). A wake
   keyboard reattaches in a few seconds; when the keyboard was asleep at restart time the
   module waits for a key press (observed ~47 s after the restart command; the app also
   re-checks the state read-only on the next attach). Once reconnected:
   - version query exact match;
   - guard fingerprints still match (module rebooted into the same firmware);
   - app object pointer at `0x200414` → vtable `0x208d5c`; live state represents the
     requested setting (`live == 0x55` + `timerMode == 0/1/2`, or `live == 0xaa` for Keep
     Awake);
   - EEPROM window equals the pre-write window with exactly the planned writes applied;
     saved/live consistency is enforced by `evaluateGuards`.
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


## EEPROM map (all storage access sites in K10_OTA_V01.06)

The firmware's storage helpers are `0x174b4` (read: `(buffer, offset, length)` relative to
base `0x7e00`) and `0x174fa` (write). Every call site in the OTA image:

- `0x206b4e` read offset `0x74` → live sleep byte at app object `+0x124`;
- `0x206b78` read offset `0x76` → static timer-mode mirror `0x208ede`;
- `0x206b6c` → `0x208114` read offset `0x00` (selector, valid `1`/`2`, else `0`) and
  `0x2080dc` read 38-byte record at `1 + 0x26 * selector`;
- `0x206ed2` / `0x206eec` write offset `0x74` (sleep off `0xaa` / on `0x55`);
- `0x206f6c` write offset `0x76` (timer mode `0/1/2`) — skipped while live sleep is `0xaa`;
- `0x2081b6`, `0x208220`, `0x2081f2` → write selector / 38-byte record (opaque 34-byte
  payload with `0x80` validity byte; read at boot / on events and on `0x208138` check);
- `0x20825e`, `0x208268`, `0x208272` factory reset writes of `0`, `0x74`, `0x76` (value 0);
- `0x20829e` factory reset writes zeros over the three 38-byte records (`1 + 0x26*i`, i<3).

Resulting 255-byte layout (`0x7e00..0x7eff`):

| Offset | Size | Live content | Meaning |
| --- | --- | --- | --- |
| `0x00` | 1 | `0x00` | selector for the 3 records (valid 1/2, else 0) |
| `0x01`–`0x26` | 38 | `80 c2 20 00 … 08 00` | opaque record slot 0 |
| `0x27`–`0x4c` | 38 | `80 c2 20 00 … 08 00` | opaque record slot 1 |
| `0x4d`–`0x72` | 38 | `80 c2 20 00 … 08 00` | opaque record slot 2 |
| `0x73` | 1 | `0x00` | unused |
| `0x74` | 1 | `0x55` (was `0x00`) | sleep enable: `0x55` on / `0xaa` Keep Awake |
| `0x75` | 1 | `0x00` | unused |
| `0x76` | 1 | `0x00` | sleep timer mode: `0` 10 min, `1` 20 min, `2` 30 min |
| `0x77`–`0xfe` | 137 | zeros | unused |

The three records are **per-Bluetooth-channel saved state** (3 × 38 bytes): the selector at
`0x7e00` is the active channel index `0..2` (the channel-switch handler at `0x206eb2`
calls `0x2081ec` with channel `1..3`, which subtracts 1 and runs `0x2081ca`: clear the
valid flag, write the selector to EEPROM, load that slot's 38-byte record into the 34-byte
RAM state buffer at `0x20c25c` via `0x2080dc`, and apply it when the record tag is `0x80`).
`0x207b70` → `0x2081f2` saves the current state buffer into the active slot. Factory reset
`0x208226` zeroes selector, sleep byte, timer byte and all three records. Live RAM dump
confirmed slot 0's payload is loaded (`84 2f 57 85 60 f0 15 79 …`). Semantics of the
34-byte payload itself are firmware-internal (not a user-facing setting). The app **reads**
these bytes only as part of the EEPROM window sanity check and never writes them. There are
no other app-level user settings in this storage; keymap/lighting live on the Sonix main
MCU and need USB HFD, not this EEPROM.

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

### Timer selection live checks (2026-12-24, after the user woke the keyboard)

- **20 minutes from Keep Awake** (`--auto-sleep-20`, two planned writes: `0x7e74=0x55`,
  `0x7e76=1`): app log `auto-sleep write starting: setting=twentyMinutes writes=2 live=170
  timer=0`; readback passed; restart sent. The keyboard was asleep, so the CLI timed out at
  48.9 s; after the user woke it, `timerMode=1` was present in EEPROM. The user then chose
  **Never (Keep Awake)** in the **Settings window**: that wrote `0x7e74=0xaa`, restarted, and
  a read-only query showed `live=0xaa saved=0xaa timerMode=1` — confirming the 20-minute
  timer write persisted and that the Settings UI toggle path works end-to-end.
- **30 minutes from Keep Awake** (`--auto-sleep-30`, two writes `0x7e74=0x55`,
  `0x7e76=2`): `set thirtyMinutes: ok changed=true elapsed=11.4s live=0x55 saved=0x55
  timerMode=2 keepAwake=false autoSleep=true`.
- **10 minutes from 30 minutes** (`--auto-sleep-10`, timer byte only `0x7e76=0`):
  `set tenMinutes: ok changed=true elapsed=11.9s live=0x55 saved=0x55 timerMode=0`.
- Final state: auto-sleep ON, 10 minutes (`live=0x55`, saved `0x7e74=0x55`, timer `0x7e76=0`);
  every readback confirmed the other 31 window bytes unchanged.

## Approval checklist

- [x] Approve writing exactly one EEPROM byte (`0x7e74`) via feature `0x74`, restarting the
      Bluetooth module via `0x75`, and verifying the result (live + saved) after reconnect.
      (approved 2026-12-24)
- [x] Understand the battery trade-off of Keep Awake and that the setting is shared with
      the keyboard's `Fn+S+O` shortcut.
- [x] Approve leaving the keyboard in the verified requested state after the test.

**No further write is performed without user action (the Keep Awake toggle + confirmation
dialog).**
