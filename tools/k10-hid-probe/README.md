# K10 HID probe

Small diagnostic tool for the legacy Keychron K10 (K10-J1, VID `0x05AC`, PID `0x024F`)
over Bluetooth HID. It is read-only unless you explicitly ask for an output or feature report.

## Build

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun swiftc -O tools/k10-hid-probe/main.swift -o /tmp/k10probe \
  -framework IOKit -framework CoreFoundation
```

For live use on macOS, Input Monitoring is required. Launching the binary from a terminal
attributes TCC to the terminal; the most reliable way to run this probe during development is
a tiny `.app` bundle signed with the same bundle identifier (`dev.hasanalituran.k10battery`)
and Apple Development identity as K10 Battery, launched with `open`:

```sh
TMP=$(mktemp -d)
mkdir -p "$TMP/K10Diag.app/Contents/MacOS"
cp /tmp/k10probe "$TMP/K10Diag.app/Contents/MacOS/K10Diag"
cat > "$TMP/K10Diag.app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>dev.hasanalituran.k10battery</string>
  <key>CFBundleExecutable</key><string>K10Diag</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign "Apple Development: hasanalituran9@icloud.com (2A3T9M378G)" \
  --timestamp=none "$TMP/K10Diag.app"
open -n -W --stdout "$TMP/out" --stderr "$TMP/err" "$TMP/K10Diag.app" --args info
cat "$TMP/out"
```

Set `K10_TRANSPORT=USB` in the environment passed to the app to match the cable-mode
USB HID interface instead of Bluetooth.

## Modes

- `info` — product/transport identity, 355-byte report descriptor, report byte summary,
  and a direct `GetReport(input, 3)` battery read.
- `read` — direct `GetReport(input, 3)` only.
- `observe <seconds>` — print unsolicited input reports in the low/medium report ID range
  used by the keyboard (3, 0xB1, ...).
- `get <input|output|feature> <reportID> <len>` — synchronous `IOHIDDeviceGetReport`.
- `b2 <hex command bytes> [timeout]` — send an output report 0xB2 (command bytes exclude
  the `0xB2` report ID) and print matching `0xB1` replies. Example: `b2 40 2` sends
  the read-only get-info command and waits 2 s for its reply.
- `feature-set <reportID> <hex payload>` — send a feature report (for USB cable-mode
  experiments; not supported on the Bluetooth interface).

## Verified responses (K10-J1, Bluetooth firmware 1.0.6, 2026-12-24)

`GetReport(input, 3)`:

```text
03 47 dc 2c 26 d1 3c d6
```

`b2 40` (get device info; read-only):

```text
SetReport(output, 0xB2) -> 0x0 data=[b2 40 00 ...]
input report 0xb1 len=42: [b1 40 00 02 47 00 dc 2c 26 d1 3c d6 00 00 99 01 00 ...]
```

Byte 4 of the `B1 40` reply (`0x47` = 71%) matched the report-3 battery byte and the cached
HID element. Do not send the other `0xB2` command bytes (`0x24`–`0x30`) without first
understanding the OTA handlers; they are firmware-update primitives and are not battery
refresh commands.

`GetReport(feature, 0)` returns `kIOReturnUnsupported` (`0xe00002c7`) over Bluetooth: the
Bluetooth HID descriptor declares no feature reports. The HFD/OpenRGB lighting protocol that
uses feature report 0 is therefore a USB cable-mode path only.
