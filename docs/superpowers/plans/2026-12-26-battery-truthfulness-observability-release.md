# Battery truthfulness, observability, DMG release, and open-source docs Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make K10 Studio's voltage-based battery/auto-sleep state truthful and observable, add ad-hoc DMG packaging with a future Developer ID/notarization path, and prepare the repository and README for third-party open-source users.

**Architecture:** Keep all deterministic policy/presentation in `K10BatteryCore`: history discontinuity filtering, live-refresh capability/freshness states, adaptive poll interval, and presentation rules. Wire `K10Battery` to the existing USB HFD monitor, classify `BatteryLiveReader`/`KeepAwakeController` failures into capability states, and surface passive notes in the menu/Settings. Package with `hdiutil` and separate CI (artifact) from tag-triggered release (publish). Add real app screenshots and a concise open-source README linking to the engineering docs.

**Tech Stack:** Swift 6 / SwiftPM, AppKit + SwiftUI, IOKit HID, XCTest + TearPBT, zsh, `hdiutil`, `codesign`, `notarytool`/`stapler`, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-26-battery-truthfulness-observability-release-design.md`

## Global Constraints

- Conservative charging handling: never infer or publish a charging state; never set `Is Charging = true`; do not loosen any firmware guards/addresses.
- Hardware limits stay explicit: K10-J1 only, no USB battery telemetry, no Bluetooth lighting, no firmware flashing.
- Do not commit `docs/audits/` (local untracked notes).
- All existing tests and app-store variant tests must pass; keep `K10BatteryCore` pure (no I/O/wall clock).
- Release artifacts: `dist/K10-Studio-<version>.dmg` + `dist/K10-Studio-<version>.dmg.sha256`; ad-hoc allowed now, `REQUIRE_NOTARIZATION=1` fails if prerequisites are missing; CI has no publish permissions.
- Work only on branch `feat/truthfulness-observability-release-dmg`.

## Review Focus

- **Legacy charging history:** old `68 → 100` samples must not reappear in the sparkline or distort drain; normal same-value/±1 jitter must still record. Test in Task 1 and Task 2.
- **Cable-mode presentation:** while USB HFD is present and Bluetooth is disconnected, the menu must not show a low/active battery or publish an accessory source. Test in Task 2/3.
- **Capability transitions:** live status must become unsupported/failed on failure, return to live only on live success, and fallback reads must not look like live reads. Test in Task 2/3.
- **Auto-sleep cached state:** unsupported/cable/unknown status must not display a cached setting as current or allow edits. Test in Task 4.
- **Release gate:** partially configured signing secrets must fail the release workflow, while no secrets must publish an explicitly unnotarized DMG. Test package script in Task 5 and review workflow conditions in Task 5.

---

### Task 1: History integrity and charging-inflated sample filtering

**Files:**
- Modify: `app/Sources/K10BatteryCore/BatteryHistory.swift`
- Modify: `app/Tests/K10BatteryCoreTests/BatteryHistoryTests.swift`

**Interfaces:**
- Consumes: existing `BatteryHistorySample`, `BatteryDrain`, `BatterySparkline`.
- Produces:
  - `BatteryHistory.jitterTolerance = 1`
  - `public private(set) var discontinuityAt: Date?`
  - `public init(samples: [BatteryHistorySample] = [], discontinuityAt: Date? = nil)`
  - `public func dischargeSamples(now: Date, window: TimeInterval) -> [BatteryHistorySample]`
  - `BatteryHistory.codingKeys` includes optional `discontinuityAt`; missing key decodes as `nil`.

- [ ] **Step 1: Write failing tests** in `BatteryHistoryTests.swift`:
  - `testUpwardJumpOverOnePointIsIgnoredAndRecordsDiscontinuity`: record 68 at t0, 69 at +60s, 72 at +120s; `samples.map(\.percent) == [68, 69]`; `discontinuityAt == t0+120`.
  - `testDischargeSamplesStartAfterDiscontinuity`: history with 80 at t0, 100 at +60s (rejected), 79 at +7200s; `dischargeSamples(now: t0+7200, window: 86400).map(\.percent) == [79]`.
  - `testLegacyChargingHistoryIsSanitizedOnDecode`: decode JSON samples `[68 at 0, 100 at 120, 100 at 180]`; `samples.map(\.percent) == [68]`, `discontinuityAt == 120`.
  - `testDiscontinuitySurvivesCodableRoundTrip`: record normal then jump, encode/decode, assert discontinuity equals original.
  - Update existing tests whose sequences contain upward jumps (`testRecordClampsPercent`, `testPruneByRetentionAndCount`, `testDecodingClampsPercentSortsAndCapsSamples`) to use valid non-increasing/equal or single-sample sequences and assert the new sanitization behavior instead of raw acceptance.
- [ ] **Step 2: Run tests to verify failure**:
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter BatteryHistoryTests`
  Expected: compile failure/missing symbols or assertion failures for new behavior.
