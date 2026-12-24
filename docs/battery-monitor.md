# K10 battery monitor — ROM reverse engineering & zero-drop live read

Status: **reversed from the CYW20730 ROM and verified live on 2026-12-25.**
Reference for the zero-drop live battery read that powers the app's fast refresh path.
All reads are read-only (vendor maintenance feature `0x71`/`0x72`); nothing is flashed or
written to the keyboard.

Related: [`research.md`](research.md) (overall hardware/firmware notes),
[`keep-awake-design.md`](keep-awake-design.md) (maintenance protocol + EEPROM map),
[`architecture.md`](architecture.md).

## TL;DR

- The HID battery report (input report 3) is **frozen between module boots**: the firmware
  writes it once at boot (full-measure routine) and K10's battery-monitor config has the
  **report-on-change flag disabled** (`config[0x13] = 0`; K2 has `1`), so it never updates.
- The ROM battery monitor **keeps sampling anyway**: every ~3 s (config interval 3000 ms) it
  reads one raw ADC value into an 8-slot ring buffer, keeps a running sum and computes a
  **rounded average** (`sum / 8`, remainder ≥ 4 rounds up).
- The **live percentage** is computed from that average and stored at the battery-service
  object's `+0x14` (`0x20ca48`), updated continuously:
  `percent = clamp((avg − 1545) × 100 / (1810 − 1545), 0, 100)` (integer division).
- The live byte can be read over Bluetooth through the vendor **maintenance memory read**
  (features `0x71/0x72`) — a handful of reads, **milliseconds, no reboot, no Bluetooth
  drop** — after a chain of fingerprint guards (below).
- The app tries this **zero-drop live read first** for refresh and falls back to the
  verified `B2 30` module reboot if any guard fails (and to the plain stored report read on
  connect). See "App integration".
- The CYW20730 **mask ROM is readable** through the same memory read (`0x00000000+`); the
  battery logic lives there (`hidd/app/hidbattmonitor.cpp`, `hidd/drivers/batterydriver.cpp`).

## How the ROM was read

The vendor maintenance protocol's feature `0x71` request (`[0x71, addr LE32, len, 0, checksum]`)
+ feature `0x72` reply (`[0x72, addr LE32, len, 0, data…, checksum]`) accepts RAM addresses
(`0x20xxxx`), EEPROM addresses when the top byte is `0xff` (`0xff000000 | addr`), **and ROM
addresses** (`0x00000000+`). 32 bytes per read, read-only.

Used by the diagnostics in `KeepAwakeCLI` (`--dump-ram <hex-address> <length>`, results in
`/tmp/k10-keep-awake.log`). Example captures:

- `0x0004c2f4` → battery-service vtable (ROM function pointers):
  `0x28a9, 0x28dd, 0x28e3, 0x290b, 0x2925, 0x2949, 0x296d, 0x298b, 0x298f, 0x2993,
  0x29cd, 0x2a11, 0x2a2f, 0x2ab1, 0x2ac1`
- `0x0004bd28` → converter vtable (ROM): `0x1b3a3, 0x1b3ad, 0x1b3d1, 0x1b3e7, …`

## Object map (live capture 2026-12-25)

### Chain

| Step | Address / offset | Live value |
| --- | --- | --- |
| Global app-state pointer | `0x200414` (4 B) | `0x20c86c` |
| App-state vtable | `app + 0x00` | `0x208d5c` |
| Battery-service pointer | `app + 0x74` (4 B) | `0x20ca34` |
| Battery-service vtable | `battery + 0x00` | `0x0004c2f4` (ROM) |
| Cached HID report 3 | `battery + 0x04` (8 B) | `03 45 dc 2c 26 d1 3c d6` (`03`, cached %, BD address) |
| **Live percentage** | `battery + 0x14` (1 B) | `0x44` = 68% (cached was 69%) |
| Converter pointer | `battery + 0x64` (4 B) | `0x20cad8` |
| Converter vtable | `converter + 0x00` | `0x0004bd28` (ROM) |
| Battery config | `0x2005c8` (32 B) | copy of EEPROM TLV `0xB9` (below) |
| ADC ring buffer | `battery + 0x18` (8 × uint32) | last 8 raw ADC counts, e.g. `1723…1731` |
| Running sum | `battery + 0x58` (uint32) | e.g. `0x35ff` = 13823 |
| Rounded average | `battery + 0x5c` (uint32) | e.g. `0x6c0` = 1728 |
| Ring write index | `battery + 0x60` (uint8) | wraps at 8 |
| Interval | `battery + 0x68` | `3000` |

