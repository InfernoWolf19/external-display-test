# Extended Shared `SB*` Lift Pass (`BP27Ext21Lift.gen.c`)

Strictly-audited pass across 46 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+145 newly lifted methods (+2788 insns, 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms)**.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAppResizeGrabberView` | 5 | 3 | 50 | 2 |
| `SBAppSwitcherService` | 5 | 3 | 35 | 2 |
| `SBAppSwitcherSnapshotLockoutViewControllerProvider` | 3 | 0 | 0 | 3 |
| `SBBaseWindowSceneStatusBarChangeAssertion` | 3 | 1 | 1 | 2 |
| `SBContinuityDisplayItem` | 5 | 5 | 159 | 0 |
| `SBDeviceApplicationRemoteTransientOverlayContainerViewController` | 5 | 5 | 155 | 0 |
| `SBDisplayPowerLogReporter` | 3 | 1 | 19 | 2 |
| `SBFluidSwitcherAnimationController` | 5 | 5 | 67 | 0 |
| `SBFluidSwitcherMultipleWindowsIndicatorView` | 5 | 2 | 43 | 3 |
| `SBHoverSwitcherModifierEvent` | 6 | 6 | 122 | 0 |
| `SBIconOverlayVisibilitySwitcherEventResponse` | 5 | 5 | 96 | 0 |
| `SBInCallTransientOverlayPresentationWorkspaceTransaction` | 5 | 3 | 57 | 2 |
| `SBInsertionDodgingModifierEvent` | 5 | 5 | 64 | 0 |
| `SBItemResizeGestureSwitcherModifierEvent` | 6 | 6 | 51 | 0 |
| `SBItemResizeTransitionSwitcherModifier` | 5 | 5 | 142 | 0 |
| `SBLowEndHardwareSwitcherModifier` | 6 | 6 | 152 | 0 |
| `SBMainSwitcherWindow` | 6 | 6 | 86 | 0 |
| `SBMedusaHostedKeyboardWindowLevelAssertion` | 4 | 0 | 0 | 4 |
| `SBOldFloatingDockWindow` | 6 | 6 | 162 | 0 |
| `SBOverrideAppLayoutsSwitcherModifier` | 5 | 5 | 97 | 0 |
| `SBOverrideParentAppLayoutSwitcherModifier` | 5 | 4 | 115 | 1 |
| `SBPIPShadowSettings` | 2 | 2 | 10 | 0 |
| `SBPeekToOffscreenSwitcherModifier` | 5 | 3 | 39 | 2 |
| `SBPerformTransitionSwitcherEventResponse` | 5 | 5 | 104 | 0 |
| `SBPreferenceChangeDodgingModifierEvent` | 5 | 4 | 17 | 1 |
| `SBRevealContinuousExposeStripOverflowRootSwitcherModifier` | 5 | 5 | 113 | 0 |
| `SBRevealContinuousExposeStripsRootSwitcherModifier` | 5 | 5 | 142 | 0 |
| `SBSceneReadySwitcherModifierEvent` | 5 | 5 | 90 | 0 |
| `SBSlideOverEdgeProtectTongueSwitcherModifierEvent` | 5 | 5 | 62 | 0 |
| `SBSplitAllDisplayItemsSwitcherModifier` | 6 | 5 | 102 | 1 |
| `SBSwitcherDemoFilteringController` | 4 | 0 | 0 | 4 |
| `SBSwitcherLayoutCalculationsCache` | 4 | 0 | 0 | 4 |
| `SBSwitcherModelRemovalRequestAction` | 5 | 1 | 12 | 4 |
| `SBTapAppLayoutSwitcherModifierEvent` | 5 | 3 | 12 | 2 |
| `SBTimerEventSwitcherEventResponse` | 4 | 4 | 79 | 0 |
| `SBTimerSwitcherModifierEvent` | 5 | 5 | 99 | 0 |
| `SBTraitsInputsValidator` | 2 | 0 | 0 | 2 |
| `SBTraitsOrientationDefaultResolutionPolicySpecifier` | 4 | 0 | 0 | 4 |
| `SBTraitsOrientationDefaultTreeResolver` | 4 | 0 | 0 | 4 |
| `SBTraitsOrientationStageComponent` | 3 | 1 | 2 | 2 |
| `SBTraitsRoleActuatesWithCustomContext` | 5 | 1 | 2 | 4 |
| `SBTraitsRoleFollowsDeviceOrientationPolicySpecifier` | 5 | 1 | 36 | 4 |
| `SBTransientOverlayDefaultTransitionContextProvider` | 5 | 0 | 0 | 5 |
| `SBUpdateLayoutSwitcherEventResponse` | 5 | 5 | 113 | 0 |
| `SBWindowHideState` | 4 | 0 | 0 | 4 |
| `SBWorkspaceTransientOverlay` | 4 | 3 | 81 | 1 |

## Skip Breakdown

- `raw 27.3.1 ivar offset`: **42**
- `27.3.1-only cls`: **8**
- `unresolvable gsym(s)`: **7**
- `verify fail`: **7**
- `27.3.1-only ivar(s)`: **4**
- `too large (235 insns > 220)`: **1**
