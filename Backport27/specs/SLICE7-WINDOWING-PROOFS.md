# Slice 7 — Verified `27.3.1` Windowing Geometry & Physics Constants

Summary of every constant and behavioral rule decoded directly from iPadOS 27.3.1 (`24C101`) ARM64e machine code and verified against iPadOS 16.0 (`20A8372`).

## 1. `SBFluidSwitcherAnimationSettings` (Unicorn 2.1.4 side-by-side execution, iPad idiom = 1)
| Method | 16.0 addr | 27.3.1 addr | Result |
|---|---|---|---|
| `_setHomeGestureAnimationDefaultValues` | `0x1c5f106fc` | `0x22a44df90` | **8/8 springs updated** (zeroed `retargetImpulse`, unified top/bottom row curves) — ported in `WindowManager/BP27SwitcherAnimations.m` |
| `setDefaultValues` | `0x1c5f0f074` | `0x22a44bfd4` | **`homeScreenOpacitySettings` changed** (`0.601 / 0.444` → **`1.0 / 0.230`**); `backdropBlurSettings` (`0.776/0.574/0.006`) and `homeScreenScaleSettings` (`0.783/0.702`) identical — ported in `WindowManager/BP27SwitcherAnimations.m` |
| `_setTopAffordanceTransitionDefaultValues` | `0x1c5f104c8` | `0x22a44dac8` | **Identical** (`13/13` keys, 0 diffs) |
| `_setEntityPresentationDefaultValues` | `0x1c5f10634` | `0x22a44dc34` | **Identical** (`1/1` key, 0 diffs) |
| `_setKeyboardShortcutDefaultValues` | `0x1c5f10674` | `0x22a44dc74` | **Identical** (`4/4` keys, 0 diffs) |

## 2. `SBSwitcherChamoisSettings` (16.0) vs `SBSwitcherWindowingSettings` (27.3.1)
- Shadows identical: `rimShadowOpacity = 0.15`, `rimShadowRadius = 0.5`, `diffuseShadowOpacity = 0.35`, `diffuseShadowRadius = 70.0`.
- `maximumNumberOfAppsOnStage = 4` (16.0) was **removed** in 27.3.1. *(Not blindly raised in 16.0 yet until `SBLayoutRole` bounds are fully audited.)*
- New 27.3.1 constants extracted:
  - `switcherCornerRadius = 10.0`
  - `minimumWindowWidthDuringPairResize = 300.0`
  - `pairResizeGestureTranslationBeforeMinimization = 200.0`
  - `pairResizeRubberbandingRangeWhenMinimizationIsPossible = 100.0`
  - `liveResizeSceneUpdateTimeThreshold = 0.1`
  - `butterflyPairResizeMaximizationThresholdScreenWidthPercentage = 0.25`
  - `splitResizeAnimationSettings`: `response = 0.457`, `trackingDampingRatio = 0.85`, `trackingResponse = 0.15`

## 3. `SBSwitcherFlexibleWindowingSnapPaddingSettings` (`27.3.1` `0x22ac2d958`)
- `edgePadding = 0.0`
- `fullScreenSnapPadding = 5.0`
- `interItemPadding = 10.0`
- `multiAppCenterPadding = 10.0`
- `singleAppCenterPadding = 20.0`

## 4. `SBFlexibleWindowingAutoLayoutController` (`27.3.1` ARM64e proofs)
| Method | 27.3.1 addr | Verification |
|---|---|---|
| `_isDockVisibleForBoundingBox:configuration:slideOverItem:` | `0x22a677ff8` | **360/360** bit-exact (`proof_dock_visible.py`) |
| `_isStripVisibleForBoundingBox:configuration:effectiveStripWidth:slideOverItem:` | `0x22a677d68` | **432/432** bit-exact (`proof_strip_visible.py`, incl. RTL) |
| `_stageAreaForBoundingBox:configuration:effectiveStripWidth:slideOverItem:` | `0x22a677e90` | **120/120** bit-exact (`proof_stage_area.py`, status-bar collapse + `prefersStripHidden`) |
| `_boundingBoxForSpace:configuration:` | `0x22a677830` | Exact min/max across all items including Slide-Over |
| `_updateOccupiedAreaForSpace:configuration:` | `0x22a676fb8` | Exact clipped 2D union area (zero double counting) |
| `_updateOcclusionStatusForItemsInSpace:containerBounds:` | `0x22a676d24` | Exact multi-rect occlusion + Slide-Over `sceneRelevancyHint=1` / `overlapped=NO` rule |
| `_updateOwnedRectEdgesForSpace:configuration:` | `0x22a678268` | Front-to-back corner ownership (`owned` vs `intersected`) |
| `_updateGroupingsOnSpace:windowingConfiguration:` | `0x22a677220` | Excludes overlapped & Slide-Over; positive vertical overlap; gap `<= interItemSpacing` |

## 5. `SBAppSwitcherSettings` (`16.0`: 102 sels vs `27.3.1`: 110 sels)
- Replaced `chamoisSettings` / `orbGestureSettings` with `windowingSettings`, `sceneRelevancySettings`, `centerWindowSizingSettings`, and peeking/aspect-ratio/snapshot settings.
