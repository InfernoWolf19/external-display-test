# Phase 2 — `SBFlexibleWindowing*` & `SBWindowing*` Full Tree + 17/17 Block-Complete AutoLayout

**Status:**
- **AutoLayout (`BP27AutoLayoutLift.gen.c`):** **17/17 methods + 8/8 stack-block closures = 4,985 ARM64e insns, 0 unlifted, 0 live raw `27.3.1` pointers, `-Wall -Werror` clean.**
- **Windowing Tree (`BP27WindowingTree.{h,m}`):** **All 24/24** `27.3.1` `SBFlexibleWindowing*` (10) & `SBWindowing*` (14) classes + `SBDockToStageZoomWindowingModifier` + `SBSwitcherWindowingSettings` defaults implemented, aliased into `BP27LiftRT`, host-tested (**6/6 suites**), and live-wired into `BP27WindowingAdapter.m` & `BP27SwitcherLiveFixes.m`.
- **Device verification:** Pending on-device test.

## 1. Completed `17/17 + 8/8` AutoLayout Block-Closure Lift (`a2c27.py`)
Added `ccmn`, `block_map`, and `desc_map` support to `tools/a2c27/a2c27.py`. All 8 stack-block descriptors in `27.3.1` have `copy/dispose` absent (`0xc0000000` / `0xc0008000`) and emit clean static `BP27BlockDesc` structs + `LIFT27_FNADDR(bp27_blk_*)` invoke pointers signed natively via `LIFT27_PAC(0, ...)`:

| Block | 27.3.1 VA Range | Insns | Calls |
|---|---|---:|---|
| `bp27_blk_bbox_enum` | `0x22a6779f4..0x22a677adc` | 58 | `frame` |
| `bp27_blk_expose_b0` | `0x22a679bd0..0x22a679bfc` | 11 | *(pure)* |
| `bp27_blk_expose_b1` | `0x22a679bfc..0x22a679c78` | 31 | *(pure)* |
| `bp27_blk_expose_b2` | `0x22a679c78..0x22a679d30` | 46 | *(pure)* |
| `bp27_blk_expose_b3` | `0x22a679d30..0x22a679dac` | 31 | *(pure)* |
| `bp27_blk_expose_b4` | `0x22a679dac..0x22a679edc` | 76 | *(pure; added `ccmn`)* |
| `bp27_blk_expose_b5` | `0x22a679edc..0x22a67a0cc` | 124 | *(pure)* |
| `bp27_blk_expose_b6` | `0x22a67a0cc..0x22a67a19c` | 52 | *(pure)* |

Result: **`LIVE RAW 27.3.1 POINTERS REMAINING: 0`** across all 4,985 instructions.