- [ ] **Step 3: Implement** in `BatteryHistory.swift`:
  - Scan samples chronologically on init; if `sample.percent > lastAccepted.percent + 1`, set `discontinuityAt` to the latest such sample date and skip the sample. Keep persisted `discontinuityAt` if later.
  - `record`: on a jump `> last.percent + 1`, set discontinuity and return without appending; when same value merges, do not merge across a discontinuity boundary (`last.date < discontinuityAt`); otherwise append/merge as before; prune.
  - `dischargeSamples`: take `recent(now:window:)` and drop samples older than `discontinuityAt` when set.
  - Add optional `discontinuityAt` to `CodingKeys`; decode optional, encode it, sanitize through init.
- [ ] **Step 4: Run tests**:
  `swift test --package-path app --filter BatteryHistoryTests`
  Expected: all pass.
- [ ] **Step 5: Commit**:
  `git add app/Sources/K10BatteryCore/BatteryHistory.swift app/Tests/K10BatteryCoreTests/BatteryHistoryTests.swift && git commit -m "feat(core): filter charging-inflated battery history samples"`

---

### Task 2: Core capability states, freshness, cable-mode and adaptive polling presentation

**Files:**
- Create: `app/Sources/K10BatteryCore/CapabilityState.swift`
- Modify: `app/Sources/K10BatteryCore/RefreshStateMachine.swift`
- Modify: `app/Sources/K10BatteryCore/BatteryPresentation.swift`
- Modify: `app/Tests/K10BatteryCoreTests/RefreshStateMachineTests.swift`
- Modify: `app/Tests/K10BatteryCoreTests/BatteryPresentationTests.swift`
- Modify: `app/Tests/K10BatteryCoreTests/BatteryPresentationStateTests.swift`
- Modify: `app/Tests/K10BatteryCoreTests/TearPropertyTests.swift`
- Modify: `app/Tests/K10BatteryCoreTests/RefreshStateMachineEdgeTests.swift` if new fields require updates

**Interfaces:**
- Produces in `CapabilityState.swift`:
  - `public enum LiveReadFailureKind: Equatable { case unsupported, temporary }`
  - `public enum LiveRefreshStatus: Equatable { case unknown, live, unsupported(String), failed(String) }`
- Produces in `RefreshStateMachine.swift`:
  - `RefreshConfig.liveRefreshInterval(for percent: Int?) -> TimeInterval` (60 s default, 30 s when `percent <= 20`)
  - `RefreshStateMachine.liveRefreshStatus: LiveRefreshStatus`, `.lastReadWasLive: Bool?`, `.lastLiveReadAt: Date?`
  - `liveReadFailed(at now: Date, kind: LiveReadFailureKind = .temporary, reason: String = "Live read failed")`
- Produces in `BatterySnapshot` (default values preserve existing callers):
  - `liveRefreshStatus: LiveRefreshStatus = .unknown`
  - `lastReadWasLive: Bool? = nil`
  - `isUSBCableMode: Bool = false`
- Produces in `MenuPresentation`:
  - `public let caveat: String?` (init parameter default `nil`)
  - `BatteryPresentation.voltageEstimateCaveat = "Voltage-based estimate — reads high while charging"`

