# Wave 1 — Complete `SBFlexibleWindowingAutoLayoutController` & `SBWindowing*` Data Model

## Exact Measured Results (`27.3.1 24C101`)
- **Reusable batch lifter added:** `Backport27/tools/a2c27/batch_lift27.py` powered by cached `ipsw class-dump --re -V` indexes (`sb_2731_re.txt` 207,533 lines, `sb_160_re.txt` 127,276 lines, `suiwk_2731_re.txt` 353 lines, `sbd_2731_re.txt` 434 lines).
- **Exact `27.3.1` `SBSwitcherWindowingSettings` defaults decoded from `0x22ac2f0dc` (1,931 insns)** (confirming `BP27WindowingTree.m`):
  - `numberOfVisibleItemsPerGroup = 3`, `numberOfRowsWhileInAppOnEmbeddedDisplay = 4`, `numberOfRowsWhileInAppOnExternalDisplay = 4`, `numberOfRowsWhileInAppOnExternalDisplayHighRes = 5`, `externalDisplayHighResVerticalResolution = 1440`
  - `stripsHoverRevealZoneWidthFixed = 5.0`, `stripDropZoneMultiplier = 0.5`, `changeFocusOnClickDown = 1`, `stageOccludedAppScaleFactor = 1.0`, `flexibleStageOccludedAppMaxHeightReduction = 4.0`, `updateWindowLayerFullOcclusion = 1`, `secondsToResetSwitcherListAfterTransition = 5.0`, `initialScaleForSplitViewHandles = 0.75`, `maxHomeScreenDimmingAlphaForNonFullscreen = 0.5`, `maxHomeScreenDimmingAlphaResponse = 0.8`, `minimumWindowWidthDuringPairResize = 300.0`, `allLiveAppsHaveActiveAppearance = 1`, `switcherPileCardMinimumPeekAmount = 25.0`, `hiddenWindowsPillSwipeToDismissHeightFraction = 0.5`.
- **`BP27LiveAutoLayout.m` upgraded:** Now logs exact per-item `input -> computed -> applied` position deltas (`id:(x0,y0)->(x1,y1)`) on discrete frame changes while keeping signature caching for 120 Hz scroll smoothness.
- **`BP27Wave1Lift.gen.c` (`gen_wave1.py`):** **6 lifted (53 insns, 0 unlifted, `verify_errs=0`), 8 honestly skipped**:
  - LIFTED: `SBWindowingStrip` (`-isEqual:`, `-hash`, `-appLayoutsInStrip`), `SBWindowingLayoutFormatAdapter` (`-layoutRequests`, `-layoutRoleToLayoutAttributes`, `-unlockedEnvironmentState`).
  - SKIPPED (honest blocker reasons): `+emptyStrip` / `-initWithAppLayoutsInStrip:` / `SnapPadding -_statusBarHeight` (cold outlined `dispatch_once` stubs), `-copyWithZone:` (`struct _NSZone *`), `-containsDisplayItem:` (stack block closure), `_createLayoutRoleToLayoutAttributesMap` / `_modifySizeAndPosition...` (`SBDisplayItemTileConfigurationMake` / `27.3.1`-only `SBDisplayItemLayoutAttributes` methods), `parse:argumentType:...` (`SBWindowingLayoutFormatParser`).
- **Role cap safety:** `maximumNumberOfAppsOnStage` remains default `4` (opt-in `7` via `Backport27.enable.seven_windows`) until `SBDisplayItemLayoutAttributes` tile/split deltas are replaced in Wave 2/4.

## Verification
- `proof_autolayout_all17.py`: **976/976 BIT-EXACT + 6/6 SMOKE + 17/17 SYMBOLS**
- `proof_wave1.py`: **10/10 BIT-EXACT** (`SBWindowingStrip hash` + `appLayoutsInStrip`) + strict `-Wall -Wextra -Werror` compile
- `bp27_wave1_preflight_all()` wired live in `BP27WindowManagerSlice.m`
