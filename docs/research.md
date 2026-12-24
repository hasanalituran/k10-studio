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
