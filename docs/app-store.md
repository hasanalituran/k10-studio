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

## Distribution

- The public source-available distribution uses a versioned DMG + SHA-256 checksum attached to
  GitHub Releases. It is currently ad-hoc signed (Apple Development locally / ad-hoc in CI)
  because a paid Apple Developer account is not configured yet; users must approve the
  first launch via Gatekeeper (right-click Open or System Settings → Privacy & Security →
  Open Anyway), or clear quarantine with
  `xattr -dr com.apple.quarantine "/Applications/K10 Studio.app"` if macOS keeps rejecting
  the ad-hoc signature. See the README install section.
- `scripts/package.sh` produces `dist/K10-Studio-<version>.dmg` and `.dmg.sha256`. When a
  Developer ID Application certificate and notarization credentials are configured, it
  signs with hardened runtime + timestamp, notarizes with `notarytool`, staples, and
  verifies with `spctl`. `REQUIRE_NOTARIZATION=1` fails instead of emitting an unnotarized
  artifact.
- CI (`.github/workflows/ci.yml`) uploads the ad-hoc DMG as a build artifact; the
  tag-triggered release workflow (`.github/workflows/release.yml`) publishes GitHub
  Releases and switches automatically to Developer ID + notarization once all signing
  secrets are set (all-or-nothing gate). These secrets belong only in the release workflow.

## Already prepared

- `app/Resources/PrivacyInfo.xcprivacy`: no tracking, no collected data, UserDefaults
  reason `CA92.1`.
- `Info.plist`: bundle id `dev.hasanalituran.k10battery`, version `1.0.0`, build `1`,
  `LSApplicationCategoryType` utilities, `LSUIElement`, minimum macOS 15.
- No network code, no third-party runtime dependencies (TearPBT is test-only).
- `scripts/package.sh` packages the DMG; `make app-store` builds the SPI-free variant.
- CI runs tests and both builds.

## Before submitting

1. Decide the distribution model: App Store (menu-bar-only, no IOPS) vs Developer ID
   (full feature set, notarized).
2. Enable App Sandbox and test Input Monitoring + HID access; add entitlements.
3. Add an AppIcon asset catalog and final UI polish.
4. Archive/upload via Xcode or `xcodebuild` with an App Store provisioning profile.
5. Write App Review notes explaining Input Monitoring (reading the keyboard's own
   battery HID field; no keystrokes stored or transmitted).
