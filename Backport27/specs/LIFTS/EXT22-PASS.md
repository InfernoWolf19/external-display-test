# Extended Shared `SB*` Lift Pass (`BP27Ext22Lift.gen.c`)

Strictly-audited pass across 46 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+105 newly lifted methods (+1554 insns, 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms)**.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAppSwitcherServiceManager` | 4 | 0 | 0 | 4 |
| `SBApplicationMultiwindowService` | 4 | 0 | 0 | 4 |
| `SBApplicationSceneViewStatusBarDescriptor` | 4 | 1 | 16 | 3 |
| `SBCenterWindowActivationAnimationContext` | 4 | 0 | 0 | 4 |
| `SBContinuousExposeIdentifiersChangedModifierEvent` | 4 | 3 | 12 | 1 |
| `SBCustomEventDodgingModifierEvent` | 3 | 3 | 38 | 0 |
| `SBDisplayPortalManager` | 4 | 0 | 0 | 4 |
| `SBDragAndDropGestureRootSwitcherModifier` | 4 | 4 | 95 | 0 |
| `SBDragAndDropToAppTransitionSwitcherModifier` | 4 | 3 | 49 | 2 |
| `SBEmitStudyLogSwitcherEventResponse` | 4 | 4 | 57 | 0 |
| `SBFocusedAppLayoutSwitcherModifier` | 4 | 2 | 107 | 2 |
| `SBHapticSwitcherEventResponse` | 5 | 3 | 12 | 2 |
| `SBHomeGestureDomain` | 4 | 4 | 28 | 0 |
| `SBIconDragPlatterWindow` | 3 | 2 | 48 | 1 |
| `SBIndirectPanGestureSwitcherModifierEvent` | 4 | 4 | 35 | 0 |
| `SBInvalidateSnapshotCacheSwitcherEventResponse` | 4 | 4 | 79 | 0 |
| `SBItemResizeGestureRootSwitcherModifier` | 5 | 3 | 29 | 2 |
| `SBLiveWindowResizeGestureWorkspaceTransaction` | 5 | 4 | 14 | 1 |
| `SBMatchMoveToIconViewSwitcherEventResponse` | 4 | 3 | 12 | 1 |
| `SBMedusaDomain` | 4 | 4 | 28 | 0 |
| `SBMedusaDragWindowContext` | 4 | 0 | 0 | 4 |
| `SBMutableTransientOverlayDismissalRequest` | 4 | 2 | 32 | 2 |
| `SBNewWindowRequestSwitcherEventResponse` | 3 | 3 | 38 | 0 |
| `SBNotifyIconWillZoomDownSwitcherEventResponse` | 4 | 4 | 77 | 0 |
| `SBOldIconDragPlatterWindow` | 3 | 2 | 48 | 1 |
| `SBOverrideInterfaceOrientationSwitcherModifier` | 4 | 4 | 121 | 0 |
| `SBPIPSceneContentSceneUpdateWorkspaceTransaction` | 3 | 2 | 62 | 1 |
| `SBPIPSettingsDomain` | 4 | 4 | 28 | 0 |
| `SBPrepareForSceneUpdateSwitcherModifierEvent` | 3 | 3 | 38 | 0 |
| `SBRemovalDodgingModifierEvent` | 3 | 3 | 38 | 0 |
| `SBRepositionProgressSwitcherModifierEvent` | 4 | 4 | 48 | 0 |
| `SBResizeProgressSwitcherModifierEvent` | 4 | 3 | 9 | 1 |
| `SBRevealContinuousExposeStripsGestureModifier` | 3 | 2 | 170 | 1 |
| `SBSceneHandle` | 4 | 4 | 40 | 0 |
| `SBSceneLayoutStateProvider` | 3 | 0 | 0 | 3 |
| `SBScheduleEventDodgingModifierEventResponse` | 3 | 3 | 38 | 0 |
| `SBSwitcherDisplayItemRemovalResolutionRequest` | 3 | 0 | 0 | 3 |
| `SBSwitcherDisplayItemRemovalResolutionResults` | 3 | 0 | 0 | 3 |
| `SBSwitcherModelRemovalRequest` | 3 | 0 | 0 | 3 |
| `SBSwitcherModifierQuerySnapshot` | 3 | 0 | 0 | 3 |
| `SBTraitsHomeFollowsSwitcherRawPolicySpecifier` | 4 | 2 | 3 | 2 |
| `SBTraitsRoleResolvesOrientationInIsolationPolicySpecifier` | 3 | 1 | 36 | 2 |
| `SBTransientOverlayDismissWorkspaceTransaction` | 4 | 2 | 72 | 2 |
| `SBTransitionSwitcherModifierRemovalContext` | 3 | 0 | 0 | 3 |
| `SBUpdateContinuousExposeStripsPresentationResponse` | 4 | 4 | 14 | 0 |
| `SBWindowDragGestureWorkspaceTransaction` | 4 | 3 | 12 | 1 |

## Skip Breakdown

- `raw 27.3.1 ivar offset`: **36**
- `verify fail`: **9**
- `27.3.1-only cls`: **7**
- `27.3.1-only ivar(s)`: **5**
- `unresolvable gsym(s)`: **5**
- `too large (228 insns > 220)`: **1**
- `abi mismatch`: **1**
- `too large (264 insns > 220)`: **1**
- `too large (484 insns > 220)`: **1**
- `missing 16.0 gsym`: **1**