- [ ] **Step 1: Write failing core tests**:
  - `LiveRefresh` tests in `RefreshStateMachineTests.swift`:
    - attach starts `.unknown`; live success sets `.live`, `lastReadWasLive == true`, `lastLiveReadAt == now`;
    - `liveReadFailed(at:kind: .unsupported, reason: "Firmware mismatch")` returns quiet for `.auto`, leaves value, sets `.unsupported("Firmware mismatch")`, `failure == false`;
    - fallback `batteryReadSucceeded` sets `lastReadWasLive == false` and leaves live status `.unsupported`/`.failed`;
    - for `.temporary` auto failure status is `.failed(...)`; manual fallback still reaches `awaitingAck` and keeps existing failure/backoff semantics.
  - `RefreshConfig.liveRefreshInterval(for: 21) == 60`, `for: 20 == 30`, `for: nil == 60`.
  - `BatteryPresentation` tests:
    - verified connected has `detailLine == "Updated: 2 min ago"` (`now - 120`), `caveat == "Voltage-based estimate — reads high while charging"`.
    - `.unsupported` note is `"Fast live refresh unsupported on this firmware — Refresh Now uses fallback"`; `.failed` note is `"Live refresh failed — showing last reading"`; existing failure/asleep/refreshing priorities unchanged.
    - cable mode disconnected: title `"—"`, icon `"battery.0"`, dim true, low false, status `"Keychron K10 — USB cable mode"`, detail `"Battery level unavailable over USB"`, note `"Last known: 42%, 3 hr ago"` when last-seen exists (nil when none).
  - Update exhaustive state tests/Tear invariant tests for the new `detailLine`, `caveat`, and defaults.
- [ ] **Step 2: Run tests to verify failures**:
  `swift test --package-path app --filter "BatteryPresentation|RefreshStateMachine"`
  Expected: compile failures for new API or assertion failures.
- [ ] **Step 3: Implement core changes**:
  - Add `CapabilityState.swift` enums.
  - In `RefreshStateMachine`: `deviceAttached` from `.idle` sets `.liveRefreshStatus = .unknown`; `liveReadSucceeded` sets `.live`, `lastLiveReadAt`, `lastReadWasLive = true`; `batteryReadSucceeded` sets `lastReadWasLive = false`; `liveReadFailed` sets status before existing fallback switch; tick timeout calls `liveReadFailed(at: now, reason: "Live battery read timed out")`; snapshot populates new fields.
  - `BatterySnapshot` add defaults; `BatteryPresentation` add caveat and exact strings; for cable mode branch before normal disconnected `Last seen` branch; keep disconnected power-source semantics unchanged (no publish change in this task).
  - Update existing presentation tests/Tear property expectations and add new tests.
- [ ] **Step 4: Run full core tests**:
  `swift test --package-path app --filter K10BatteryCoreTests`
  Expected: all pass.
- [ ] **Step 5: Commit**:
  `git add app/Sources/K10BatteryCore app/Tests/K10BatteryCoreTests && git commit -m "feat(core): expose battery capability, freshness and cable-mode presentation"`

---

### Task 3: App wiring for cable mode, live capability, history/drain and adaptive polling

**Files:**
- Modify: `app/Sources/K10Battery/AppDelegate.swift`
- Modify: `app/Sources/K10Battery/StatusMenuController.swift` (caveat row only in this task; open-menu rebuild in Task 4)
- Modify: `app/Tests/K10BatteryTests/AppDelegatePersistenceTests.swift` (or add `AppDelegateCapabilityTests.swift`)
- Modify: `app/Tests/K10BatteryCoreTests/` only if snapshot property updates are needed

**Interfaces:**
- Consumes: Task 2 `LiveRefreshStatus`, `LiveReadFailureKind`, `RefreshConfig.liveRefreshInterval`, `BatterySnapshot.isUSBCableMode`, `BatteryHistory.dischargeSamples`.
- Produces:
  - `AppDelegate.liveFailureClassification(_ failure: BatteryLiveReader.Failure) -> (LiveReadFailureKind, String)` (internal static for tests)
  - App-level `USBKeyboardMonitor` instance tracking cable presence and setting `displaySnapshot.isUSBCableMode = usbPresent && !snapshot.connected`.

