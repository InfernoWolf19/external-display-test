# Extended Shared `SB*` Lift Pass (`BP27Ext23Lift.gen.c`)

Strictly-audited pass across 45 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+79 newly lifted methods (+1595 insns, 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms)**.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAccessoryWindowScene` | 2 | 2 | 10 | 0 |
| `SBAnyTopAffordanceInteractionMetric` | 3 | 0 | 0 | 3 |
| `SBAppSwitcherDomain` | 4 | 4 | 28 | 0 |
| `SBAppSwitcherPageServiceRemoteViewController` | 3 | 1 | 2 | 2 |
| `SBAppSwitcherScrollView` | 3 | 3 | 134 | 0 |
| `SBBackgroundFetchExternalRequest` | 2 | 0 | 0 | 2 |
| `SBBlurProgressSwitcherModifierEvent` | 4 | 4 | 48 | 0 |
| `SBControlCenterWindow` | 4 | 3 | 34 | 1 |
| `SBDisableWindowSceneStatusBarAlphaChangesAssertion` | 2 | 1 | 31 | 1 |
| `SBDisableWindowSceneStatusBarUserInteractionChangesAssertion` | 2 | 0 | 0 | 2 |
| `SBDodgingModifierEventResponse` | 3 | 3 | 10 | 0 |
| `SBDosidoScaleAnimationSwitcherEventResponse` | 3 | 3 | 38 | 0 |
| `SBExternalDisplayApplicationSceneSpecification` | 3 | 3 | 42 | 0 |
| `SBExternalDisplaySettingsDomain` | 4 | 4 | 28 | 0 |
| `SBExternalDisplaySystemGestureManager` | 3 | 1 | 1 | 2 |
| `SBExternalSettingsDefaults` | 3 | 2 | 18 | 1 |
| `SBFBSDisplayTransformer` | 1 | 0 | 0 | 1 |
| `SBFluidSwitcherModifierTimelineController` | 3 | 0 | 0 | 3 |
| `SBFluidSwitcherSheetMetricsCache` | 2 | 0 | 0 | 3 |
| `SBFluidSwitcherTitledButton` | 3 | 3 | 80 | 0 |
| `SBFluidSwitcherTouchPassThroughScrollView` | 4 | 2 | 47 | 2 |
| `SBGridSwitcherViewController` | 4 | 2 | 58 | 2 |
| `SBGridToFullScreenSwitcherModifier` | 3 | 2 | 78 | 1 |
| `SBInCallTransientOverlayPresentationContext` | 2 | 0 | 0 | 2 |
| `SBLayoutStateManager` | 3 | 1 | 3 | 2 |
| `SBMicroPIPTetheringMirrorView` | 2 | 2 | 99 | 0 |
| `SBOverridePresentationValueSwitcherModifier` | 2 | 2 | 75 | 0 |
| `SBPIPContentViewLayoutMetricsSizePolicy` | 2 | 0 | 0 | 2 |
| `SBPIPInterruptionDebouncingTimer` | 2 | 2 | 18 | 0 |
| `SBPIPMenuButton` | 3 | 0 | 0 | 3 |
| `SBPIPSceneContentPlaceholderView` | 2 | 2 | 72 | 0 |
| `SBPIPWindowLevelOverrideAssertion` | 3 | 3 | 63 | 0 |
| `SBPictureInPictureWindow` | 3 | 2 | 153 | 1 |
| `SBPreemptAnimationSwitcherEventResponse` | 3 | 3 | 29 | 0 |
| `SBReduceMotionSwitcherModifier` | 3 | 3 | 34 | 0 |
| `SBSceneResizeFluidGestureWorkspaceTransaction` | 3 | 3 | 72 | 0 |
| `SBScrollingSwitcherModifier` | 3 | 3 | 95 | 0 |
| `SBSnapshotWindow` | 3 | 3 | 45 | 0 |
| `SBSwitcherAccessoryLayoutElement` | 3 | 0 | 0 | 3 |
| `SBSwitcherModifierEvent` | 3 | 3 | 51 | 0 |
| `SBSwitcherModifierEventResponse` | 3 | 3 | 6 | 0 |
| `SBSwitcherModifierEventResponseSnapshot` | 2 | 0 | 0 | 2 |
| `SBSwitcherModifierEventSnapshot` | 2 | 0 | 0 | 2 |
| `SBSwitcherModifierTimelineEntry` | 2 | 0 | 0 | 2 |
| `SBTransientOverlayWindow` | 3 | 2 | 97 | 1 |

## Skip Breakdown

- `raw 27.3.1 ivar offset`: **21**
- `verify fail`: **13**
- `unresolvable gsym(s)`: **4**
- `27.3.1-only cls`: **3**
- `abi mismatch`: **1**
- `too large (414 insns > 220)`: **1**
- `too large (275 insns > 220)`: **1**
- `too large (245 insns > 220)`: **1**
- `27.3.1-only ivar(s)`: **1**
- `missing 16.0 gsym`: **1**
