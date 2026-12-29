# Extended Shared `SB*` Lift Pass (`BP27Ext19Lift.gen.c`)

Strictly-audited pass across 30 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+109 newly lifted methods (+2559 insns, 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms)**.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBApplicationSceneHandleRequest` | 8 | 2 | 4 | 6 |
| `SBBlurItemContainerSwitcherEventResponse` | 7 | 7 | 108 | 0 |
| `SBCenterWindowPagePresentationSwitcherModifier` | 7 | 4 | 145 | 4 |
| `SBContinuousExposeIdentifierSlideModifier` | 8 | 6 | 366 | 2 |
| `SBContinuousExposeWindowDropSwitcherModifier` | 8 | 5 | 117 | 3 |
| `SBDisplayItemLayoutAttributes` | 6 | 3 | 45 | 3 |
| `SBDodgingItemPreference` | 8 | 3 | 6 | 5 |
| `SBDraggingSystemManager` | 8 | 0 | 0 | 8 |
| `SBInsertionSwitcherModifierEvent` | 7 | 6 | 102 | 1 |
| `SBMixedGridToHomeSwitcherModifier` | 6 | 2 | 147 | 5 |
| `SBMutableTransientOverlayPresentationRequest` | 8 | 2 | 32 | 6 |
| `SBPBAppLayout` | 6 | 1 | 2 | 5 |
| `SBPBAppLayoutList` | 6 | 5 | 209 | 1 |
| `SBPBDisplayItem` | 6 | 4 | 153 | 2 |
| `SBPIPCompoundAssertion` | 6 | 0 | 0 | 6 |
| `SBPIPContentContext` | 7 | 0 | 0 | 7 |
| `SBPIPContentViewLayoutSizePreferences` | 9 | 1 | 25 | 8 |
| `SBPIPDefaultPositionHyperregionComposer` | 6 | 0 | 0 | 6 |
| `SBPulseTransitionSwitcherModifier` | 7 | 6 | 297 | 2 |
| `SBRecentDisplayItemsDataStore` | 6 | 0 | 0 | 6 |
| `SBRemovalSwitcherModifierEvent` | 8 | 7 | 118 | 1 |
| `SBSceneResizeGestureRootSwitcherModifier` | 7 | 7 | 160 | 0 |
| `SBShelfIconBounceTransitionModifier` | 6 | 5 | 81 | 2 |
| `SBSwitcherLayoutCalculations` | 7 | 4 | 29 | 3 |
| `SBSwitcherLayoutCalculationsCacheValidityToken` | 9 | 2 | 6 | 7 |
| `SBTraitsSwitcherPolicySpecifier` | 7 | 5 | 106 | 2 |
| `SBUIStartupToLoginWindowAnimationController` | 8 | 5 | 42 | 3 |
| `SBWindowDefaultLayoutStrategy` | 8 | 5 | 20 | 3 |
| `SBWindowedAccessoryViewController` | 8 | 8 | 90 | 0 |
| `SBiPadOSPlatformSwitcherModifier` | 8 | 4 | 149 | 4 |

## Skip Breakdown

- `raw 27.3.1 ivar offset`: **60**
- `verify fail`: **22**
- `unresolvable gsym(s)`: **8**
- `27.3.1-only cls`: **5**
- `27.3.1-only ivar(s)`: **4**
- `abi mismatch`: **4**
- `custom struct arg`: **3**
- `too large (352 insns > 220)`: **1**
- `too large (349 insns > 220)`: **1**
- `too large (561 insns > 220)`: **1**
- `too large (227 insns > 220)`: **1**
- `too large (315 insns > 220)`: **1**
