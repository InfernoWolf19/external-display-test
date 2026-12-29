# Extended Shared `SB*` Lift Pass (`BP27Ext17Lift.gen.c`)

Strictly-audited pass across 18 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+105 surviving methods (+2,219 insns, 0 scrubbed, +73 live hooks, 105/105 compiled `-Wall -Wextra -Werror`, 27/27 Unicorn bit-exact, 0 verify errors, 0 raw ivars, 0 raw `self+offset`, 0 dangling ADRP, 0 missing `dsc160` gsyms)**.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBApplicationSceneViewController` | 9 | 7 | 103 | 2 |
| `SBDisplayItemLayoutAttributesCalculator` | 9 | 4 | 121 | 5 |
| `SBDodgingModifier` | 11 | 9 | 91 | 2 |
| `SBHardwareButtonGestureParameters` | 8 | 5 | 116 | 3 |
| `SBKeyboardHomeAffordanceAssertion` | 7 | 3 | 79 | 4 |
| `SBLayoutStateSceneIdentityProvider` | 10 | 8 | 121 | 2 |
| `SBLogWindowController` | 9 | 6 | 79 | 3 |
| `SBPreferenceChangeDodgingModifier` | 9 | 8 | 273 | 1 |
| `SBRemoteTransientOverlayDismissalRequest` | 9 | 2 | 33 | 7 |
| `SBRemovalDodgingModifier` | 9 | 8 | 189 | 1 |
| `SBRootDodgingLayerModifier` | 10 | 10 | 357 | 0 |
| `SBSceneOrientationFollowingWindowRootViewController` | 9 | 9 | 181 | 0 |
| `SBStartupTransitionController` | 7 | 2 | 23 | 5 |
| `SBStatusBarPartVisibilityAssertion` | 8 | 5 | 121 | 3 |
| `SBSwitcherModelRemovalResults` | 8 | 0 | 0 | 8 |
| `SBWindowDragInteraction` | 9 | 9 | 110 | 0 |
| `SBWindowSelfHostWrapper` | 9 | 1 | 33 | 8 |
| `SBWindowedAccessoryView` | 9 | 9 | 189 | 0 |

## Skip Breakdown

- `raw 27.3.1 ivar offset`: **33**
- `verify fail`: **16**
- `unresolvable gsym(s)`: **4**
- `27.3.1-only cls`: **1**
