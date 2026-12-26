# Settings & theme consistency implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Match the Settings window to Lighting Studio, add a persisted System/Light/Dark appearance switch with a real light Studio palette, and fix all code-review findings on the branch.

**Architecture:** Dynamic semantic colour tokens in `StudioTheme`; `AppAppearance` persisted in UserDefaults and applied via `NSApp.appearance`; Settings rebuilt from shared Studio components; targeted fixes in the persistence, hex field, animation, accessibility, preview and presentation code.

**Tech Stack:** Swift 6, SwiftUI, AppKit, XCTest, SwiftPM (`app/`).

**Spec:** `docs/superpowers/specs/2026-12-26-settings-theme-consistency-design.md`

## Global Constraints

- Keep the branch local only: commit, never push or open a PR.
- Do not change bundle id, UserDefaults existing keys, themes.json format or protocol code.
- All 241 core + 34 app tests must keep passing; new tests required for every behaviour change.
- No em dashes in UI copy or docs added by this work.

## Review Focus

- Disconnected with no known percent but a known last-seen time: menu shows `Last seen: <time>`.
- Live-read success followed by quit/disconnect: persisted percent, updatedAt and lastSeen agree.
- External colour change while the hex field is focused: field shows the new colour and blur does not restore the old one.
- Reduce Motion / closed window: no wasted animation work; last frame still renders.
- Appearance switch: System clears NSApp.appearance; Light/Dark apply immediately to both windows.

---

### Task 1: Review fixes (persistence, hex field, last seen, preview, a11y, animation, layout)

**Files:**
- Modify: `app/Sources/K10Battery/AppDelegate.swift`, `app/Sources/K10BatteryCore/BatteryPresentation.swift`, `app/Sources/K10Battery/BatteryNotifier.swift`, `app/Sources/K10Battery/StudioTheme.swift`, `app/Sources/K10Battery/LightingKeyboardStage.swift`, `app/Sources/K10Battery/LightingStudioWindowController.swift`, `app/Sources/K10Battery/LightingStudioView.swift`, `app/Sources/K10Battery/LightingPreview.swift`
- Test: `app/Tests/K10BatteryCoreTests/BatteryPresentationTests.swift`, `app/Tests/K10BatteryCoreTests/LastSeenTests.swift`, `app/Tests/K10BatteryTests/LightingPreviewTests.swift`, `app/Tests/K10BatteryTests/LightingStudioModelTests.swift`, `app/Tests/K10BatteryTests/AppDelegatePersistenceTests.swift`

- [ ] Persist `persistLastKnown()` on live-read success and detach; throttle activity persistence to 30 s; seed `lastSeen = max(lastSeen, lastUpdated)` when both exist.
- [ ] Show time-only `Last seen: <relative>` when percent is nil; tests for menu and notifier wiring (menu test in core).
- [ ] Hex field always syncs `text = newValue.hex` when parsed text differs from the new colour; commit no-ops are idempotent.
- [ ] Back-and-forth preview reverses travel for directions 1/3; test 0x13 direction differs.
- [ ] Slider gains label + adjustable action + keyboard left/right; swatches gain accessibility labels.
- [ ] Studio keyboard: reduce-motion static frame, solid 12 fps, effect 24 fps; window close callback clears `AppDelegate.lightingWindow`.
- [ ] Bottom bar gives the apply cluster layout priority and fixes its width.
- [ ] Add failure auto-dismiss test (short delay), stale menu-title doc/comment fixes, remove unused `StudioColorWell.size`.
- [ ] Run `swift test --package-path app`, commit locally.

### Task 2: Appearance preference and dynamic light/dark tokens

**Files:**
- Create: `app/Sources/K10Battery/AppAppearance.swift`
- Modify: `app/Sources/K10Battery/AppConfig.swift`, `app/Sources/K10Battery/AppDelegate.swift`, `app/Sources/K10Battery/StudioTheme.swift`, `app/Sources/K10Battery/LightingStudioView.swift`, `app/Sources/K10Battery/LightingStudioInspector.swift`, `app/Sources/K10Battery/LightingKeyboardStage.swift`, `app/Sources/K10Battery/LightingStudioWindowController.swift`
- Test: `app/Tests/K10BatteryTests/AppAppearanceTests.swift`

- [ ] `AppAppearance: String, CaseIterable` (`system`, `light`, `dark`) with `title`, `load(from:)`, `save(to:)`, `nsAppearance`. Default `.dark`.
- [ ] `AppConfig.DefaultsKey.appearance = "appearance"`.
- [ ] AppDelegate owns `appearance`, loads in init, `applyAppearance()` sets `NSApp.appearance`, exposes setter; applied at launch.
- [ ] `StudioTheme` dynamic tokens (dark values unchanged, light palette added); replace hardcoded white/black opacity and stage gradient in Studio views with tokens.
- [ ] Studio window controller drops forced darkAqua and uses dynamic background.
- [ ] Tests for default, round-trip, unknown value fallback.
- [ ] Commit locally.

### Task 3: Settings window redesign

**Files:**
- Modify: `app/Sources/K10Battery/SettingsWindowController.swift`, `app/Sources/K10Battery/AppDelegate.swift`
- Test: `app/Tests/K10BatteryTests/SettingsWindowControllerTests.swift`

- [ ] `SettingsStore` gains `appearance` + `onAppearanceChange`; AppDelegate wires loading/saving/apply and `sync`.
- [ ] Shared Settings components: `StudioSection`, `StudioRow`, `StudioToggleStyle`, `StudioMenuPicker`, primary Done button; rebuilt `SettingsView` with brand header, section groups, footnotes, Appearance segmented control, 58 pt footer, matching window (transparent titlebar, dynamic background, ~500 pt wide, Esc/Done behaviour preserved).
- [ ] Update Settings tests; run tests, build/install app, verify light/dark switching.
- [ ] Commit locally.

### Task 4: Docs, changelog, final verification

**Files:**
- Modify: `README.md`, `CHANGELOG.md`, `docs/architecture.md`, `docs/lighting-studio.md`

- [ ] Document Appearance setting, Settings restyle, review fixes.
- [ ] Run full tests + CI-equivalent builds locally (`SIGN_IDENTITY="-"`), commit locally. No push/PR.
