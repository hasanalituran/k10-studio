# App Store readiness

The repo is structured for a future App Store submission, but the app is **not**
submitted yet and the current developer build is not App Store compliant. Known gaps:

## Private API

- `PowerSourcePublisher` calls IOKit SPI (`IOPSCreatePowerSource`,
  `IOPSSetPowerSourceDetails`, `IOPSReleasePowerSource`). These are not public API and
  App Review will reject a binary that references them.
- `./app/build.sh --app-store` (or `make app-store`) compiles with `-DAPP_STORE_BUILD`:
  the SPI declarations and calls are removed and `PowerSourcePublisher` becomes a no-op.
  That build is menu-bar-only (no Control Center / Batteries widget entry).
- The default developer build keeps the power-source integration for personal use.

## Sandbox & entitlements

- The developer build is not sandboxed. App Store builds need App Sandbox plus whatever
  entitlements Input Monitoring / HID access requires, verified on a real keyboard.
- `SMAppService.mainApp` login items and Input Monitoring TCC prompts should be tested
  in the sandboxed, signed build.

## Already prepared

- `app/Resources/PrivacyInfo.xcprivacy`: no tracking, no collected data, UserDefaults
  reason `CA92.1`.
- `Info.plist`: bundle id `dev.hasanalituran.k10battery`, version `1.0.0`, build `1`,
  `LSApplicationCategoryType` utilities, `LSUIElement`, minimum macOS 15.
- No network code, no third-party runtime dependencies (TearPBT is test-only).
- `scripts/package.sh` builds a signed zip; `make app-store` builds the SPI-free variant.
- CI runs tests and both builds.

## Before submitting

1. Decide the distribution model: App Store (menu-bar-only, no IOPS) vs Developer ID
   (full feature set, notarized).
2. Enable App Sandbox and test Input Monitoring + HID access; add entitlements.
3. Add an AppIcon asset catalog and final UI polish.
4. Archive/upload via Xcode or `xcodebuild` with an App Store provisioning profile.
5. Write App Review notes explaining Input Monitoring (reading the keyboard's own
   battery HID field; no keystrokes stored or transmitted).
