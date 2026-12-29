# Extended Shared `SB*` Lift Pass (`BP27Ext14Lift.gen.c`)

Strictly-audited pass across 24 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+148 surviving methods (+2,964 insns, 0 scrubbed, +105 live hooks, 148/148 compiled `-Wall -Wextra -Werror`, 36/36 Unicorn bit-exact, 0 verify errors, 0 raw ivars, 0 raw `self+offset`, 0 dangling ADRP, 0 missing `dsc160` gsyms)**.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAffordancePresenceController` | 17 | 4 | 18 | 13 |
| `SBAppSwitcherModel` | 17 | 0 | 0 | 17 |
| `SBAutoPIPWorkspaceTransaction` | 16 | 12 | 96 | 4 |
| `SBBarSwipeAffordanceViewController` | 17 | 17 | 133 | 0 |
| `SBCornerFingerPanGestureRecognizer` | 13 | 8 | 341 | 6 |
| `SBDeviceApplicationSceneEntity` | 15 | 5 | 106 | 10 |
| `SBDisplayBrightnessController` | 16 | 3 | 10 | 13 |
| `SBDisplayPowerLogEntry` | 15 | 5 | 10 | 10 |
| `SBFloorDodgingLayerModifier` | 15 | 9 | 377 | 6 |
| `SBHomeScreenBackdropView` | 18 | 13 | 247 | 5 |
| `SBInsertionDodgingModifier` | 17 | 14 | 313 | 3 |
| `SBKeyboardHomeAffordanceController` | 12 | 3 | 5 | 9 |
| `SBLayoutStateTransitionCoordinator` | 14 | 3 | 81 | 11 |
| `SBMainStatusBarStateProvider` | 11 | 8 | 150 | 3 |
| `SBPIPPositionHyperregionLibrary` | 13 | 2 | 33 | 11 |
| `SBPIPSceneContentAdapter` | 14 | 6 | 10 | 8 |
| `SBPIPStashView` | 14 | 13 | 614 | 1 |
| `SBPlatterHomeGestureContext` | 16 | 3 | 23 | 13 |
| `SBSceneViewStatusBarAssertion` | 14 | 3 | 75 | 11 |
| `SBStatusBarReusePool` | 13 | 4 | 27 | 9 |
| `SBTraitsWindowParticipantDelegate` | 15 | 1 | 14 | 14 |
| `SBTransientOverlayDismissAllToAppsWorkspaceTransaction` | 13 | 7 | 238 | 6 |
| `SBWindowHidingManager` | 15 | 2 | 9 | 13 |
| `SBWindowLevelAssertionManager` | 9 | 4 | 80 | 5 |

## Skip Breakdown

- `raw 27.3.1 ivar offset`: **99**
- `verify fail`: **47**
- `unresolvable gsym(s)`: **18**
- `custom struct arg`: **10**
- `27.3.1-only cls`: **9**
- `27.3.1-only ivar(s)`: **3**
- `missing 16.0 gsym`: **3**
- `too large (224 insns > 220)`: **1**
- `const_addr_or_float`: **1**
- `too large (256 insns > 220)`: **1**
- `too large (511 insns > 220)`: **1**
- `too large (249 insns > 220)`: **1**
- `too large (303 insns > 220)`: **1**
- `too large (248 insns > 220)`: **1**
- `too large (313 insns > 220)`: **1**
- `too large (316 insns > 220)`: **1**
- `too large (263 insns > 220)`: **1**
- `too large (296 insns > 220)`: **1**
- `too large (231 insns > 220)`: **1**
- `abi mismatch`: **1**