- [ ] **Step 1: Write failing tests**:
  - Test classification mapping: guardRejected/versionQueryFailed/unsupportedDevice/ambiguousDevice → `.unsupported`; deviceUnavailable/readFailed/busy → `.temporary`, with reason equal to `failure.message`.
  - Test `AppDelegate` history view building (extract pure helper if useful) uses `dischargeSamples` for drain after a discontinuity and ignores charging jump samples.
  - Add/adjust tests if `BatterySnapshot`/presentation helper signatures change.
- [ ] **Step 2: Run tests to verify failure**:
  `swift test --package-path app --filter K10BatteryTests`
  Expected: compile/assertion failure.
- [ ] **Step 3: Implement**:
  - In `AppDelegate`: create/start `USBKeyboardMonitor`, set `onChange` to update `usbCablePresent` and `render()`.
  - `render`: set `displaySnapshot.isUSBCableMode`, add `presentation.caveat` to tooltip, keep existing `isAsleep` behavior.
  - `requestLiveBatteryRead` on failure classify and call `state.liveReadFailed(at: Date(), kind: kind, reason: reason)`.
  - `maybeAutoLiveRefresh` uses `RefreshConfig.liveRefreshInterval(for: state.percent)` (remove reliance on fixed `AppConfig.autoRefreshInterval` in this path; keep config constant only if still used elsewhere or remove if unused).
  - `makeHistoryViewState` computes drain using `history.dischargeSamples(now: now, window: BatteryDrain.window)`; sparkline remains accepted `history.recent`.
  - Start monitor in `applicationDidFinishLaunching`; ensure callbacks are main-thread safe and no duplicate active issue.
  - Add caveat row to `StatusMenuController.rebuild` using new `presentation.caveat` (after `note`, before auto-sleep status).
- [ ] **Step 4: Run tests**:
  `swift test --package-path app`
  Expected: all pass.
- [ ] **Step 5: Commit**:
  `git add app/Sources/K10Battery app/Tests/K10BatteryTests && git commit -m "feat(app): wire cable mode, live capability and history filtering"`

---

### Task 4: Auto-sleep capability visibility and open-menu live refresh

**Files:**
- Modify: `app/Sources/K10Battery/MenuExtras.swift`
- Modify: `app/Sources/K10Battery/AppDelegate.swift`
- Modify: `app/Sources/K10Battery/StatusMenuController.swift`
- Modify: `app/Tests/K10BatteryTests/SettingsWindowControllerTests.swift`
- Modify: `app/Tests/K10BatteryTests/AppAppearanceTests.swift` / add `AutoSleepViewStateTests.swift` as needed

**Interfaces:**
- Produces in `MenuExtras.swift`:
  - `enum AutoSleepReadStatus: Equatable { case unknown, verified, unsupported(String), failed(String), cableMode }`
  - `AutoSleepViewState.readStatus: AutoSleepReadStatus = .unknown` (default preserves existing initializers)
  - status lines: `.cableMode` → `"Auto-sleep unavailable in USB cable mode"`; `.unsupported` → `"Auto-sleep unsupported on this keyboard firmware"`; `.failed` → `"Couldn't read auto-sleep — reopen Settings to retry"`; `.verified` uses existing setting lines; `.unknown` uses existing not-checked line.
- Consumes: Task 2 capability enums, Task 3 cable state.

- [ ] **Step 1: Write failing tests**:
  - `AutoSleepViewStateTests`: cable/unsupported/failed/verified/unknown statusSymbol/statusLine and `isKeepAwake` behavior; ensure non-verified statuses do not show a cached setting as current.
  - Existing Settings/Appearance tests updated for `readStatus` default if needed.
  - If pure helper for auto-sleep failure classification is extracted, test unsupported vs temporary mapping.
- [ ] **Step 2: Run tests to verify failure**:
  `swift test --package-path app --filter "AutoSleep|Settings|AppAppearance"`
  Expected: compile/assertion failure.
