# States

Two layers of state: the refresh state machine (what the app is doing) and the menu
presentation (what the user sees). Both are pure and covered by tests
(`RefreshStateMachineTests`, `RefreshStateMachineEdgeTests`,
`BatteryPresentationStateTests`, and the TearPBT properties).

**Visual version:** open [`states.html`](states.html) in a browser for the state machine
diagram, measured refresh timeline, hooks table and walkthrough.

## Refresh state machine

```mermaid
stateDiagram-v2
    [*] --> Idle

    Idle --> AwaitingRead: attach (plain GetReport, no B2 30)
    AwaitingRead --> Idle: read success → publish / retries exhausted → failure
    AwaitingRead --> AwaitingRead: read failed, retries left (1 s)
    AwaitingRead --> PendingReconnect: detach

    Idle --> AwaitingAck: manual Refresh Now / idle ≥ 5 min (unlocked, keyboard awake)
    AwaitingAck --> AwaitingReconnect: B1 30 01 ack
    AwaitingAck --> Idle: SetReport failed / ack timeout → failure
    AwaitingAck --> Idle: SetReport not permitted while away / device gone → deferred (no failure)
    AwaitingReconnect --> PendingReconnect: detach (expected)
    AwaitingReconnect --> Idle: 20 s timeout while still connected → failure
    PendingReconnect --> AwaitingRead: attach (pending refresh completes)

    Idle --> Idle: detach (10 s grace → withdraw)
    PendingReconnect --> PendingReconnect: tick (10 s grace → withdraw)
```

| Phase | Connected | Meaning | Effects on entry |
|---|---|---|---|
| `idle` | yes/no | Nothing in flight | — |
| `awaitingRead(nextAttemptAt, attemptsLeft)` | yes | Reading battery (connect read or post-refresh read); retries 1 s apart, 5 attempts, 15 s timeout each | `.readBattery` |
| `awaitingAck(deadline)` | yes | `B2 30` sent; waiting up to 3 s for `B1 30 01` | `.sendRefreshCommand` |
| `awaitingReconnect(deadline)` | yes | Ack received; waiting up to 20 s for the module to detach | — |
| `pendingReconnect` | no | Refresh pending; waiting silently for the next attach (no prompt, no repeated commands) | — |

Effects: `.sendRefreshCommand`, `.readBattery`, `.publishPowerSource(percent)`,
`.withdrawPowerSource`.

Key rules (all tested):

- `tick` never sends a refresh command (no timer-based refresh).
- `.publishPowerSource` only follows a read success; the value is clamped 0–100 and
  matches `state.percent`; `verified` is true.
- `verified` implies connected, with a percent and timestamp.
- A refresh that is acked but never detaches within 20 s while still connected fails
  (`failure = true`, `lastFailureAt = now`) instead of getting stuck in
  `pendingReconnect` (found by TearPBT).
- Idle refresh is blocked for 120 s after a failure; manual Refresh Now never is.
- `refreshDeferred(at:)` returns an active refresh to idle without failure/backoff
  (used when macOS denies HID writes while locked, or the device vanished mid-call).
- Detach starts a 10 s grace; a tick past it emits `.withdrawPowerSource` once.
- `quit()` emits `.withdrawPowerSource`.

## Menu presentation states

`BatteryPresentation.menu(snapshot, now:)` maps `BatterySnapshot` to `MenuPresentation`.
The named states below are pinned in `BatteryPresentationStateTests`; the exhaustive
test covers all 512 flag/percent/timestamp combinations.

