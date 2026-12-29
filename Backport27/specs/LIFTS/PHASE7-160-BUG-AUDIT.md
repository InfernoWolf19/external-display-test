# Phase 7 — `Backport162` `16.0` Bug Baseline Audit (`read-only` reference)

Systematic cross-check of every device-confirmed `16.0` (`20A8372`) bug addressed in `Backport162/` (kept strictly read-only) against `Backport27`:

| `Backport162` Item | `16.0` Bug | `Backport27` Status | Location / Notes |
|---|---|---|---|
| `g1d_snapguard` | Snapshot cache asserts when `sceneHandleProviderForImageCache:` is `nil` during disconnect | `PORTED_CLEANLY` | `WindowManager/BP27SwitcherLiveFixes.m` (`bp27_snapSceneEntity`) |
| `g1d_emptydismiss` | Switcher stuck empty when `DismissForEmptySwitcher-*` timer fires after transition ends | `PORTED_CLEANLY` | `WindowManager/BP27SwitcherLiveFixes.m` (`bp27_handleTimerEvent`) |
| `G1D_RemovalOwner` | Multi-display app removal routes to main display switcher instead of owning display | `OPEN / NEEDS_EXT_DISPLAY` | `removeLayoutRole:inSpace:mutationBlock:reason:` not matched verbatim in `160/sb_objc.txt`; verify exact `16.0` selector when external display hardware is available |
| `g2c_autohide` | Recycled `SBFluidSwitcherItemContainer` keeps previous app's home-indicator auto-hide flag (resize grabbers vanish) | `PORTED_CLEANLY` | `WindowManager/BP27SwitcherLiveFixes.m` (`bp27_setupLiveOverlay`) |
| `g2c_scenemgr` | Tap-to-unhide registers against wrong display's `transientUIInteractionManager` | `OPEN / NEEDS_EXT_DISPLAY` | Requires live dual-display verification once external display is attached |
| `g2f_closepivot` | Home-icon zoom shrinks asymmetrically around `(0.5,0.5)` square icon pivot | `PORTED_CLEANLY` | `WindowManager/BP27SwitcherLiveFixes.m` (`bp27_iconZoomAnchorForIndex`) |
| `g2h_maskshadow` | Drop shadow pops when `g2f_closecrop` removes crop mask | `NOT_APPLICABLE` | `Backport27` does not install `g2f_closecrop`; Phase 5A maintains live shadow alpha on unoccluded overlapping windows in `BP27SwitcherPhase5.m` |
| `SMT` (`smtoggle`) | First-run `SBChamoisWindowingEverEnabled` education gate blocks Settings & CC toggle | `SUPERSEDED_BY_2731_LIFT` | `SystemUI/BP27SystemUI.m` + `Settings/BP27Settings.m` + `BP27SwitcherLiveFixes.m` |
| `EDE` | External display enablement | `SUPERSEDED_BY_2731_LIFT` | `Display/BP27DisplayProvider.m` + `BP27ExtendedDisplayController.m` |
| `SPK` | Audio route quiescing for external displays | `SUPERSEDED_BY_2731_LIFT` | `Daemons/AUD/BP27AUD.c` (`QuiesceableWiredConnection` bridge) |
| `G1B`/`G1C` | Switcher modifiers, Stage Manager curves, springs | `SUPERSEDED_BY_2731_LIFT` | `BP27AutoLayoutLift.gen.c` (17/17 + 8/8), `BP27WindowingTree.{h,m}` (24 cls), `BP27SwitcherAnimations.m`, `BP27SwitcherPhase5.m` |
| `G2B` | `SBTopAffordance` menu & Zoom/Unzoom title lag | `SUPERSEDED_BY_2731_LIFT` | `SystemUI/BP27TopAffordance.m` (10 hooks + top-leading corner mount + full blur cleanup) |
| `G3`/`G4`/`BBD`/`PTR` | Pointeruid, backboardd clone mirroring, focus disconnect safety | `SUPERSEDED_BY_2731_LIFT` | `Daemons/PTR/BP27PTR.m`, `Daemons/BBD/BP27BBD.m`, `Display/BP27KeyboardFocus.m` |
| `Backport162` `BPGuard` | Boot-loop protection | `PORTED_CLEANLY` | `Guard/BPGuard.c` (isolated `Backport27Core.dylib`, 9/9 host tests) |
