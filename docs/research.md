# Hardware & firmware research notes

Everything here was verified on the author's **Keychron K10 (K10-J1, original 2021)** and
from public documentation/community work. It explains why the app works the way it does.

## Device identity

- Bluetooth Classic HID name: `Keychron K10`
- VID `0x05AC`, PID `0x024F`, BT address `DC:2C:26:D1:3C:D6`, Bluetooth firmware `1.0.6`
- Main MCU: Sonix SN32F24xB (closed firmware, updated over USB by Keychron's 2021 updater)
- Bluetooth module: Cypress/Infineon **CYW20730A2** running Keychron's official
  `K10_OTA_V01.06` EEPROM image (14.9 KB dynamic patch layer over the chip ROM)
- Not a K10 QMK V2 / Pro / Max / HE. Keychron's official QMK repo has no K10 V1 board, so
  the QMK firmware-patch route used by newer models does not apply.

## HID battery field

- The HID report descriptor declares **Report ID 3**: Generic Device Controls
  (`0x06:0x20`) Battery Strength, 1 byte, logical range 0–100.
- `IOHIDDeviceGetReport(device, kIOHIDReportTypeInput, 3)` returns
  `03 <percent> dc 2c 26 d1 3c d6` (report ID, percentage, then the BT address).
- macOS ignores this usage (no `Battery Level:` in System Settings, nothing in
  `pmset -g accps`), which is why Keychron support says macOS cannot show the battery.
- **The value is frozen between power-ons.** It is a stored value in the Bluetooth
  module, written when the module's battery monitor initializes at boot. Repeated
  `GetReport`, the vendor `B2 40` get-info command, Fn+B, charging and Bluetooth-only
  reconnects never changed it. The keyboard's own Fn+B gauge is live (red ≤30% while
  the HID field still said 100%).
- The keyboard's gauge is voltage-derived: small jitter, and it reads high while
  charging. No charging flag is exposed in HID.

## Verified software refresh (`B2 30`)

- Output report `B2 30` — the official iTon/Keychron OTA tool's final "Rebooting Device"
  command, 42-byte report `[0xB2, 0x30, 0…0]` — is accepted in normal use.
- The module replies with input report `B1 30 01 00 …` within ~30 ms, then reboots:
  IOHID detaches **~5.6 s** after the ack and (when the keyboard is awake) re-attaches
  **~0.4 s** after detaching, with no key press or switch flip.
- The first `GetReport` after re-attach can block ~4–5 s during module boot; subsequent
  reads are fast. The percentage afterwards is fresh (observed 10% stale → 56 → 72 → 75
  while charging).
- If the keyboard has auto-slept (10 min idle), the rebooted module did not
  auto-reattach until the user interacted. Automatic refresh therefore only runs while
  the keyboard is awake (last HID activity/attach within 8 min).
- **The ~5.6 s fuse cannot be cancelled.** A refresh sent while the user might resume
  typing can drop keys. Automatic refresh is therefore limited to provable absence
  (screen locked / display asleep / session off-console for ≥20 s) and manual Refresh
  Now; connect/launch only read `GetReport` without sending `B2 30`.
- The main MCU state (backlight, keymap) is untouched; pairing stays intact.
- No firmware is flashed or patched; only `B2 30` is ever sent.

## Why not patch the firmware?

Offline analysis of the official `K10_OTA_V01.06` image (EEPROM static/dynamic TLV
format per Infineon AN214820) identified the battery config record (`0xB9`: 3000 ms
interval, 8-sample average, report ID 3, 0–100, report-on-connect) and candidate RAM
load regions, but the battery monitor and HID stack live in the CYW20730's 320 KB ROM.
No public ROM symbols/SDK exist for CYW20730, the main MCU firmware is closed, and the
only official Bluetooth flasher is a Windows OTA tool. A bad patch could leave the
keyboard without wireless. Not worth the risk when `B2 30` gives fresh readings.

## Bluetooth vendor channel (verified 2026-12-24)

