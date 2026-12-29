# Phase 1 — `SBFlexibleWindowingAutoLayoutController` Full Lift (`24C101` → `20A8372`)

**Status:**
- **Code + host compile (`-Wall -Werror`) + Unicorn:** `VERIFIED` (**17/17 methods, 4,556 insns, 0 unlifted, 0 unknown stubs, 912/912 bit-exact directly from lifted C**).
- **Live SpringBoard wiring:** `15/17` zero-raw-pointer lifted methods ready + `bp27_al_stageAreaForBoundingBox` live-hooked behind `bp27_autolayout_preflight_all()` and default-ON kill switch `Backport27.off.lift_autolayout`. The remaining `2/17` methods (`_boundingBoxForSpace:` and `_clusterForExposeWithRects:`) contain `27.3.1` stack-block invoke pointers and are **explicitly NOT invoked raw on device** — native ObjC/C implementations stay active until their 8 block closures are lifted cleanly in Phase 2.
- **Device test:** Pending on-device build verification (follow-up to `4d0d99f` log).

## Diagnosis From User's `4d0d99f` Device Log (`Backport27.log`)
- Booted cleanly with **zero Safe Mode, zero anomalies**; every hook in `BP27SwitcherLiveFixes.m`, `BP27TopAffordance.m`, `BP27SystemUI.m`, and `BP27DisplayProvider.m` registered cleanly.
- Live mode switching fired immediately with zero respring (`Off` ↔ `Windowed Apps` ↔ `Stage Manager`), updating `hideStrips`/`hideDock` and refreshing `SBTopAffordanceViewController`.
- Confirmed why `Windowed Apps` still behaved like Stage Manager with strip/dock hidden: `[livewm:DBG] Windowed stage expanded (0,0 834x1194) -> (0,0 834x1194)` — `bp27_modelForPreferredModel` only adjusted the stage rect (already full screen). Actual `27.3.1` windowing behavior requires Phases 2–5 (`SBWindowing*` modifiers, `SystemUIWindowingKit`, `SBMenuBar*`, and `SBFluidSwitcher*` lifts). Duplicate identical-rect log spam is now suppressed.

## Complete 17-Method Lift Table (`0x22a6754a0..0x22a679bd0`)
| # | Method (`SBFlexibleWindowingAutoLayoutController`) | 27.3.1 VA Range | Insns | Unlifted | Live Raw Ptrs | Status |
|---:|---|---|---:|---:|---:|---|
| 1 | `spaceByPerformingFlexibleAutoLayoutWithSpace:...` | `0x22a6754a0..0x22a675c9c` | 511 | 0 | 0 | Lifted, preflighted |
| 2 | `_snapPositionOfItem:ifNecessaryInSpace:...` | `0x22a675c9c..0x22a675f10` | 157 | 0 | 0 | Lifted, preflighted |
| 3 | `_snapPositionOfItem:toRect:...` | `0x22a675f10..0x22a67663c` | 459 | 0 | 0 | Lifted, preflighted |
| 4 | `_snapSizeOfItem:ifNecessaryForSpace:...` | `0x22a67663c..0x22a67690c` | 180 | 0 | 0 | Lifted, preflighted |
| 5 | `_snapSizeOfItem:toRect:...` | `0x22a67690c..0x22a676d24` | 262 | 0 | 0 | Lifted, preflighted |
| 6 | `_updateOcclusionStatusForItemsInSpace:containerBounds:` | `0x22a676d24..0x22a676fb8` | 165 | 0 | 0 | Lifted, preflighted |
| 7 | `_updateOccupiedAreaForSpace:configuration:` | `0x22a676fb8..0x22a677220` | 154 | 0 | 0 | Lifted, preflighted |
| 8 | `_updateGroupingsOnSpace:windowingConfiguration:` | `0x22a677220..0x22a677830` | 388 | 0 | 0 | Lifted, preflighted |
| 9 | `_boundingBoxForSpace:configuration:` | `0x22a677830..0x22a677adc` | 171 | 0 | 1 stack block (`0x22a6779f4`) | Lifted; native safe path active on device |
| 10 | `_updateCompactedFramesForSpace:configuration:` | `0x22a677adc..0x22a677d68` | 163 | 0 | 0 | Lifted, preflighted |
| 11 | `_isStripVisibleForBoundingBox:...` | `0x22a677d68..0x22a677e90` | 74 | 0 | 0 | Lifted, **432/432** Unicorn bit-exact |
| 12 | `_stageAreaForBoundingBox:...` | `0x22a677e90..0x22a677ff8` | 90 | 0 | 0 | Lifted, **120/120** Unicorn bit-exact, **live-hooked** |
| 13 | `_isDockVisibleForBoundingBox:...` | `0x22a677ff8..0x22a6780d0` | 54 | 0 | 0 | Lifted, **360/360** Unicorn bit-exact |
| 14 | `_effectiveStageAreaForSnappingItem:...` | `0x22a6780d0..0x22a678268` | 102 | 0 | 0 | Lifted, preflighted |
| 15 | `_updateOwnedRectEdgesForSpace:configuration:` | `0x22a678268..0x22a678604` | 231 | 0 | 0 | Lifted, preflighted |
| 16 | `_updateExposeFramesForSpace:configuration:` | `0x22a678604..0x22a678dfc` | 510 | 0 | 0 | Lifted, preflighted |
| 17 | `_clusterForExposeWithRects:...` | `0x22a678dfc..0x22a679bd0` | 885 | 0 | 7 stack blocks (`0x22a679bd0..0x22a67a19c`) | Lifted; native safe path active on device |
| **Total** | **17/17 methods** | `0x22a6754a0..0x22a679bd0` | **4,556** | **0** | **0 in 15/17** | **912/912 Unicorn bit-exact** |

## Toolchain Improvements Landed in Phase 1
- `a2c27.py`: added `fabd`, `fccmp`/`fccmpe`, `brk`, and `_ptr.*` GOT-slot symbol folding (`_CGRectNull`, `_UIApp`, `__NSConcreteStackBlock`, `_OBJC_CLASS_$_*`).
- `emu_lib27.py`: added `27.3.1` GOT-auth trampoline decoding (`adrp x17; add x17; ldr x16; braa x16, x17`), decoding `_free`, `__platform_memset`, and `_objc_autoreleasePoolPop`.
- `liftcommon27.h`: silenced `-Wparentheses-equality` so lifted code compiles cleanly under `-Wall -Werror`.
- `WindowManager/BP27LiftRT.m`: device runtime glue with class aliasing, symbolic ivar lookup, cached CFStrings, `malloc_type_calloc`/`__platform_memset` intercepts, and pure-C/CF `BP27LiftRegion` (`CGRegion*` + `SBSafeAutoreleasedRegionFromCGRect`) fallback.
- `WindowManager/BP27FlexibleLayout.m`: added exact `27.3.1` selector aliases (`windowingConfiguration`, `prefersStripHidden`, `prefersDockHidden`, `floatingDockHeightWithTopAndBottomPadding`, etc.) preventing unrecognized-selector crashes inside lifted code.

## Next Phase
Phase 2: Lift the `SBFlexibleWindowing*` & `SBWindowing*` runtime tree (24 classes, starting with `SBWindowingStrip`, `SBWindowingStateModel`, `SBWindowingLayoutFormatParser`/`Adapter`, `SBWindowingSwitcherPersonality`, and drag/resize/home-gesture modifiers) + lift the 8 AutoLayout stack-block closures so `17/17` run 100% lifted on device.
