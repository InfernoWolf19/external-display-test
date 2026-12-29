# Extended Shared `SB*` Lift Pass (`BP27Ext13Lift.gen.c`)

Strictly-audited pass across 24 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+177 surviving methods (+4,067 insns, 0 scrubbed, +126 live hooks, 177/177 compiled `-Wall -Wextra -Werror`, 24/24 Unicorn bit-exact, 0 verify errors, 0 raw ivars, 0 raw `self+offset`, 0 dangling ADRP, 0 missing `dsc160` gsyms)**.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBApplicationBlurContentView` | 20 | 11 | 409 | 9 |
| `SBClickGestureRecognizer` | 19 | 17 | 295 | 2 |
| `SBCornerPencilPanGestureRecognizer` | 18 | 13 | 452 | 6 |
| `SBDeviceApplicationSceneClassicAccessoryView` | 20 | 8 | 167 | 12 |
| `SBDeviceApplicationSceneClassicWrapperView` | 18 | 15 | 245 | 3 |
| `SBDeviceApplicationSceneOverlayViewProvider` | 20 | 9 | 109 | 11 |
| `SBDeviceApplicationSceneStatusBarBreadcrumbProvider` | 18 | 6 | 103 | 12 |
| `SBDisplayReferenceModeMonitor` | 19 | 5 | 210 | 14 |
| `SBIsolatedSceneOrientationFollowingWrapperViewController` | 18 | 11 | 329 | 7 |
| `SBLayoutElement` | 16 | 8 | 260 | 8 |
| `SBNotchedStatusBarProximityBacklightPolicyEnablementCondition` | 16 | 8 | 59 | 8 |
| `SBPIPContentViewLayoutContext` | 20 | 3 | 59 | 17 |
| `SBPIPControllerCoordinator` | 19 | 8 | 142 | 11 |
| `SBPIPStashTabSuppressionPolicyProvider` | 19 | 4 | 69 | 15 |
| `SBRemoteTransientOverlayPresentationRequest` | 19 | 1 | 33 | 18 |
| `SBRemoteTransientOverlaySessionManager` | 19 | 0 | 0 | 19 |
| `SBRestartTransitionRequest` | 17 | 4 | 25 | 13 |
| `SBSceneLayoutWhitePointAdaptationController` | 18 | 8 | 421 | 10 |
| `SBSceneViewController` | 18 | 14 | 182 | 4 |
| `SBStatusBarStateProvider` | 10 | 5 | 19 | 5 |
| `SBSystemUISceneController` | 17 | 1 | 19 | 16 |
| `SBSystemUIScenesCoordinator` | 23 | 0 | 0 | 23 |
| `SBTraitsOrientedContentViewControllerView` | 17 | 15 | 463 | 2 |
| `SBWallpaperPreviewSnapshotCache` | 16 | 5 | 124 | 11 |

## Skip Breakdown

- `raw 27.3.1 ivar offset`: **149**
- `verify fail`: **65**
- `unresolvable gsym(s)`: **14**
- `27.3.1-only cls`: **9**
- `27.3.1-only ivar(s)`: **9**
- `missing 16.0 gsym`: **2**
- `too large (655 insns > 220)`: **1**
- `too large (407 insns > 220)`: **1**
- `too large (241 insns > 220)`: **1**
- `too large (261 insns > 220)`: **1**
- `too large (242 insns > 220)`: **1**
- `custom struct arg`: **1**
- `abi mismatch`: **1**
- `too large (224 insns > 220)`: **1**
- `too large (1475 insns > 220)`: **1**
- `too large (290 insns > 220)`: **1**