- The live Bluetooth HID descriptor (355 bytes) declares only one vendor output report,
  **0xB2** (41-byte payload), and one vendor input report, **0xB1** (41-byte payload).
  The descriptor declares no feature reports, so `GetReport(feature, 0)` returns
  `kIOReturnUnsupported` (`0xe00002c7`). However, vendor feature reports are still served
  by the firmware even though they are not in the descriptor: feature report IDs
  **0x71/0x72** (maintenance memory read) and **0x70/0x74/0x75** (enable / EEPROM write /
  restart) work over Bluetooth (live-verified read-only; see "Keep Awake / maintenance
  protocol" below). The keyboard also exposes only standard HID reports otherwise
  (keyboard, consumer, system, Generic Device Controls battery report 3).
- **`0xB2 40` get-info is a read-only query and returns the same stored battery value as
  report 3.** Live exchange:
  - send output report `B2 40 00 …` (42 bytes including report ID);
  - receive input report `B1 40 00 02 47 00 dc 2c 26 d1 3c d6 00 00 99 01 00 …`
    where byte 4 (`0x47` = 71%) matches `GetReport(input, 3)` bytes
    `03 47 dc 2c 26 d1 3c d6` and the cached HID element on the same connection.
  - The static `B1 40` template lives in the V1.06 application data at candidate RAM
    `0x208f78`; the handler only substitutes the BD address and the battery report byte.
    It does not start a battery measurement.
- **Offline V1.06 handler dispatch (candidate RAM `0x2078fa`, Thumb-2):** the output
  report handler compares the report ID to `0xB2` and dispatches on payload byte 1 over
  exactly `0x24, 0x25, 0x26, 0x27, 0x29, 0x30, 0x40`; all other byte values return
  silently.
  - `0x30` is the reboot command (`B1 30 01` ack, then module reset).
  - `0x40` is the get-info query above.
  - `0x24`/`0x25` copy fixed/info payloads into `B1` replies; `0x26`/`0x27`/`0x29`
    are write/verify-style handlers around 32-byte blocks (likely OTA data
    staging/verification). Their exact semantics are not established; **none of the
    seven handlers calls the battery monitor poll routine or touches lighting.**
- **Consequence:** on stock Bluetooth firmware the only host-triggerable way to get a fresh
  battery measurement remains the `B2 30` module reboot. Plain reads (`GetReport 3`),
  vendor get-info (`B2 40`), Bluetooth reconnects and `Fn+B` return the stored value.
- **Battery config record (`0xB9`, 24 bytes):** the cross-model records are:
  - K10: `09 b8 0b 00 00 00 2a 75 15 08 12 07 09 06 00 00 64 03 08 00 01 00 00 00`
  - K2:  `… 3d 07 0f 06 … 01 01 00 00 00`
  - K5:  `… ef 06 ff 05 … 00 01 00 00 00`
  - K6:  `… 12 07 f5 05 af 05 64 03 08 00 01 00 00 00`
  The tail `64 03 08` matches the official battery-monitor config fields `maxLevel=100`,
  `reportID=3`, `reportLength=8`; `01` before the padding matches `reportOnConnect`.
  K10/K5/K6 have `00` at byte 19 where K2 has `01` (unknown candidate flag). This could
  relate to the missing change reports, but the field name is not documented and changing
  it would require writing the BT module's EEPROM (firmware modification) — not something
  this app does.

## Light settings / customisation paths

- **Bluetooth:** not available through the BT module. The only Bluetooth output channel
  is report `0xB2`, and its firmware handler implements only the OTA/info commands above.
  The Bluetooth descriptor declares no feature reports and `GetReport(feature, 0)` is
  rejected (vendor maintenance feature reports `0x70–0x75` are still served by firmware).
- **USB cable mode:** the separate Sonix SN32F24xB keyboard controller (main MCU) exposes
  the HFD/stock-firmware vendor feature-report protocol used by OpenRGB's
  `KeychronKeyboardController`: feature report ID `0`, 64-byte packets, first byte
  `0x04` header + command byte (`0x02` end, `0x05` get basic info, `0x12`/`0x13` LED
  effect definition write, `0x18`/`0x19` customization on/off, `0xF0` start effect,
  `0xAB` random packet start), 5×16-byte effect pages and 9×64-byte per-key color blocks
  (`0x80 RR GG BB`). An OpenRGB merge request (!1447) adds a K10 keymap/position table for
  this protocol; the protocol itself is the pre-existing Keychron HFD controller.
  This path is **not yet tested on this K10** and cannot work over the Bluetooth link.
  OpenRGB's `KeychronKeyboardController` (fetched 2026-12-24) shows the write sequence:
  64-byte feature packets starting with header `0x04`: `0x12` starts an LED special-effect
  page write (18 pages), five packets carry 4 effects each (16-byte effect pages; mode,
  RGB, brightness/speed/direction, check bytes `AA 55`), nine packets carry `0x80 RR GG BB`
  per-key colors for the keymap, one packet carries the active mode, `0x02` ends the
  communication, `0x18`/`0x19` toggle customisation on/off and `0xF0` starts the effect.
  So **writing lighting and per-key colors over USB cable mode is possible in principle**
  (same protocol OpenRGB uses; MR !1447 adds the K10 keymap positions). Key
  remapping/macros may be reachable through the HFD area read/write commands
  (`0x10`–`0x17`) but are entirely unverified on this model. Next step if wanted: connect
  by USB-C cable in cable mode, probe feature report 0 read-only (`0x05` basic info,
  effect-area reads) on a separate USB transport before implementing anything.

## Keep Awake / maintenance protocol (read-only verified 2026-12-24)

The Bluetooth firmware also implements the CYW20730 vendor maintenance protocol used by
the K2 sleep-control project, with K10-specific addresses and storage layout. Full evidence,
guard values, payloads and the approval-gated write sequence live in
`docs/keep-awake-design.md`.

- Version query `B2 25` (42-byte output report) → `b1 25 05 0a c0 02 "20191025"`.
- Feature `0x71` (8-byte request `[0x71, addr LE32, len, 0, checksum]`) + feature `0x72`
  get reply `[0x72, addr LE32, len, 0, data…, checksum]` read RAM, and EEPROM when the
  address top byte is `0xff` (EEPROM base `0x7e00`, size `0xff`).
- Maintenance object via singleton pointer at `0x2005c0` → `0x20cb1c` (heap address, read
  at runtime), vtable `0x206794` `{0x2066a5,0x2545,0x2659,0x26a5,0x26c7,0x272b,0x2779}`,
  feature IDs `70 71 72 73 74 75`, `[20] == 10`, `[21] == 0`, `[30] == 0`.
- Sleep setting: live byte at app-object `+0x124` (`0x55` auto-sleep ON / `0xaa` OFF =
  Keep Awake); the app object is reached through the global pointer at `0x200414` (live
  `0x20c86c`, vtable `0x208d5c`). Saved byte at EEPROM `0x7e74` (offset `0x74`; factory
  default `0x00`). Sleep timer mode at EEPROM `0x7e76` (`0`→10 min, `1`→20 min, `2`→30 min).
- Write payload (feature `0x74`): `[0x74, 0x74, 0x7e, 0, 0, 1, 0, desired, checksum]`;
  restart payload (feature `0x75`): `[0x75, 0, 0, 0, 0, 0, 0, 0x8b]`; enable feature `0x70`
  payload `[0x70]`.
- K10-specific guard values: config `0x205e10 = 11 07 02 0e`; storage map at `0x200a02`
  = `40 00 7e 00 00 ff 00 00 00` (base `0x7e00`, size `0xff` — K2 used `0x1ff`); selector
  `0x20101c = 0xa0`; callbacks `0x201858` 24 zero bytes; code fingerprints dispatcher
  `0x2066a4`, sleep handler `0x206ebe`, boot read `0x206b34` (32 bytes each).
- K2 comparison: K2 firmware 1.08 uses live `0x20a359`, saved EEPROM `0x7ebf`, storage
  size `0x1ff`; the dispatcher/vtable are shared, the rest is firmware-specific.
- **EEPROM map** (`0x7e00..0x7eff`, read/written through helpers `0x174b4`/`0x174fa`):
  offset `0x00` selector; `0x01`–`0x26`, `0x27`–`0x4c`, `0x4d`–`0x72` three 38-byte
  per-Bluetooth-channel state records (tag `80 c2 20 00`, 34-byte payload; swapped by the
  channel-switch handler `0x206eb2 → 0x2081ec → 0x2081ca`, saved by `0x207b70 → 0x2081f2`,
  validated by `0x208138`, loaded into RAM `0x20c25c` at boot, cleared by factory reset
  `0x208226`); offset
  `0x74` sleep enable (`0x55` on / `0xaa` Keep Awake); offset `0x76` sleep timer mode
  (`0` 10 min, `1` 20 min, `2` 30 min; boot maps it to 600/1200/1800 s). Timer key handler
  `0x206f20` skips timer writes while Keep Awake (`0xaa`) is active. No other user settings
  live in this EEPROM.
- Verified live (user-approved, 2026-12-24): writing `0xaa` to `0x7e74` via feature
  `0x74` + restart `0x75` booted the module with `live=0xaa saved=0xaa` (Keep Awake ON);
  writing `0x55` restored `live=0x55 saved=0x55` (auto-sleep ON, 10 min). See
  `docs/keep-awake-design.md` for timings and details.

## Live battery percentage (zero-drop, ROM read) — verified 2026-12-25

> Full reference with object maps, disassembly notes, formula checks and app integration:
> [`battery-monitor.md`](battery-monitor.md).

The CYW20730 **mask ROM** (`0x00000000+`) can be read through the same feature
`0x71`/`0x72` memory-read helper used for RAM/EEPROM (e.g. `0x0004c2f4` returns the
battery-service vtable; 32-byte chunks). ROM strings identify `hidd/app/hidbattmonitor.cpp`
and `hidd/drivers/batterydriver.cpp`. No flashing or patching is involved.

- **Battery service object** at `appobj+0x74` (`0x20c86c+0x74` → live `0x20ca34`, heap):
  - `+0x00` vtable `0x0004c2f4` (ROM; entries `0x28a9, 0x28dd, 0x28e3, 0x290b, 0x2925,
    0x2949, 0x296d, 0x298b, 0x298f, 0x2993, 0x29cd, 0x2a11, 0x2a2f, 0x2ab1, 0x2ac1`);
  - `+0x04` cached HID report 3 buffer `03 <cached%> dc 2c 26 d1 3c d6` (what
    `GetReport(3)` / `B2 40` return);
  - `+0x14` **live percentage** (`0x20ca48`), updated continuously;
  - `+0x18…+0x37` 8 × uint32 **raw ADC ring buffer**, `+0x58` running sum, `+0x5c` rounded
    average, `+0x60` ring index;
  - `+0x64` converter object (`0x20cad8`, ROM vtable `0x0004bd28`), `+0x68` interval 3000,
    `+0x6c` pointer `0x20c128`.
- **Config** at RAM `0x2005c8` (copy of EEPROM TLV `0xB9`): interval `config[1..4] = 3000 ms`,
  sample count `config[9] = 8`, `config+0x0a` u16 = `1810` (max), `config+0x0c` u16 = `1545`
  (min), `config[0x10] = 100` (maxLevel), `config[0x11] = 3` (report ID),
  `config[0x12] = 8` (report length), `config[0x13] = 0` (report-on-change; K2 has `1`).
  The `0` explains why K10 never pushes HID change reports and report 3 stays frozen.
- **ROM algorithm** (Thumb-2, disassembled from read chunks):
  - timer callback `0x2992` (~3000 ms) → `vtable+0x38` (`0x2ac0`) → one sample, recompute,
    notify;
  - `takeSample` `0x2a2e`: reads one ADC value via driver `0x1b3a2` → `0x1bc58`, replaces the
    oldest ring slot (wrap at `config[9]`), updates the running sum, then
    `avg = round(sum / 8)` (remainder ≥ 4 rounds up) → `+0x5c`;
  - `computePercent` `0x2ab0` → converter `0x1b3ac`:
    `percent = clamp((avg − 1545) × 100 / (1810 − 1545), 0, 100)` (integer division);
    stored at `+0x14`.
  - Full-measure routine `0x28a8` takes `config[9]` samples, computes the percent and copies
    `+0x14` into the cached report byte `+0x05` (used at boot / connect).
- **Live verification**: samples 20 s apart while discharging moved the ring buffer (ADC
  counts ~1723–1732) and `live` tracked the rounded average exactly (`1727 → 68`,
  `1728 → 69`), while `cached` stayed at the last HID refresh. After plugging USB-C in
  Bluetooth mode (charging, no reboot): `cached=68 live=82 avg=1776` then
  `cached=68 live=100 avg=1824.25` — the live byte rises immediately during charging while
  report 3 stays frozen. (Charge gauge reads high while charging, as observed before.)
- **Consequence**: the app can read the live percentage over Bluetooth in a few feature
  memory reads (milliseconds, no BT drop, no module reboot): read `0x200414` → app object
  (vtable `0x208d5c`), `[app+0x74]` → battery object (vtable `0x0004c2f4`), live percent at
  `+0x14`, cached report at `+0x04`, config at `0x2005c8`. `B2 30` remains the fallback /
  hard-resync path. The read-only watcher script used for this test lives at
  `/tmp/k10-battery-watch.py` (log `/tmp/k10-battery-watch.log`).

## Sources / prior work

- Keychron K10 key combinations (Fn+B bands): <https://www.keychron.com/blogs/news/k10-key-combinations>
- Keychron support: Mac battery detection: <https://keychronsupport.zendesk.com/hc/en-us/articles/12144971522071>
- Keychron legacy K10 Bluetooth OTA tutorial: <https://www.keychron.com/pages/bluetooth-firmware-for-k10-windows-version-ansi-us-layout>
- Infineon AN214820 (CYW20730 EEPROM format): <https://www.infineon.com/assets/row/public/documents/30/42/infineon-an214820-eeprom-format-information-and-firmware-upgrading-applicationnotes-en.pdf>
- Community K10 Pro battery projects (different hardware, same macOS integration ideas):
  [ljbergmann/k10-battery](https://github.com/ljbergmann/k10-battery),
  [bkovacev/keychron-macos](https://github.com/bkovacev/keychron-macos)
- Earlier offline investigation of this exact keyboard (CYW20730 image analysis, battery
  handler analysis, charging evidence) is summarized in the project history.
