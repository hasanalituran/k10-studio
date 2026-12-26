# Battery truthfulness, capability observability, and DMG release design

Date: 2026-12-26
Status: Draft for approval

## Intent

The app works on the current K10-J1, but the read-only audit found that it
overstates what it knows and hides fallback/unsupported states. This change makes
the existing battery and auto-sleep features more truthful and observable, and
makes releases reproducible as versioned DMG downloads on GitHub.

The user chose the conservative path: do not infer a charging state that the
hardware does not expose. Keep the exact-build fail-closed guards; improve what
the app tells the user when those guards reject a device or force a fallback.

There is no paid Apple Developer account yet. The release pipeline must therefore
produce an ad-hoc signed DMG now, with a clear Gatekeeper note, and automatically
use Developer ID signing + notarization later once the certificate and secrets
exist.

## Verified constraints

- The K10 firmware exposes no charging flag and no USB battery telemetry. The
  Bluetooth live percentage is voltage-derived and reads high while charging.
- The installed history contains a charging jump (68% → 100%) and repeated 100%
  samples that distort the sparkline and drain estimate.
- The firmware disables HID report-on-change, so polling is required. Live reads
  are zero-drop; the `B2 30` fallback reboots the Bluetooth module (~5.6 s).
- The advanced live-battery and auto-sleep paths are tied to one exact firmware
  build and intentionally fail closed on any guard mismatch.
- USB cable-mode HFD presence is already detectable with `USBKeyboardMonitor`,
  but currently only Lighting Studio uses it.
- `scripts/package.sh` produces a zip from the current build; it has no DMG,
  checksum, notarization, or release workflow. The existing `dist/` zip is stale
  and ad-hoc signed.

## Goals

- Never present the voltage-derived percentage as a known charging state or a
  perfectly reliable state-of-charge.
- Keep charging-inflated readings out of history, sparkline, and drain estimates.
- Show an explicit USB cable-mode unavailable state instead of looking
  disconnected with no explanation.
- Surface live-refresh capability/failure and reading age; surface auto-sleep
  capability instead of showing cached state as current.
- Keep all strict firmware guards unchanged; add no unverified firmware adapters.
- Produce a versioned DMG with drag-to-Applications layout and SHA-256 checksum,
  attached to GitHub Releases by CI. Support Developer ID/notarization later via
  secrets without changing packaging structure.

## Non-goals / anti-goals

- No invented charging flag, no raw-ADC charging heuristic, no publishing an
  inferred `Is Charging = true` to macOS.
- No loosening or bypassing any battery/Keep Awake guard; no per-build firmware
  adapters without a second verified device.
- No new keyboard-management features (Bluetooth lighting, remapping, macros,
  schedules, game mode, firmware flashing, reading current lighting config).
- No App Store build changes; `APP_STORE_BUILD` behaviour stays as documented.
- No paid Apple Developer enrollment required to ship the ad-hoc DMG; no fake
  claim that an ad-hoc DMG is notarized or Gatekeeper-clean.
- No modal alerts for routine automatic live-read failures.

## Approaches considered

1. **Charging state**
   - *Conservative filtering (chosen):* no charging detection claim; label the
     voltage estimate, reject clear upward gauge jumps from reliable history, and
     keep drain estimates inside reliable discharge segments.
   - *Trend/raw-ADC “possibly charging” inference (deferred):* could add a hint
     from sustained rises or the raw ADC ring, but it needs live validation and
     would risk presenting a guess as a state. Not in this pass.
2. **USB cable mode**
   - *Explicit unavailable state (chosen):* reuse USB HFD presence at app level
     and show a truthful “battery level unavailable over USB” state.
   - *Keep withdrawing silently (rejected):* makes the app look broken exactly
     when wired for lighting/charging.
3. **Observability**
   - *Capability/freshness state in core + UI (chosen):* carry reasons from HID
     readers into snapshot/presentation and Settings, with passive menu notes.
   - *Logs only (rejected):* already the problem.