## 2. All 24 `27.3.1` Windowing Classes Mapped & Implemented (`BP27WindowingTree.{h,m}`)
| `27.3.1` Class | `Backport27` Class | Group |
|---|---|---|
| `SBFlexibleWindowingAutoLayoutController` | `BP27FlexibleWindowingAutoLayoutController` (+ lifted `.gen.c`) | Layout |
| `SBFlexibleWindowingAutoLayoutGroup` | `BP27AutoLayoutGroup` | Layout |
| `SBFlexibleWindowingAutoLayoutItem` | `BP27AutoLayoutItem` | Layout |
| `SBFlexibleWindowingAutoLayoutSpace` | `BP27AutoLayoutSpace` | Layout |
| `SBFlexibleWindowingArcSwipeSwitcherModifier` | `BP27FlexibleWindowingArcSwipeSwitcherModifier` | Gesture |
| `SBFlexibleWindowingExposeToHomePeekWindowingModifier` | `BP27FlexibleWindowingExposeToHomePeekWindowingModifier` | Transition |
| `SBFlexibleWindowingHomeGestureSwitcherModifier` | `BP27FlexibleWindowingHomeGestureSwitcherModifier` | Gesture |
| `SBFlexibleWindowingItemResizeGestureSwitcherModifier` | `BP27FlexibleWindowingItemResizeGestureSwitcherModifier` | Gesture |
| `SBFlexibleWindowingToAppExposeWindowingModifier` | `BP27FlexibleWindowingToAppExposeWindowingModifier` | Transition |
| `SBFlexibleWindowingWindowDragSwitcherModifier` | `BP27FlexibleWindowingWindowDragSwitcherModifier` | Gesture |
| `SBWindowingItemViewModel` | `BP27WindowingItemViewModel` | Model |
| `SBWindowingItemViewModelModifier` | `BP27WindowingItemViewModelModifier` | Modifier |
| `SBWindowingLayoutFormatAdapter` | `BP27WindowingLayoutFormatAdapter` | Parser |
| `SBWindowingLayoutFormatParser` | `BP27WindowingLayoutFormatParser` | Parser |
| `SBWindowingLayoutItemRequest` | `BP27WindowingLayoutItemRequest` | Parser |
| `SBWindowingModifier` | `BP27WindowingModifier` | Modifier |
| `SBWindowingModifierActivity` | `BP27WindowingModifierActivity` | Modifier |
| `SBWindowingModifierBase` | `BP27WindowingModifierBase` | Modifier |
| `SBWindowingModifierResponse` | `BP27WindowingModifierResponse` | Modifier |
| `SBWindowingStateModel` | `BP27WindowingStateModel` | Model |
| `SBWindowingStrip` | `BP27WindowingStrip` | Model |
| `SBWindowingSwitcherPersonality` | `BP27WindowingSwitcherPersonality` | Personality |
| `SBWindowingUsageMetric` | `BP27WindowingUsageMetric` | Metric (no-op CA sink) |
| `SBWindowingUsageStageItem` | `BP27WindowingUsageStageItem` | Metric |
| *(bonus shared with Phase 9)* `SBDockToStageZoomWindowingModifier` | `BP27DockToStageZoomWindowingModifier` | Transition |
| *(settings)* `SBSwitcherWindowingSettings` | `BP27WindowingSettings` | Settings |

## 3. Live SpringBoard Wiring (`BP27SwitcherLiveFixes.m` + `BP27WindowingAdapter.m`)
- `BP27_RegisterWindowingTreeClasses()` registers all 26 class aliases inside `BP27LiftRT`.
- `BP27_SharedPersonality()` tracks live `containerBounds` inside `bp27_layoutAttrsForContainerBounds`.
- `SBSwitcherChamoisSettings pinWindowEdgeForResizeMargin` returns `BP27WindowingSettings.sharedSettings.fullScreenSnapPadding` (`5.0 pt`) in `Windowed Apps` mode.
- `SBSwitcherChamoisSettings widthThresholdToHideContinuousExposeStripsForStageWithItemCount:bounds:chamoisLayoutAttributes:` returns `0.0` in `Windowed Apps` mode so the strip never pops automatically.
- Kill switch: `Backport27.off.lift_windowing` (default **ON**).

## 4. Honest Boundary Note
While all 24 classes are implemented, aliased, tested, and wired into `SBSwitcherChamoisSettings` + `BP27WindowingAdapter`, **stock `16.0` SpringBoard's visual traffic lights, menu bar, and switcher drag/resize/gesture internals still run `16.0` UI code until Phases 3 (`SystemUIWindowingKit`/`SBTopAffordanceViewController`), 4 (`SBMenuBar*`), and 5 (`SBFluidSwitcher*`/`SBContinuousExpose*`/`SBSwitcherController`) land.**

## Next Phase
Phase 3: Full `SBTopAffordanceViewController` (`85→50`, `+25/-60`) + Objective-C port of `SystemUIWindowingKit` (`WindowControlView`, `WindowControlsView`, `WindowControlsContextMenuAccessoryView`, `WindowControlsPrototypeSettings`, `SWKWindowControlsViewController`), cleanly replacing `16.0`'s 3-dot views inside `Windowed Apps` and `Stage Manager`.
