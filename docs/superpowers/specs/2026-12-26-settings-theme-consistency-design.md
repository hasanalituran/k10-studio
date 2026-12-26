# Settings & theme consistency design

## Intent

Settings and Lighting Studio should feel like one product. Settings stays a separate
window because it configures the whole K10 Studio app (notifications, menu bar,
keyboard auto-sleep, appearance), not the Lighting Studio page. Integrating it into the
Studio sidebar was considered and rejected: it would imply Settings only affect the
Studio.

## Decisions

- **Separate Settings window, shared design system.** Rebuild `SettingsView` with the
  Studio visual language: brand header, quiet section headings, inset rows, Studio-style
  toggles and menu pickers, 58 pt footer with hairline and primary Done button. Window
  stays compact (~500 pt) and does not duplicate the Studio's three-pane layout.
- **Semantic light/dark tokens.** `StudioTheme` becomes appearance-aware using dynamic
  `NSColor` providers (resolved against the effective appearance). Dark keeps the
  approved charcoal palette; light gets a designed palette: light neutral chrome, white
  keycaps on a soft grey deck, dark text, dark primary button with white label. Every
  hardcoded `Color.white.opacity(...)` / `Color.black.opacity(...)` in the Studio UI is
  replaced by semantic tokens.
- **Appearance preference.** New `AppAppearance` enum: `system`, `light`, `dark`.
  Persisted in UserDefaults key `appearance`. Default is `dark` so both windows open
  matching the approved Studio look. Applied app-wide with `NSApp.appearance` so the
  Settings window, Lighting Studio, alerts and the status menu follow it. Selecting
  System clears `NSApp.appearance`.
- **Settings content.** Sections: Notifications, Menu Bar, Keyboard, Appearance. Existing
  callbacks and behaviour are unchanged (notification toggles, menu bar display mode,
  auto-sleep picker with confirm + inline status, Done closes and reopens the menu, Esc
  closes). Appearance uses the Studio segmented control.
- **Menu entries.** `Lighting Studio` (⌘L) and `Settings` (⌘,) keep their existing window
  targets.

## Review fixes folded in

- Persist the paired percent/updatedAt/lastSeen on live-read success and detach.
- Hex field syncs external colour changes even while focused so stale text cannot
  overwrite a newer colour.
- Throttle `lastSeen` UserDefaults writes from key activity (at most once per 30 s).
- Pause/release studio animation when the window closes; lower frame rates; respect
  Reduce Motion.
- Show `Last seen: <time>` even when percent is unknown (menu + disconnect notification).
- Accessible/adjustable sliders and labelled swatches.
- Back-and-forth preview honours direction.
- Remove unused API/tokens, fix stale doc/comment menu titles, improve bottom bar min-size
  behaviour.
- Extra tests: failure auto-dismiss, back-and-forth direction, unknown-percent last seen,
  appearance persistence/defaults.

## Non-goals

- No integrated Settings page inside Lighting Studio.
- No push or PR until the user asks.