- [ ] **Step 3: Implement**:
  - In `AppDelegate`: add `keepAwakeReadStatus`; reset on detach; in `queryKeepAwakeState` return/set `.cableMode` when cable disconnected, set `.verified` on success, classify `.guardRejected`/`.versionQueryFailed`/`.unsupportedDevice` as `.unsupported` and other failures as `.failed`; log but render.
  - `effectiveAutoSleepState`: status is `.cableMode` when `usbCablePresent && !state.connected`, otherwise `keepAwakeReadStatus`; pass `setting` only when verified; `canChange` requires connected, not refreshing, not busy, not query-in-flight, and verified.
  - `StatusMenuController`: track `isMenuOpen`; set after `onMenuWillOpen()` call in `menuWillOpen`, reset in `menuDidClose`; `update(_:)` updates status item and if open calls `rebuild(menu)` so async live result updates open menu.
- [ ] **Step 4: Run full tests**:
  `swift test --package-path app`
  Expected: all pass.
- [ ] **Step 5: Commit**:
  `git add app/Sources/K10Battery app/Tests/K10BatteryTests && git commit -m "feat(app): surface auto-sleep capability and live menu updates"`

---

### Task 5: DMG packaging, signing/notarization gate, CI and release workflows

**Files:**
- Modify: `app/build.sh`
- Modify: `scripts/package.sh`
- Modify: `.github/workflows/ci.yml`
- Create: `.github/workflows/release.yml`
- Modify: `Makefile` (only if package comments/paths need sync)

**Interfaces:**
- `scripts/package.sh` produces `dist/K10-Studio-<version>.dmg` and `dist/K10-Studio-<version>.dmg.sha256`; supports `REQUIRE_NOTARIZATION=1`/`--require-notarization`, env `SIGN_IDENTITY`, `NOTARY_APPLE_ID`, `NOTARY_TEAM_ID`, `NOTARY_PASSWORD`.
- `release.yml` triggers on `push.tags: ["v*"]`, `permissions: contents: write`, all-or-nothing secrets: `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD`, `NOTARY_APPLE_ID`, `NOTARY_TEAM_ID`, `NOTARY_PASSWORD`; `ci.yml` stays read-only artifact upload.

- [ ] **Step 1: Update build script signing**:
  - Keep fallback behavior; for `SIGN_IDENTITY` starting `"Developer ID Application"` use `codesign --force --options runtime --timestamp --sign ...`; ad-hoc `-` and Apple Development keep existing no-timestamp signing.
- [ ] **Step 2: Rewrite `scripts/package.sh`**:
  - Resolve identity consistently (export resolved identity to `./app/build.sh`), build, read version, remove stale same-version DMG/checksum, create staging dir with `K10 Studio.app` copy + `/Applications` symlink, `hdiutil create -volname "K10 Studio" -srcfolder "$STAGE" -ov -format UDZO "$DMG"`, sign DMG with resolved identity.
  - Preconditions for notarization: Developer ID identity + all three `NOTARY_*` env vars; if complete: `notarytool submit ... --wait`, `stapler staple`, verify `stapler validate`/`spctl`; if incomplete: warn-print unnotarized unless `REQUIRE_NOTARIZATION=1`/arg then exit 1 before publishing. Always write `shasum -a 256` relative checksum.
  - Cleanup temp staging on exit.
- [ ] **Step 3: Verify package script locally**:
  - `SIGN_IDENTITY="-" ./scripts/package.sh` → creates DMG + `.sha256`; `(cd dist && shasum -a 256 -c K10-Studio-1.0.0.dmg.sha256)` passes.
  - `hdiutil attach -nobrowse -readonly` DMG, verify `K10 Studio.app/Contents/MacOS/K10Battery` exists, verify symlink `Applications -> /Applications`, then detach.
  - `REQUIRE_NOTARIZATION=1 SIGN_IDENTITY="-" ./scripts/package.sh` exits non-zero with clear message.
- [ ] **Step 4: Update workflows**:
  - `ci.yml`: package + upload `dist/*.dmg` and `dist/*.sha256` (artifact name e.g. `K10-Studio-dmg`), keep CI read-only.
  - `release.yml`: tag only; run tests; all-or-nothing secret check; if any secret set but incomplete fail before package; if complete import p12 into temp keychain, discover Developer ID identity, export signing + notary env, run `REQUIRE_NOTARIZATION=1 ./scripts/package.sh`, cleanup keychain; if none set run `SIGN_IDENTITY="-" ./scripts/package.sh` and mark `NOTARIZED=false`; publish via `gh release create` with DMG + checksum and a release-notes file containing Gatekeeper warning when unnotarized; `permissions: contents: write` only here.
