# Contributing

Thanks for taking a look! Issues and pull requests are welcome.

## Development

Requirements: macOS 15+, Xcode (Swift 6.2+ toolchain), and a Keychron K10-J1 for manual
hardware testing.

```sh
make test      # swift test --package-path app (unit + TearPBT property tests)
make build     # signed app at app/build/K10 Studio.app
make install   # build and copy to /Applications
make package   # versioned DMG + SHA-256 checksum in dist/
make app-store # SPI-free App Store build variant
```

`DEVELOPER_DIR` defaults to `/Applications/Xcode.app/Contents/Developer`. The build
script signs with the author's Apple Development identity when present and falls back to
an ad-hoc signature otherwise (Input Monitoring must then be re-granted after rebuilds; if
macOS shows it enabled but the app still reports permission missing, run
`tccutil reset ListenEvent dev.hasanalituran.k10battery` and enable it again, or use the
menu's **Reset Input Monitoring Permission…** action).

### Packaging and releases

`scripts/package.sh` produces `dist/K10-Studio-<version>.dmg` (drag-to-Applications
layout) plus `dist/K10-Studio-<version>.dmg.sha256`.

- Default/local builds produce an ad-hoc or Apple Development DMG and print a warning that
  it is not notarized.
- Set `SIGN_IDENTITY="Developer ID Application: ..."` and `NOTARY_APPLE_ID`,
  `NOTARY_TEAM_ID`, `NOTARY_PASSWORD`, or pass `REQUIRE_NOTARIZATION=1` (fails if
  prerequisites are missing) to sign, notarize and staple.
- `.github/workflows/ci.yml` tests, builds the app-store variant, packages an ad-hoc DMG
  and uploads it as an artifact (read-only permissions).
- `.github/workflows/release.yml` runs on `v*` tags and publishes the GitHub Release. It
  reads these all-or-nothing repository secrets:
  `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD`, `NOTARY_APPLE_ID`,
  `NOTARY_TEAM_ID`, `NOTARY_PASSWORD`. If none are set it publishes an ad-hoc DMG with a
  visible “not notarized” warning; if only some are set it fails before publishing.

## Guidelines

- Keep `K10BatteryCore` pure and testable: no I/O, no wall clock inside the state
  machine or presentation code.
- Add a failing test first for behaviour changes; property tests live in
  `app/Tests/K10BatteryCoreTests/TearPropertyTests.swift` (TearPBT).
- Keep firmware/device guards fail-closed; never send unverified vendor commands, flash
  firmware, or read/log keystroke content.
- Update `docs/states.md` when presentation or state-machine behaviour changes and keep
  README screenshots/docs accurate.
- Do not commit local audit notes under `docs/audits/`.
- Keep the App Store variant (`-DAPP_STORE_BUILD`) free of private API references.
