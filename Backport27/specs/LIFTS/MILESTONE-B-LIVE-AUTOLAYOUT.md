# Milestone B — Live Execution of Lifted `27.3.1` `SBFlexibleWindowingAutoLayoutController`

## Critical Bugs Caught & Fixed Before Shipping
1. **Dangling pointer use-after-free in `BP27LiftRT.m`:** `bp27_SBSafeAutoreleasedRegionFromCGRect` returned `(__bridge const void *)r` under ARC, releasing the `BP27LiftRegion` immediately before returning! Fixed to `CFAutorelease(CFBridgingRetain(r))`.
2. **Missing exact `27.3.1` selector aliases on `BP27FlexibleLayout.m`:** Added `displayItem`, `mutableCopyWithZone:`, `initWithItems:`, `_updateOcclusionStatusForItemsInSpace:containerBounds:`, `_updateGroupingsOnSpace:windowingConfiguration:`, `_updateOwnedRectEdgesForSpace:configuration:`, `_effectiveStageAreaForSnappingItem:inSpace:configuration:`, `_snapPositionOfItem:ifNecessaryInSpace:autoLayoutConfiguration:snappedEdgesMask:`, `_snapSizeOfItem:ifNecessaryForSpace:configuration:snappedEdgesMask:`, and `_clusterForExposeWithRects:count:stage:padding:screenScale:fullScreenRectsIfAny:`.
3. **Full dependency audit passed:** All `6` referenced classes, all `41` `gsym` symbols (`missing gsyms: []`), and all `16/16` private `_` selectors resolved cleanly.

## Live SpringBoard Execution (`WindowManager/BP27LiveAutoLayout.m`)
Hooked directly into `SBChamoisOverlappingController`'s `modelForPreferredModel:...` return value in `Windowed Apps` mode (cached by input geometry signature so 120 Hz steady-state scrolling pays zero heap/stack overhead):
- Calls the **real lifted `27.3.1` ARM64e C functions** inside `BP27AutoLayoutLift.gen.c`:
  - `bp27_al_boundingBoxForSpace`
  - `bp27_al_isStripVisible` & `bp27_al_isDockVisible`
  - `bp27_al_stageAreaForBoundingBox`
  - `bp27_al_snapPositionIfNecessary` (when dragging)
  - `bp27_al_updateOcclusion`
  - `bp27_al_updateOccupiedArea`
  - `bp27_al_updateGroupings`
  - `bp27_al_updateOwnedRectEdges`
  - `bp27_al_updateCompactedFrames`
- Writes computed `27.3.1` window `centersForItems`, `partiallyOccludedForItems`, `fullyOccludedForItems`, and `boundingBox` back into `16.0`'s live `SBChamoisOverlappingModel`.
- Emits `[lift27] 27.3.1 AutoLayout LIVE (n=..., occ=..., groups=..., strip=..., dock=..., moved=..., box=...)` in `Backport27.log` when executed.

## Honest Status
- **Verified locally:** `proof_autolayout_full.py` (`912/912` Unicorn bit-exact), `BP27LiftRT` UAF fixed, full symbol/selector/class audit (`0` missing), `FINALPACKAGE=1` rootless `.deb` built cleanly.
- **Note on `live_autolayout_test.m`:** Our macOS Hackintosh host is `x86_64` (cannot execute `liftdev27.h`'s raw ARM64 `x0..x7, d0..d7` `objc_msgSend` ABI directly; `arm64`/`arm64e` iPad execution must be verified via `Backport27.log` `[lift27]` lines on-device).
- **Kill switch:** `<jbroot>/tmp/Backport27.off.lift_autolayout` (default **ON**).
