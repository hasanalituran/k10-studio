# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.0.0] - 2026-12-24

### Added

- Menu bar app showing the Keychron K10 (K10-J1) battery percentage with battery icon,
  low-battery tint (≤20%), last-updated time, Refresh Now, Launch at Login and Quit.
- Accessory power-source registration so the keyboard appears in Control Center →
  Batteries, the system Batteries widget and `pmset -g accps`.
- Verified `B2 30` module refresh for fresh readings; connect/launch reads use plain
  `GetReport(3)` with no refresh command.
- Away refresh: one refresh after the screen is locked / display asleep / session
  off-console for 20 s while the keyboard is awake. No timer-based refresh during
  active use.
- Input Monitoring permission flow, persisted last-known value, 10 s detach grace.
- `K10BatteryCore` library with parser, refresh state machine, away monitor,
  presentation and power-source details; 73 XCTest tests including TearPBT property
  tests.
- Production repo scaffolding: `Makefile`, `scripts/package.sh`, CI workflow, privacy
  manifest, `--app-store` build flag (compiles out IOKit SPI), docs.
