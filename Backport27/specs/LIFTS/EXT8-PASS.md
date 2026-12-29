# Extended Shared `SB*` Lift Pass (`BP27Ext8Lift.gen.c`)

Strictly-audited pass across 20 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+128 surviving lifted methods (+2,488 insns, 102 live hooks, 27/27 Unicorn bit-exact; 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms, 0 ABI mismatches)**.

Post-lift audit quarantined `0` unsafe methods, fixed `1` `CALLFN` return kind (`c_abi_fix.py`), and fixed `5` `CALLMSG`/`CALLSUPER` return kinds (`fix_msg_super_abi.py`).

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAppPlatterDragPreviewDelayCleanupAssertion` | 9 | 3 | 60 | 6 |
| `SBAppSwitcherServicePageContentView` | 14 | 14 | 135 | 0 |
| `SBChainableModifierEvent` | 9 | 1 | 19 | 8 |
| `SBCoplanarSwitcherModifier` | 11 | 8 | 92 | 3 |
| `SBCycleContinuousExposeGroupAppLayoutsSwitcherModifier` | 13 | 12 | 567 | 1 |
| `SBDeckContinuityToFullScreenSwitcherModifier` | 11 | 5 | 175 | 7 |
| `SBDeckSwitcherViewController` | 11 | 8 | 104 | 3 |
| `SBFloatingDockWindowLevelAssertion` | 9 | 3 | 50 | 6 |
| `SBFluidSwitcherContentView` | 11 | 11 | 171 | 0 |
| `SBFluidSwitcherSpaceTitleItemController` | 11 | 1 | 1 | 10 |
| `SBHomeScreenZoomSwitcherModifier` | 12 | 12 | 298 | 0 |
| `SBMainDisplayLayoutStateManager` | 13 | 6 | 79 | 7 |
| `SBPIPRestoreToFullScreenSwitcherModifier` | 11 | 8 | 157 | 4 |
| `SBRotationSwitcherModifier` | 11 | 8 | 134 | 4 |
| `SBRouteToAppExposeSwitcherModifier` | 12 | 4 | 97 | 8 |
| `SBSplitDisplayItemCrossblurSwitcherModifier` | 11 | 6 | 131 | 5 |
| `SBSwitcherKeyboardSuppressionMode` | 12 | 0 | 0 | 12 |
| `SBSwitcherViewController` | 10 | 9 | 84 | 1 |
| `SBTraitsSwitcherLiveOverlayPolicySpecifier` | 10 | 7 | 110 | 3 |
| `SBWindowSceneManager` | 11 | 2 | 24 | 9 |

## Skip Breakdown

- `verify fail`: **38**
- `raw 27.3.1 ivar offset`: **34**
- `27.3.1-only ivar(s)`: **7**
- `unresolvable gsym(s)`: **6**
- `27.3.1-only cls`: **5**
- `abi mismatch`: **3**
- `too large (10973 insns > 220)`: **1**
- `too large (309 insns > 220)`: **1**
- `too large (232 insns > 220)`: **1**
- `missing 16.0 gsym`: **1**