| State | Condition | Title | Icon | Low | Dimmed | Status line | Detail | Note |
|---|---|---|---|---|---|---|---|---|
| Permission missing | `!permissionGranted` | `—` | `battery.0` | no | yes | `Input Monitoring needed` | — | — |
| Disconnected, never seen | connected=false, no value | `—` | `battery.0` | no | yes | `Keychron K10 — not connected` | — | — |
| Disconnected, last known | connected=false, value 42% (3 hr ago) | `42%` | `battery.50` | no | yes | `Keychron K10 — not connected` | `Last seen: 42%, 3 hr ago` | — |
| Pending reconnect (silent) | connected=false, refresh pending | `42%` | `battery.50` | no | yes | `Keychron K10 — not connected` | `Last seen: 42%, 3 hr ago` | — |
| Connected, reading (no value yet) | connected, !verified, refreshing | `—` | `battery.0` | no | yes | `Keychron K10 — refreshing…` | — | — |
| Connected, reading (last known) | connected, !verified, refreshing, 42% (5 min ago) | `42%` | `battery.50` | no | yes | `Keychron K10 — refreshing…` | `Last known: 42%, 5 min ago` | — |
| Connected, read failed (no value) | connected, !verified, failure | `—` | `battery.0` | no | yes | `Keychron K10 — couldn't refresh` | — | `Press Refresh Now to retry` |
| Connected, read failed (last known) | connected, !verified, failure, 42% (5 min ago) | `42%` | `battery.50` | no | yes | `Keychron K10 — couldn't refresh` | `Last known: 42%, 5 min ago` | `Press Refresh Now to retry` |
| Connected, verified, idle | connected, verified, 84% (2 min ago) | `84%` | `battery.75` | no | no | `Keychron K10 — 84%` | `Updated: 2 min ago` | — |
| Connected, verified, low | connected, verified, 10% (just now) | `10%` | `battery.0` | **yes** | no | `Keychron K10 — 10%` | `Updated: just now` | — |
| Connected, verified, refreshing | connected, verified, refreshing | `84%` | `battery.75` | no | no | `Keychron K10 — 84%` | `Updated: 2 min ago` | — |
| Connected, verified, refresh failed | connected, verified, failure | `84%` | `battery.75` | no | no | `Keychron K10 — 84%` | `Updated: 2 min ago` | `Couldn't refresh — try Refresh Now` |
| Connected, verified, live unsupported | live status `.unsupported`, fallback value | `84%` | `battery.75` | no | no | `Keychron K10 — 84%` | `Updated: 2 min ago` | `Fast live refresh unsupported on this firmware — Refresh Now uses fallback` |
| Connected, verified, live failed | live status `.failed`, last reading retained | `84%` | `battery.75` | no | no | `Keychron K10 — 84%` | `Updated: 2 min ago` | `Live refresh failed — showing last reading` |
| USB cable mode | USB HFD present, Bluetooth disconnected | `—` | `battery.0` | no | yes | `Keychron K10 — USB cable mode` | `Battery level unavailable over USB` | `Last known: 42%, 3 hr ago` (if history) |

Every connected state with a known percent also shows the caveat
`Voltage-based estimate — reads high while charging`. Urgent notes win: hard refresh
failure (`Couldn't refresh — try Refresh Now`) and asleep (`Asleep — press a key to wake`)
take priority over passive capability notes. Opening the menu triggers a live refresh and
rebuilds the open menu when the async result updates the context.

Icon thresholds: `battery.0` < 13%, `battery.25` 13–37%, `battery.50` 38–62%,
`battery.75` 63–87%, `battery.100` ≥ 88%. Low tint (red) only when connected, verified
and ≤ 20%. Relative time: `< 10 s` "just now", `< 60 s` "N sec ago", `< 60 min`
"N min ago", `< 24 hr` "N hr ago", else "N d ago".

Menu items: status line, detail, note (disabled), separator, **Refresh Now** (enabled
only when connected and not refreshing), **Launch at Login** (checkmark), **Grant Input
Monitoring…** (only when permission missing), separator, **Quit K10 Studio**.


## Event hooks

| Hook / source | Event | What the app does | Deterministic refresh? |
|---|---|---|---|
| IOHIDManager attach | Keyboard connects (power on, cable mode back, wake/reconnect) | Plain `GetReport(3)` read → publish; no `B2 30` | Yes — fresh read on power-on, no blip |
| IOHIDManager detach | Keyboard disconnects / module reboots / cable mode | Mark disconnected, 10 s grace, withdraw power source; in-flight refresh → `pendingReconnect` | No read possible |
| Input report `0xB1` | `B1 30 01` ack | `awaitingAck → awaitingReconnect` | Part of refresh |
| Input report `3` | Battery Strength push | Accepted if it ever arrives (never observed on stock firmware) | Fallback only |
| Input reports `1/2/12/17` | Key / consumer activity | Update `lastActivityAt` only; content never read or stored | Typing detection + awake window |
| `IOHIDSystem` `HIDIdleTime` | System-wide HID idle (keyboard + mouse + trackpad), polled 1 s | Idle ≥ 5 min + unlocked + keyboard awake + connected + idle phase + not in backoff → one refresh per idle period | Yes — idle refresh; any input resets it |
| Session / display state | `CGSSessionScreenIsLocked`, `kCGSSessionOnConsoleKey`, `CGDisplayIsAsleep`, polled 1 s | Suppress automatic refresh while away; lock race → `notPermitted` → deferred | No — macOS denies `SetReport` while locked |
| Menu item | Refresh Now | `requestRefresh(.manual)` — never blocked by backoff | Yes — user-initiated |
| 1 s timer | Tick | Ack timeout 3 s, attach timeout 20 s, read retries 1 s, detach grace 10 s, failure backoff 120 s | No — timeouts only; never sends a refresh |
| USB cable mode | `USBKeyboardMonitor` attach/removal of K10 USB HFD interface | Show explicit USB cable-mode unavailable state; auto-sleep marked unavailable; withdraw accessory source; no battery read | No battery telemetry |
| USB charging in Bluetooth mode | — | Not exposed in HID; keyboard does not enumerate USB while on Bluetooth | No hook available |
| Fn+B | — | No host-visible HID report | No hook available |
| Bluetooth ACL link | Stays connected during auto-sleep (observed 30 min idle) | Not used; IOHID attach/detach is the usable signal | No disconnect event to hook |

