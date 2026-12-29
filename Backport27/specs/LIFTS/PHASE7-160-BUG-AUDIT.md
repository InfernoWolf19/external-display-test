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
| `SMT` (`smtoggle`) | `SBChamoisWindowingEverEnabled` education gate blocks Settings & CC toggle | `LIVE-HOOKED` (`BP27SystemUI.m`, `BP27Settings.m`, `BP27SwitcherLiveFixes.m`) | Complete (needs device test) |
| `EDE` | External display enablement | `LIVE-HOOKED / NEEDS EXT DISPLAY` (`BP27DisplayProvider.m`, `BP27ExtendedDisplayController.m`, `BP27DisplayScale.m`) | `SpringBoardDisplay` 1:1 port wired; needs ext monitor |
| `SPK` | Audio route quiescing for external displays | `LIVE-HOOKED / NEEDS EXT DISPLAY` (`BP27AUD.c`, 9/9 `20A8372` `MediaExperience` prologues) | Complete for `16.0` `mediaserverd`; needs ext monitor |
| `G1B`/`G1C` | Stage Manager / Strip / Drag / Resize / Home modifiers | `LIFTED + LIVE-HOOKED` (`AutoLayout` 17/17 + Waves 2–3 + `ext`–`ext12`) | Needs device test |
| `G2B` | `SBTopAffordance` menu & Zoom/Unzoom title lag | `LIVE-HOOKED` (`BP27TopAffordance.m` 10 hooks + 1:1 `SystemUIWindowingKit` 4-state controls) | Needs device test |
| `G3`/`G4`/`BBD`/`PTR` | Pointeruid, backboardd clone mirroring, focus disconnect safety | `LIVE-HOOKED / NEEDS EXT DISPLAY` (`BP27BBD.m` 5/5 offsets, `BP27PTR.m` 6 hooks incl. `shakeToFind` + `PUIDPointerSettings`, `BP27KeyboardFocus.m`) | Needs ext monitor |
| `g2g_hoverexit` | Stuck resize arrows when pointer moves between displays | `LIVE-HOOKED / NEEDS EXT DISPLAY` (`BP27PTR.m` `_movePointerToDisplay:` + `BP27BBD.m` pointer exit) | Needs ext monitor |
| `BPGuard` | Boot-loop protection | `LIVE-HOOKED` (`Guard/BPGuard.c`, 9/9 host tests) | Retained permanently |
