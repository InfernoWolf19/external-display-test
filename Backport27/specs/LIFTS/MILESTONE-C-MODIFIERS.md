# Milestone C — Lifted `27.3.1` ContinuousExpose / ItemResize / HomeGesture Modifiers

## Background Task Resolved
- Cancelled lingering `task-1813` (`lldb` crash probe); zero background tasks remain running.

## Lifted & Live-Wired `27.3.1` Functions (`BP27MilestoneCLift.gen.c` + `BP27MilestoneC.m`)
Every function below was generated directly from `dsc2731` (`24C101`) via `tools/a2c27/gen_milestone_c.py` (`0 unlifted`, `0 raw 27.3.1 pointers`, `0 missing ivars`) and is **called live from SpringBoard**:
1. `bp27_mc_ce_rootScaleToFill` (`0x22ab322cc`, 2 insns) → `SBContinuousExposeRootSwitcherModifier shouldScaleContentToFillBoundsAtIndex:`
2. `bp27_mc_ce_rootNonuniform` (`0x22ab322d4`, 2 insns) → `SBContinuousExposeRootSwitcherModifier shouldUseNonuniformSnapshotScalingForLayoutRole:inAppLayout:`
3. `bp27_mc_resize_maskedCorners` (`0x22abdd494`, 2 insns) → `SBItemResizeGestureSwitcherModifier maskedCornersForIndex:` (`0xf` all-corner rounding in Windowed Apps)
4. `bp27_mc_home_cardScale` (`0x22a967004`, 16 insns) → `SBHomeGestureSwitcherModifier _switcherCardScale` (reads `[[self switcherSettings] deckSwitcherPageScale]`)

## Audited & Deferred Until `16.0` Super/Ivar Bridges Exist
- `drag_shadowStyle` (`0x22aafc2dc`, 46 insns) & `drag_dimmingAlpha` (`0x22aafbff8`, 36 insns): require `_objc_msgSendSuper2` + `SBFlexibleWindowingWindowDragSwitcherModifier._selectedDisplayItem` aliasing.
- `ce_blurDelay` (`0x22a6f8aa0`, 55 insns): requires `_displayItemsChangingSize` (absent in `16.0`).
- `ce_fadeInSplit` (`0x22a6f8b7c`, 64 insns): requires `_displayItemsChangingPosition` + `_isFromPeek` (absent in `16.0`).

## Kill Switch
- `<jbroot>/tmp/Backport27.off.lift_switcher` (default **ON**).
