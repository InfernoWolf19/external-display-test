# Extended Shared `SB*` Lift Pass (`BP27Ext16Lift.gen.c`)

Strictly-audited pass across 24 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **118 raw → 1 scrubbed → +117 surviving methods (+2,025 insns, +79 live hooks, 117/117 compiled `-Wall -Wextra -Werror`, 12/12 Unicorn bit-exact, 0 verify errors, 0 raw ivars, 0 raw `self+offset`, 0 dangling ADRP, 0 missing `dsc160` gsyms)**.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBBlurViewCoordinator` | 9 | 1 | 36 | 8 |
| `SBDeviceApplicationSceneViewPlaceholderContentViewProvider` | 9 | 4 | 143 | 5 |
| `SBFluidDismissalState` | 12 | 4 | 12 | 8 |
| `SBHardwareButtonGestureParametersProviderBase` | 9 | 4 | 68 | 5 |
| `SBInvalidationDodgingModifierEventResponse` | 10 | 10 | 76 | 0 |
| `SBKeyboardDismissalManager` | 10 | 1 | 2 | 9 |
| `SBLayoutStateTransitionContext` | 10 | 2 | 78 | 8 |
| `SBLoginAppSceneHoster` | 10 | 0 | 0 | 10 |
| `SBMainDisplaySystemGestureManager` | 10 | 7 | 107 | 3 |
| `SBNotchedStatusBarProximityBacklightPolicy` | 9 | 3 | 66 | 6 |
| `SBPIPBackdropView` | 10 | 8 | 168 | 2 |
| `SBPIPEnvironmentDependentOverrideAssertion` | 10 | 8 | 111 | 2 |
| `SBPIPMorphAnimatorDataSource` | 11 | 2 | 66 | 9 |
| `SBRecentAppLayoutsPersister` | 10 | 2 | 26 | 8 |
| `SBRotationDodgingModifier` | 11 | 11 | 159 | 0 |
| `SBSceneDisconnectionManager` | 10 | 1 | 44 | 9 |
| `SBSceneIdentityProvider` | 10 | 9 | 112 | 1 |
| `SBSceneLayoutCoordinateSpace` | 11 | 11 | 210 | 0 |
| `SBTraitsOrientedContentViewController` | 11 | 9 | 92 | 2 |
| `SBTransientOverlayPresentWorkspaceTransaction` | 10 | 6 | 147 | 4 |
| `SBTransientOverlayPresentationRequest` | 10 | 3 | 50 | 7 |
| `SBTransientOverlayWallpaperEffectView` | 8 | 7 | 137 | 2 |
| `SBUIAnimationControllerActivatingAndDeactivatingAppTransitionContextProvider` | 10 | 2 | 67 | 8 |
| `SBWindowLevelAssertion` | 8 | 3 | 65 | 5 |

## Skip Breakdown

- `raw 27.3.1 ivar offset`: **75**
- `verify fail`: **17**
- `unresolvable gsym(s)`: **12**
- `27.3.1-only ivar(s)`: **5**
- `27.3.1-only cls`: **2**
- `too large (258 insns > 220)`: **1**
- `too large (256 insns > 220)`: **1**
- `too large (739 insns > 220)`: **1**
- `too large (292 insns > 220)`: **1**
- `custom struct arg`: **1**
- `abi mismatch`: **1**
- `too large (255 insns > 220)`: **1**
- `too large (221 insns > 220)`: **1**
- `too large (223 insns > 220)`: **1**
- `too large (278 insns > 220)`: **1**