### Battery config (`0x2005c8`, EEPROM TLV `0xB9`)

Live bytes: `09 b8 0b 00 00 00 2a 75 15 08 12 07 09 06 00 00 64 03 08 00 01 00 00 00 00 02 05 07 00 80 03 01`

| Offset | Size | Value | Meaning |
| --- | --- | --- | --- |
| `0x01` | 4 | `3000` (`b8 0b 00 00`) | sample interval, ms |
| `0x09` | 1 | `8` | sample count (ring buffer size) |
| `0x0a` | 2 | `1810` (`0x0712`) | max ADC threshold → 100% |
| `0x0c` | 2 | `1545` (`0x0609`) | min ADC threshold → 0% |
| `0x10` | 1 | `100` | max level |
| `0x11` | 1 | `3` | HID report ID |
| `0x12` | 1 | `8` | HID report length |
| `0x13` | 1 | `0` | report-on-change enable (K2: `1`) |

## ROM algorithm (`hidd/app/hidbattmonitor.cpp`)

- **Timer** `0x2992` (~config interval, 3000 ms) → `vtable+0x38` (`0x2ac0`): take one
  sample → recompute percent → notify.
- **`takeSample`** `0x2a2e`:
  1. Read one raw ADC value via battery driver (`0x1b3a2` → `0x1bc58`).
  2. Ring update: `old = ring[idx]`; `sum = sum − old`; `ring[idx] = sample`; `sum += sample`;
     `idx = (idx + 1) % config[9]`.
  3. Rounded average: `avg = sum / 8`; if remainder ≥ 4 → `avg += 1`; store at `+0x5c`.
- **`computePercent`** `0x2ab0`: calls converter `vtable+0x04` with `avg`, stores the
  result at `+0x14`.
- **Converter** `0x1b3ac`:
  ```
  if avg >= 1810: return 100
  if avg <= 1545: return 0
  return (avg - 1545) * 100 / (1810 - 1545)      // integer division
  ```
- **Full measure** `0x28a8` (`vtable+0x0`): takes `config[9]` samples, computes percent and
  copies `+0x14` → cached report byte `+0x05` (boot / connect path).
- **Report change** `0x28e2`: only reports when `config[0x13]` allows it (checked in
  `0x2924`) — disabled on K10 ⇒ HID report 3 stays frozen.
- **Other vtable methods**: `0x28dc` (timestamp helper), `0x298e` (getter live %),
  `0x2992` (timer), `0x2a0a`/`0x2a10` (start/stop helpers), `0x296c` (low-battery check vs
  config threshold), `0x2948` (timer schedule), `0x2ab0` (compute percent).

### Formula sanity checks

| avg | 1545 | 1546 | 1548 | 1727 | 1728 | 1809 | 1810 | 1824 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| percent | 0 | 0 | 1 | 68 | 69 | 99 | 100 | 100 (clamped) |

Live ring samples matched: sum 13823 → avg 1727.875 → rounded 1728 → **69**; sum 13819 →
avg 1727.375 → rounded 1727 → **68**.

## Live verification

**Watcher** (read-only, every ~20 s, battery object + ring buffer): `/tmp/k10-battery-watch.py`
→ log `/tmp/k10-battery-watch.log` (script is a diagnostic, not part of the app).

- Discharging: `cached=68`, `live` tracked the rounded average 68 ↔ 69 while `cached`
  stayed at 68 (HID report frozen).
- Refresh confirmation: the user ran **Refresh Now** (`B2 30`) and got **68%**, matching the
  live byte that had just dropped from 69 → 68.
