# Extended Shared `SB*` Lift Pass (`BP27Ext11Lift.gen.c`)

Strictly-audited pass across 22 uncovered core `SB*` classes (`max_insns=220`): **+250 surviving lifted methods (+4,301 insns, 196 live hooks, 72/72 Unicorn bit-exact; 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms, 0 ABI mismatches)**.

Post-lift audit filtered `1` missing `dsc160` gsym (`_SBFInterfaceOrientationDescription`), quarantined `39` raw `27.3.1` `self+offset` methods, and fixed `3` `CALLFN` + `1` `CALLMSG` return kinds.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBApplicationSceneEntity` | 25 | 20 | 301 | 5 |
| `SBApplicationSceneHandle` | 27 | 14 | 130 | 13 |
| `SBBarSwipeAffordanceController` | 24 | 10 | 113 | 14 |
| `SBControlCenterModuleTransientOverlayViewController` | 21 | 15 | 121 | 6 |
| `SBDeviceApplicationRemoteTransientOverlayViewProvider` | 30 | 25 | 428 | 5 |
| `SBDeviceApplicationScenePlaceholderContentContext` | 20 | 6 | 74 | 14 |
| `SBDeviceApplicationSceneStatusBarStateProvider` | 25 | 19 | 492 | 6 |
| `SBDeviceApplicationSceneStatusBarStateProxy` | 29 | 21 | 379 | 8 |
| `SBHomeGesturePanGestureRecognizer` | 33 | 27 | 566 | 6 |
| `SBHomeHardwareButtonGestureRecognizerConfiguration` | 21 | 11 | 32 | 10 |
| `SBLayoutState` | 20 | 10 | 322 | 10 |
| `SBMainScreenActiveInterfaceOrientationWindow` | 27 | 20 | 597 | 7 |
| `SBMainWorkspaceTransitionRequest` | 23 | 16 | 165 | 7 |
| `SBModalUIFluidDismissGestureManager` | 25 | 15 | 285 | 10 |
| `SBPIPMorphAnimatorController` | 27 | 5 | 43 | 22 |
| `SBSceneManager` | 20 | 2 | 48 | 18 |
| `SBStartupTransitionContext` | 29 | 4 | 25 | 25 |
| `SBSystemUIScenesCoordinator` | 23 | 8 | 24 | 15 |
| `SBTraitsEmbeddedDisplayPipelineManager` | 23 | 10 | 233 | 13 |
| `SBWorkspaceTransientOverlayTransitionContext` | 20 | 19 | 151 | 1 |
| `SBWorkspaceTransitionContext` | 22 | 5 | 46 | 17 |
| `SBWorkspaceTransitionRequest` | 29 | 8 | 96 | 21 |

## Skip Breakdown

- `raw 27.3.1 ivar offset`: **132**
- `verify fail`: **70**
- `27.3.1-only cls`: **26**
- `unresolvable gsym(s)`: **16**
- `27.3.1-only ivar(s)`: **4**
- `too large (268 insns > 220)`: **1**
- `too large (296 insns > 220)`: **1**
- `too large (545 insns > 220)`: **1**
- `too large (457 insns > 220)`: **1**
- `too large (461 insns > 220)`: **1**
- `missing 16.0 gsym`: **1**