- [ ] **Step 5: Commit**:
  `git add app/build.sh scripts/package.sh .github/workflows/ci.yml .github/workflows/release.yml Makefile && git commit -m "feat(release): package DMG with checksums and separate publish workflow"`

---

### Task 6: Open-source repo docs, screenshots and README

**Files:**
- Create: `docs/images/menu.png`, `docs/images/settings.png`, `docs/images/lighting-studio.png` (real app window captures)
- Create: `SECURITY.md` (short GitHub security-advisory + hardware safety note)
- Rewrite: `README.md` (third-party focused, concise, screenshots, docs links)
- Modify: `CONTRIBUTING.md`, `CHANGELOG.md`, `docs/architecture.md`, `docs/states.md`, `docs/app-store.md`

**Interfaces:**
- No code API changes; docs must accurately describe Task 1–5 behavior and release process.

- [ ] **Step 1: Build and capture real screenshots**:
  - Build the branch app with `./app/build.sh` (or install/test built app), launch it, capture the status menu, Settings window and Lighting Studio window using window-bounded `screencapture` (no other desktop content; crop to windows). Save optimised PNGs under `docs/images/`.
  - Verify images are readable PNGs and don't expose serial/email/other private desktop content.
- [ ] **Step 2: Rewrite `README.md`** with concise sections:
  - App intro + icon/screenshot hero; supported keyboard/firmware warning; key features.
  - Screenshots section with menu, Settings, Lighting Studio.
  - Install from GitHub Release DMG (drag to Applications, ad-hoc Gatekeeper warning + right-click/Privacy & Security bypass, checksum verify), first launch Input Monitoring, build from source link.
  - Usage: menu bar, battery history/notifications, Settings auto-sleep/Keep Awake, Appearance, Lighting Studio USB cable mode.
  - Privacy/safety: no network/keystrokes, local storage path, read-only memory reads, B2 30 fallback, confirmation-gated EEPROM writes, no firmware flashing.
  - Limitations: voltage gauge/no charging flag, USB battery unavailable, exact-build fallback, BT lighting impossible, App Store variant loses Batteries integration, alerts only on fresh reads.
  - Links to `docs/battery-monitor.md`, `docs/keep-awake-design.md`, `docs/lighting-studio.md`, `docs/architecture.md`, `docs/states.md`, `docs/research.md`, `docs/app-store.md`; Contributing/License.
- [ ] **Step 3: Update supporting docs**:
  - `CONTRIBUTING.md`: DMG package command/output, signing/notarization env + release workflow notes, open-source guidelines, no audit docs.
  - `SECURITY.md`: GitHub Security Advisory reporting, no secrets/private data in issues, hardware safety warning.
  - `CHANGELOG.md` Unreleased entries for truthfulness/capability/cable/history/DMG/README/open-source.
  - `docs/architecture.md` & `docs/states.md`: new capability/freshness fields, cable mode, history discontinuity, DMG/release workflow, adaptive polling.
  - `docs/app-store.md`: distribution model updated (ad-hoc DMG now, Developer ID/notarization future, App Store variant unchanged).
- [ ] **Step 4: Verify docs links and repo cleanliness**:
  - `git diff --check`; confirm README image paths exist; run tests and app-store test build:
    `swift test --package-path app`
    `swift test --package-path app -Xswiftc -DAPP_STORE_BUILD`
    `SIGN_IDENTITY="-" ./app/build.sh --app-store`
  - `.github/workflows/ci.yml` package path verified by Task 5 command.
- [ ] **Step 5: Commit**:
  `git add README.md CONTRIBUTING.md SECURITY.md CHANGELOG.md docs/... && git commit -m "docs: open-source README, screenshots and updated guides"`

---

## Final verification before review ping

- Run full tests (`swift test --package-path app` and `-Xswiftc -DAPP_STORE_BUILD`).
- Run package script ad-hoc and verify DMG mount/checksum.
- Check `git status`—only intended branch files; leave `docs/audits/` untracked.
- Summarize branch commits and evidence, then ping user for review.
