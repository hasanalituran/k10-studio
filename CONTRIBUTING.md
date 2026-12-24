# Contributing

Thanks for taking a look! This is a small personal project, but issues and pull requests
are welcome.

## Development

Requirements: macOS 15+, Xcode (Swift 6.2+ toolchain), and a Keychron K10-J1 for manual
testing.

```sh
make test      # swift test --package-path app (unit + TearPBT property tests)
make build     # signed app at app/build/K10 Battery.app
make install   # build and copy to /Applications
make package   # signed zip in dist/
make app-store # SPI-free build variant
```

`DEVELOPER_DIR` defaults to `/Applications/Xcode.app/Contents/Developer`. The build
script signs with the author's Apple Development identity when present and falls back to
an ad-hoc signature otherwise (Input Monitoring must then be re-granted after rebuilds).

## Guidelines

- Keep `K10BatteryCore` pure and testable: no I/O, no wall clock inside the state
  machine or presentation code.
- Add a failing test first for behaviour changes; property tests live in
  `app/Tests/K10BatteryCoreTests/TearPropertyTests.swift` (TearPBT).
- Never send any vendor command other than `B2 30`; never flash firmware; never read or
  log keystroke content.
- Update `docs/states.md` when presentation or state-machine behaviour changes.
- Keep the App Store variant (`-DAPP_STORE_BUILD`) free of private API references.