- **Charging proof** (USB-C plugged in while the switch stayed on Bluetooth, no reboot,
  no BT drop):
  ```
  00:05:33  cached=68  live=68  avg=1726.75  (before charging)
  00:08:54  cached=68  live=82  avg=1776.00  samples=1820 1818 1824 1723 1733 1733 1732 1825
  00:09:13  cached=68  live=100 avg=1824.25  samples=1827 1818 1824 1828 1826 1823 1823 1825
  ```
  The live byte follows the charging voltage rise (68 → 82 → 100 clamped) instantly while
  the cached HID report remains frozen at 68. (The gauge reads high while charging —
  expected.)

Notes: live percent changes with the rounded average and has ±1% noise; charging raises
the raw ADC readings (~1727 → ~1825). Values above 1810 clamp to 100.

## App integration (zero-drop live refresh)

Core: `LiveBatteryProtocol.swift` — `LiveBatteryGuardInput`, `evaluateGuards`,
`LiveBatteryState(livePercent, cachedPercent)`, `percent(forAverage:)` and the guard
constants. Golden fixture in `LiveBatteryProtocolTests.swift` (live capture:
`live=68, cached=69`).

Guards (all must match, fail-closed):

1. Version reply prefix `b1 25 05 0a c0 02 "20191025"`.
2. App pointer at `0x200414` is an aligned heap pointer in `0x20b000…0x210000−0x168`;
   app vtable == `0x208d5c`.
3. Battery pointer at `app+0x74` is an aligned heap pointer (size 0x80); battery vtable
   == `0x0004c2f4`; cached report ID == 3 and cached % ≤ 100; live % ≤ 100.
4. Converter pointer at `battery+0x64` is an aligned heap pointer (size 0x34); converter
   vtable == `0x0004bd28`.
5. Config at `0x2005c8` (32 B): interval 3000, sample count 8, max 1810, min 1545,
   maxLevel 100, report ID 3, report length 8.

App: `BatteryLiveReader` (HID feature reads only, main-thread non-blocking). State machine
(`RefreshStateMachine`):

- `requestRefresh(manual|idle)` → phase `awaitingLiveRead(deadline: 3 s, fallback:
  .refreshCommand)` → effect `.readLiveBattery`.
- `requestRefresh(.auto)` (periodic every 60 s while connected, menu open) →
  `awaitingLiveRead(deadline: 3 s, fallback: .none)` → `.readLiveBattery`; on
  failure/timeout it returns to idle quietly (keeps the last verified value, no failure
  flag, no backoff, never sends `B2 30`). The legacy idle/awake/backoff gating now only
  covers the `B2 30` fallback path.
- `deviceAttached` (from idle) → `awaitingLiveRead(deadline: 3 s, fallback: .readBattery)`
  → `.readLiveBattery` (connect/launch get fresh % immediately; if guards fail, falls back
  to the plain `GetReport(3)` read — never sends `B2 30` on connect).
- `liveReadSucceeded(percent)` → same completion as a verified read (percent clamp,
  `updatedAt`, `verified`, `lastRefreshAt` when it was a refresh, publish power source).
- `liveReadFailed` / timeout → legacy fallback: `.sendRefreshCommand` (`B2 30` flow on
  manual/idle) or plain report read (connect). The verified `B2 30` path is unchanged as
  the fallback.
- Permanent swap-in: on guard failure or firmware mismatch the machine reverts to the
  previous `B2 30` behaviour automatically.

Diagnostics: `--live-battery` CLI mode prints `live=N cached=M`; `--dump-ram` reads any
address. Tests: `LiveBatteryProtocolTests` (golden snapshot, every guard mismatch, formula,
memory request/response checks) + TearPBT properties (`liveBattery.percent.formula`,
`liveBattery.memoryRead.roundTrip`) + state machine tests/PBT for the live phase and
fallback.

## Caveats

- The live byte is the keyboard's own voltage-derived gauge; it reads high while charging
  and can jitter ±1%.
- All addresses/guards are specific to the analyzed firmware build (CYW20730A2
  `K10_OTA_V01.06`, build `20191025`); every guard fails closed to the `B2 30` fallback.
- The app never writes to the battery object, config or ROM; only reads.
