# Extended Shared `SB*` Lift Pass (`BP27Ext20Lift.gen.c`)

Strictly-audited pass across 46 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+179 newly lifted methods (+4286 insns, 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms)**.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAbstractTraitsSwitcherPolicySpecifier` | 5 | 2 | 32 | 3 |
| `SBAddModifierSwitcherEventResponse` | 6 | 5 | 19 | 1 |
| `SBAnimationCompletionDodgingModifierEvent` | 5 | 5 | 60 | 0 |
| `SBAppExposeToHomeSwitcherModifier` | 6 | 5 | 229 | 2 |
| `SBCenterWindowToFullScreenSwitcherModifier` | 5 | 1 | 58 | 5 |
| `SBContinuousExposeWindowDragRootSwitcherModifier` | 6 | 3 | 96 | 3 |
| `SBCornerFingerPanGestureSettings` | 5 | 3 | 59 | 2 |
| `SBCornerPencilPanGestureSettings` | 3 | 3 | 62 | 0 |
| `SBDeckSwitcherPanGestureWorkspaceTransaction` | 7 | 3 | 56 | 4 |
| `SBDeviceApplicationRemoteTransientOverlayPresentationContext` | 6 | 0 | 0 | 6 |
| `SBDisplayItemGridLayoutRestrictionInfo` | 7 | 2 | 3 | 5 |
| `SBEmitSBEventSwitcherEventResponse` | 6 | 6 | 149 | 0 |
| `SBExternalDisplayWindowSceneDelegate` | 6 | 2 | 28 | 4 |
| `SBFloatingDockWindow` | 7 | 6 | 220 | 1 |
| `SBFluidSwitcherIconImageContainerView` | 7 | 6 | 213 | 1 |
| `SBFluidSwitcherItemContainerLayer` | 7 | 5 | 48 | 2 |
| `SBFluidSwitcherModifierTimelineViewController` | 6 | 1 | 78 | 5 |
| `SBFluidSwitcherScreenEdgePanGestureRecognizer` | 6 | 6 | 160 | 0 |
| `SBHighlightSwitcherModifierEvent` | 6 | 5 | 22 | 1 |
| `SBHistorianSwitcherModifier` | 6 | 5 | 143 | 1 |
| `SBHomeScreenWindow` | 8 | 6 | 251 | 2 |
| `SBIconViewVisibilitySwitcherEventResponse` | 7 | 6 | 80 | 1 |
| `SBInjectVelocitySwitcherEventResponse` | 6 | 6 | 117 | 0 |
| `SBInteractivePreferenceChangeDodgingModifier` | 6 | 6 | 440 | 0 |
| `SBMutableDodgingModel` | 7 | 7 | 248 | 0 |
| `SBPBDisplayItemLayoutAttributes` | 6 | 1 | 2 | 5 |
| `SBPIPBehaviorOverrideAssertion` | 6 | 4 | 81 | 2 |
| `SBPIPFluidTransitionsSettings` | 2 | 2 | 10 | 0 |
| `SBRotationDodgingModifierEvent` | 6 | 6 | 70 | 0 |
| `SBSceneViewAppIconView` | 6 | 5 | 163 | 1 |
| `SBScreenEdgePanGestureRecognizer` | 7 | 5 | 106 | 2 |
| `SBScrollToAppLayoutSwitcherEventResponse` | 6 | 6 | 97 | 0 |
| `SBShelfBackgroundView` | 6 | 5 | 105 | 1 |
| `SBStageManagerEnablementMetric` | 5 | 2 | 171 | 3 |
| `SBSwitcherDisplayItemRemovalResolutionResultAction` | 6 | 1 | 22 | 5 |
| `SBSwitcherModifierStackSnapshot` | 6 | 0 | 0 | 6 |
| `SBTraitsEmbeddedDisplayRolesAndDefaultPoliciesProvider` | 7 | 1 | 1 | 6 |
| `SBTraitsExternalDisplayPipelineManager` | 6 | 3 | 58 | 3 |
| `SBTraitsExternalDisplayRolesAndDefaultPoliciesProvider` | 7 | 3 | 5 | 4 |
| `SBTraitsRoleAFollowsRoleBOrientationPolicySpecifier` | 6 | 4 | 76 | 2 |
| `SBTraitsSingleSceneWindow` | 7 | 7 | 99 | 0 |
| `SBTransientOverlayBlockTransitionCoordinator` | 6 | 2 | 4 | 4 |
| `SBTransientOverlayDismissAllWorkspaceTransaction` | 6 | 4 | 31 | 2 |
| `SBTransientOverlayDismissToAppsWorkspaceTransaction` | 6 | 5 | 184 | 1 |
| `SBUpdateFocusedAppLayoutSwitcherModifierEvent` | 6 | 6 | 125 | 0 |
| `SBWindowHideRequest` | 4 | 2 | 5 | 3 |

## Skip Breakdown

- `verify fail`: **35**
- `raw 27.3.1 ivar offset`: **26**
- `unresolvable gsym(s)`: **13**
- `27.3.1-only ivar(s)`: **7**
- `27.3.1-only cls`: **6**
- `custom struct arg`: **3**
- `abi mismatch`: **3**
- `too large (828 insns > 220)`: **1**
- `too large (262 insns > 220)`: **1**
- `too large (373 insns > 220)`: **1**
- `too large (446 insns > 220)`: **1**
- `too large (228 insns > 220)`: **1**
- `too large (242 insns > 220)`: **1**