4. **Distribution**
   - *Ad-hoc DMG now, automatic Developer ID/notarization later (chosen):* DMG +
     checksum in GitHub Releases; workflow switches on signing secrets.
   - *Wait for paid account (rejected by user):* blocks usable release artifacts.
   - *Keep stale zip (rejected):* does not reproduce the current build.

## Design

### 1. Conservative voltage-gauge semantics and history integrity

- Do not infer or expose a charging state. Keep `PowerSourceDetails` publishing
  the verified percentage without claiming inferred charging; document that
  macOS cannot express the unknown charging state for this keyboard.
- Add a persistent, low-key caveat to the connected battery presentation/tooltip
  that the percentage is a voltage-based estimate that reads high while charging.
  Menu-bar title/icon stay unchanged; the menu explains the uncertainty.
- Define “suspicious upward jump” as a new verified reading more than 1 percentage
  point above the last accepted sample (normal gauge jitter is ±1%). Such a
  reading is treated as charging-inflated:
  - do not append it to `BatteryHistory`;
  - record a persisted discontinuity timestamp so later drain estimates cannot
    span the gap;
  - `BatterySparkline` uses only accepted samples;
  - `BatteryDrain.estimate` ignores samples before the most recent discontinuity;
  - sanitize legacy persisted history on decode with the same rule so existing
    68% → 100% data no longer distorts the sparkline/drain estimate;
  - continue to record normal same-value/decreasing readings and small ±1 jitter
    as before.
- Preserve the current tolerant decode/round-trip and size caps. Keep old JSON
  loading without requiring a format bump.

### 2. Explicit USB cable mode

- Start an app-level `USBKeyboardMonitor` at launch (separate instance from
  Lighting Studio’s monitor is fine; avoid coupling battery state to the studio
  model). Expose `isUSBCableMode` on the battery snapshot: USB HFD present while
  the Bluetooth battery reader is not connected.
- When `isUSBCableMode` is true and Bluetooth is disconnected, presentation shows:
  - title `—`, dimmed, non-low;
  - status `Keychron K10 — USB cable mode`;
  - detail `Battery level unavailable over USB`;
  - if a previous Bluetooth reading exists, show its value/age as a clearly
    labelled last-known detail, never as current battery.
- Keep the macOS accessory power source withdrawn in cable mode (no fabricated
  percentage); existing 10 s detach grace stays. Document the limitation.
- Auto-sleep Settings shows that keyboard control requires Bluetooth mode and
  disables changes while in cable mode.

### 3. Live-refresh and auto-sleep capability/freshness

- Add pure core capability/read-status states:
  - `unknown` before a read is attempted;
  - `live` after a verified zero-drop live read succeeds;
  - `unsupported(reason)` when guards reject the build/version/device shape;
  - `failed(reason)` for temporary read/query failures.
- `RefreshStateMachine` keeps the strict guards and existing fallback effects,
  but records the live-read capability and last success/failure. On periodic
  `.auto` live failure it still returns quietly to idle, but the capability is
  no longer hidden; hard manual/idle fallback failures keep existing failure
  semantics and backoff.
- `BatterySnapshot`/`BatteryPresentation` add:
  - live capability/freshness fields;
  - `Updated: <relative time>` for connected values (restore visible age);
  - passive capability note when live refresh is unsupported/failing or a
    fallback read was used, without modal spam;
  - preserve urgent notes (asleep, hard refresh failure) with clear priority.
- Menu open live refresh: track whether the menu is open and rebuild its content
  when the async result updates the context, so opening the menu and triggering a
  live read shows the fresh value immediately instead of keeping stale rows.
- Polling: keep 60 s normal, but use a shorter zero-drop live interval (30 s) when
  the last verified percentage is ≤20%. Never use `B2 30` for periodic polls.
  Document that alerts still evaluate only when a fresh reading arrives and
  cannot wake a sleeping/disconnected keyboard.
