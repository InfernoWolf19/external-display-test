# Phase 7 — `Backport162` `16.0` Bug Baseline Audit (`read-only` reference)

Strict `27.3.1` (`24C101`) port rule: `Backport162/` stays strictly read-only. No `16.2` bug-fix patches are copied in; every open `16.0` behavior delta below is resolved ONLY by lifting the matching `27.3.1` wave.

| `Backport162` Item | `16.0` Bug | Honest `Backport27` Status | Target `27.3.1` Wave |
|---|---|---|---|
| `g1d_snapguard` | Snapshot cache asserts when `sceneHandleProviderForImageCache:` is `nil` during disconnect | `LIVE-HOOKED` (interim guard in `BP27SwitcherLiveFixes.m`) | Replace with Wave 4E (`SBAppSwitcherSnapshotImageCache` lift) |
| `g1d_emptydismiss` | Switcher stuck empty when `DismissForEmptySwitcher-*` timer fires after transition ends | `LIVE-HOOKED` (interim guard in `BP27SwitcherLiveFixes.m`) | Replace with Wave 4D/4E (`SBFluidSwitcherViewController` / `SBSwitcherController`) |
| `G1D_RemovalOwner` | Multi-display app removal routes to main display switcher instead of owning display | `OPEN` | Wave 4E + Wave 7A (external display) |
| `g2c_autohide` | Recycled `SBFluidSwitcherItemContainer` keeps previous app's home-indicator auto-hide flag | `LIVE-HOOKED` (interim guard in `BP27SwitcherLiveFixes.m`) | Replace with Wave 4A/4D (`SBFluidSwitcherItemContainer` + `VC`) |
| `g2c_scenemgr` | Tap-to-unhide registers against wrong display's `transientUIInteractionManager` | `OPEN` | Wave 7A (needs external display hardware) |
| `g2d_homecancel` | Home swipe does not cancel the app's touch stream | `OPEN` | Wave 2C (`SBFlexibleWindowingHomeGestureSwitcherModifier` / `SBHomeGesture*`) |
| `g2e_closesmooth` | Home-swipe close jumps abruptly at start | `OPEN` | Wave 2C |
| `g2f_closepivot` | Home-icon zoom shrinks asymmetrically around `(0.5, 0.5)` | `LIVE-HOOKED` (interim guard in `BP27SwitcherLiveFixes.m`) | Replace with Wave 2C (`SBFullScreen*SwitcherModifier` lift) |
| `g2f_closecrop` | Card not cropped to icon-shaped box during close zoom | `OPEN` | Wave 2C |
| `g2g_hoverexit` | Stuck resize arrows when pointer moves between displays | `OPEN` | Wave 7C (`pointeruid` + `backboardd` + Wave 4/7) |
| `g2h_maskshadow` | Drop shadow pops around icon zoom | `OPEN` | Wave 2C / Wave 4A |
| `SMT` (`smtoggle`) | `SBChamoisWindowingEverEnabled` education gate blocks Settings & CC toggle | `LIVE-HOOKED` (`BP27SystemUI.m`, `BP27Settings.m`, `BP27SwitcherLiveFixes.m`) | Wave 6 (full parity check) |
| `EDE` | External display enablement | `PARTIAL / NEEDS EXT DISPLAY` (`BP27DisplayProvider.m`) | Wave 7A (`SpringBoardDisplay` + `SBExtendedDisplayController`) |
| `SPK` | Audio route quiescing for external displays | `PARTIAL / NEEDS EXT DISPLAY` (`BP27AUD.c`) | Wave 7C (needs `16.0` `mediaserverd`/`audiomxd` binary) |
| `G1B`/`G1C` | Stage Manager / Strip / Drag / Resize / Home modifiers | `OPEN` (only 17/17 AutoLayout + 4 tiny Milestone C methods lifted so far) | Waves 2 & 3 |
| `G2B` | `SBTopAffordance` menu & Zoom/Unzoom title lag | `PARTIAL` (10 interim hooks + `SWK` view in `BP27TopAffordance.m`) | Wave 5A/5B (`SBTopAffordanceViewController` 50m + `SWK` 1:1 ObjC) |
| `G3`/`G4`/`BBD`/`PTR` | Pointeruid, backboardd clone mirroring, focus disconnect safety | `PARTIAL / NEEDS EXT DISPLAY` | Wave 7B/7C |
| `BPGuard` | Boot-loop protection | `LIVE-HOOKED` (`Guard/BPGuard.c`, 9/9 host tests) | Retained permanently |
