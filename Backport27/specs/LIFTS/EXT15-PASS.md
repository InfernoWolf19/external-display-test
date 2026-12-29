# Extended Shared `SB*` Lift Pass (`BP27Ext15Lift.gen.c`)

Strictly-audited pass across 24 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **149 raw → 4 scrubbed → +145 surviving methods (+2,802 insns, +95 live hooks, 145/145 compiled `-Wall -Wextra -Werror`, 24/24 Unicorn bit-exact, 0 verify errors, 0 raw ivars, 0 raw `self+offset`, 0 dangling ADRP, 0 missing `dsc160` gsyms)**.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAppStatusBarTransitionInfo` | 12 | 2 | 4 | 10 |
| `SBApplicationSceneBackgroundView` | 11 | 10 | 75 | 1 |
| `SBApplicationSceneUpdateTransaction` | 13 | 8 | 135 | 5 |
| `SBAsymmetricalCornerRadiusWrapperView` | 12 | 12 | 233 | 0 |
| `SBDashBoardStatusBarController` | 11 | 0 | 0 | 11 |
| `SBElasticRouteDisplayContext` | 11 | 1 | 2 | 10 |
| `SBHomeScreenBackdropViewBase` | 13 | 7 | 81 | 6 |
| `SBKeyboardBrightnessController` | 13 | 5 | 6 | 8 |
| `SBPIPPinchGestureRecognizer` | 12 | 12 | 470 | 0 |
| `SBPIPRotationGestureRecognizer` | 12 | 12 | 470 | 0 |
| `SBPIPStashedMaskView` | 13 | 11 | 308 | 2 |
| `SBPanSystemGestureRecognizer` | 12 | 11 | 211 | 1 |
| `SBPlatterHomeGestureManager` | 12 | 5 | 300 | 7 |
| `SBSceneDataStore` | 13 | 0 | 0 | 13 |
| `SBStatusBarContainer` | 9 | 2 | 20 | 7 |
| `SBSwitcherKeyboardSuppressionMode` | 12 | 1 | 31 | 11 |
| `SBSystemGestureWorkspaceTransaction` | 12 | 10 | 73 | 2 |
| `SBTraitsPipelineBlockBasedPolicySpecifier` | 9 | 2 | 4 | 7 |
| `SBTraitsPipelineManager` | 11 | 4 | 50 | 7 |
| `SBTransientOverlayDismissalRequest` | 12 | 6 | 104 | 6 |
| `SBUIStartupFromOverlayAnimationController` | 12 | 10 | 69 | 2 |
| `SBUIStartupToUserSetupAppZoomInAnimationController` | 11 | 8 | 71 | 3 |
| `SBViewSnapshotProvider` | 12 | 3 | 46 | 9 |
| `SBWaitForSceneContentAvailableTransaction` | 10 | 7 | 89 | 3 |

## Skip Breakdown

- `raw 27.3.1 ivar offset`: **80**
- `verify fail`: **23**
- `unresolvable gsym(s)`: **18**
- `27.3.1-only ivar(s)`: **4**
- `missing 16.0 gsym`: **2**
- `too large (229 insns > 220)`: **1**
- `27.3.1-only cls`: **1**
- `too large (329 insns > 220)`: **1**
- `too large (232 insns > 220)`: **1**
