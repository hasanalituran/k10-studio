# Security Policy

## Reporting a vulnerability

Please report security or hardware-safety issues privately using GitHub's **Report a
vulnerability** feature (Security → Advisories → Report a vulnerability) rather than opening
a public issue with exploitable details.

Do not include secrets, personal paths, device serial numbers, or raw keystroke data in
reports. Include the K10 Studio version/commit, keyboard firmware version, and a minimal
reproduction instead.

## Safety notes for this project

- K10 Studio has no network code and never stores or logs keystroke content.
- It requires **Input Monitoring** to read the keyboard's HID reports and request firmware
  status; it does not capture key content.
- The app never flashes or patches firmware. Battery refresh uses the verified `B2 30`
  fallback and read-only vendor maintenance memory reads; auto-sleep changes are
  confirmation-gated EEPROM byte writes with readback verification.
- Firmware/device guards are deliberately fail-closed. If you find a way to bypass a guard,
  cause an unintended write, or publish a misleading battery/power state, please report it
  privately with evidence.