## Live-read refresh states (added 2026-12-25)

- `idle → awaitingLiveRead(deadline +3 s, fallback) → liveReadSucceeded ⇒ publish power
  source + idle` (zero-drop, milliseconds). Timeout/failure → fallback: `.refreshCommand`
  (manual/idle) enters `awaitingAck…` (`B2 30` path); `.readBattery` (connect) enters
  `awaitingRead` (plain stored report, never `B2 30`); `.none` (auto: periodic every 60 s,
  or 30 s when last verified percent ≤20%; menu open with open-menu rebuild on result)
  returns quietly to idle with no failure/backoff and never sends `B2 30`. Entering a
  fallback read clears a prior `.live` capability and sets `lastReadWasLive = nil`; a
  fallback success sets `lastReadWasLive = false` without restoring `.live`. A verified
  non-live reading shows `Showing fallback reading — live refresh unavailable` when no
  more specific capability note applies. `refreshDeferred` returns to idle without failure
  from any in-flight phase; `deviceDetached` in `awaitingLiveRead` moves to
  `pendingReconnect`; stray live/stored callbacks outside their phase are ignored.
- Guards for trusting the live byte: version reply, app object pointer/vtable, battery
  object pointer/vtable, cached report ID/percent, converter pointer/vtable, config at
  `0x2005c8` (interval 3000, 8 samples, max 1810, min 1545, maxLevel 100, report ID 3,
  length 8). Any mismatch = fallback. See `docs/battery-monitor.md`.

## Feature states (added 2026-12-24)

- **Low-battery alerts** (`BatteryAlertPolicy`): armed → fired (low at ≤20%, critical at
  ≤10%) → re-armed only after recovery to ≥25% / ≥15%. A jump to ≤10% emits only
  critical and marks low fired. Fired state is persisted.
- **Disconnect notification** (`DisconnectNotificationPolicy`, opt-in): connected →
  detached(at) → tick ≥ detachedAt+60 s ⇒ notify once → attached resets. Enabling while
  already disconnected starts a fresh 60 s grace; detaches shorter than 60 s (refresh blip
  ≈6 s, Keep Awake restart ≈10 s) never notify.
- **Asleep indicator** (`AsleepPolicy`): connected && auto-sleep enabled && now −
  max(lastActivityAt, lastAttachAt) ≥ timeout (10/20/30 min from saved timer mode;
  fallback 10 min) ⇒ `.asleep(idle)` → menu note "Asleep — press a key to wake".
  Keep Awake on ⇒ always `.awake`; disconnected ⇒ `.notConnected`.
- **Idle refresh gate** (`IdleRefreshGate.update(threshold:)`): threshold 120 s when last
  known percent ≤25%, else 300 s; still one attempt per idle period and reset by input or
  away.
- **Auto-sleep operation** (`KeepAwakeController.apply`): idle → connecting →
  versionQuery → guardCheck → (plannedWrites empty ⇒ done, unchanged) → enabling →
  writing (0–2 single-byte 0x74 writes: 0x7e74 sleep byte, 0x7e76 timer mode) → readback →
  restarting → reconnecting (≤45 s) → verifying → done | failed(reason). Readback failure
  stops before restart; post-restart mismatches only re-poll within the deadline; no
  automatic write retry.
- **History integrity** (`BatteryHistory`): a verified reading >1 point above the last
  accepted sample is rejected as charging-inflated; a persisted `discontinuityAt` records
  the episode start and `dischargeSamples` excludes earlier history; legacy stored samples
  are sanitized on decode. Sparkline uses accepted samples.
- **Auto-sleep read status** (`AutoSleepReadStatus`): `.unknown`, `.verified`,
  `.unsupported(reason)`, `.failed(reason)`, `.cableMode`. Settings only shows a cached
  auto-sleep setting and enables changes when `.verified`; other states render explicit
  status lines (`Auto-sleep unavailable in USB cable mode`,
  `Auto-sleep unsupported on this keyboard firmware`,
  `Couldn't read auto-sleep — reopen Settings to retry`).
- **Menu bar display** (`MenuBarDisplayMode`): iconAndPercent | percentOnly | iconOnly |
  none. `none` hides the `NSStatusItem`; reopening the app (`applicationShouldHandleReopen`)
  opens Settings so the item can be restored.

## Refresh latency (measured)

`0.2 s` ack → `5.6 s` module fuse → `0.4 s` reconnect (awake keyboard; asleep waits for a
key press, 19.1 s observed) → `4.6 s` first HID read after module boot → **≈ 10.8 s**
total when awake. The fuse and first-read delays are firmware/module limits.