- Auto-sleep observability:
  - `queryKeepAwakeState()` records success / unsupported / temporary failure /
    cable-mode unavailable in `AutoSleepViewState`;
  - unsupported or unreadable state never presents cached UserDefaults state as
    current; Settings displays a clear status line and disables changing it when
    the firmware is unsupported;
  - successful reads and confirmation-gated writes keep current behaviour and
    error alerts.
- Keep exact version/fingerprint/address guards untouched. Document that new
  firmware support requires a separately validated profile with live hardware
  evidence.

### 4. DMG packaging and GitHub releases

- `scripts/package.sh` builds the release app, then creates:
  - `dist/K10-Studio-<version>.dmg` from a staging folder containing
    `K10 Studio.app` and an `/Applications` symlink (drag-to-Applications
    layout), using `hdiutil` compressed UDZO;
  - `dist/K10-Studio-<version>.dmg.sha256` with a stable `shasum -a 256`
    checkable relative filename.
  - Remove stale same-version artifacts first; package exactly the just-built
    app and verify the app exists/signature as today.
- Signing:
  - Keep default local signing behaviour; ad-hoc/Apple Development DMGs are
    marked clearly as unnotarized in release notes/README.
  - If a Developer ID identity is configured, sign the app with hardened runtime
    and timestamp; sign the DMG, submit with `notarytool`, staple with
    `stapler`, and verify with `spctl`. If notarization prerequisites are
    incomplete, emit a clear warning and still produce the ad-hoc DMG by
    default; `REQUIRE_NOTARIZATION=1` / `--require-notarization` makes
    `package.sh` fail instead.
- CI/releases — **two separate workflows**:
  - `ci.yml` (push/PR): tests, app-store build, package ad-hoc DMG +
    checksum, upload them as a workflow artifact. Read-only permissions, no
    release secrets, never publishes a release.
  - `release.yml` (CD/publish, tag `v*` only): runs tests and packages the DMG
    with signing secrets if configured, then publishes the GitHub Release with
    the DMG + `.sha256` and release notes. `contents: write` is scoped to this
    workflow only; never prints secrets.
  - Both workflows call the same `scripts/package.sh`; only `release.yml` has
    publish permissions and signing secrets.
  - **Builder-check call — notarization gate:** secret presence is all-or-nothing
    in the release workflow. If none of the Developer ID/notarization secrets are
    set, the workflow publishes the ad-hoc DMG with a visible “not notarized”
    warning in the release notes. If *any* of those secrets is set, the workflow
    runs `package.sh` with `REQUIRE_NOTARIZATION=1`, so a partially configured
    signing setup fails clearly before publishing instead of silently releasing
    an unnotarized DMG. When all required secrets are configured, tag releases
    automatically sign, notarize and staple. No extra opt-in variable is needed.
  - Use `contents: write` only in the release workflow; never print secrets.
- Docs:
  - update README with DMG install, checksum verification, Gatekeeper bypass for
    ad-hoc builds, and the future Developer ID/notarization setup;
  - update `docs/app-store.md`, `docs/architecture.md`, `docs/states.md`, and
    CHANGELOG for the new presentation/capability/packaging behaviour.

## Testing

- Core tests for history filtering, legacy sanitization, discontinuity-aware
  drain estimates, sparkline input, capability/freshness presentation rules, USB
  cable-mode and auto-sleep view states, and adaptive poll interval.
- App-layer tests for USB mode wiring and existing notification/Keep Awake flows.
- Manual smoke: menu open live refresh updates while open; cable mode shows the
  explicit unavailable state; unsupported/fallback notes appear (simulated/core
  tests); auto-sleep unsupported disables the picker; DMG mounts with app +
  Applications symlink; checksum verifies; ad-hoc DMG warning is accurate.
- Verify `swift test --package-path app`, CI-style app-store build, and package
  script locally. No new hardware writes or firmware changes.
