# Extended Shared `SB*` Lift Pass (`BP27Ext4Lift.gen.c`)

Strictly-audited pass across 25 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+480 surviving lifted methods (+11,941 insns, 426 live hooks, 147/147 Unicorn bit-exact; 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms, 0 ABI mismatches)**.

Post-lift audit quarantined 2 unsafe methods, filtered 2 missing `dsc160` gsyms (`_STUIStyleOverridesForBackgroundActivityIdentifiers`, `__UIMap`), fixed 9 `CALLFN` return kinds (`c_abi_fix.py`), and fixed 41 register-flow + 25 metadata `CALLMSG`/`CALLSUPER` return kinds (`fix_msg_super_abi.py`).

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAbstractWindowSceneDelegate` | 49 | 35 | 681 | 14 |
| `SBAppExposeGridSwitcherModifier` | 26 | 24 | 597 | 2 |
| `SBCrossfadeDosidoSwitcherModifier` | 25 | 25 | 678 | 0 |
| `SBFluidSwitcherAppClipLiveContentOverlay` | 43 | 21 | 75 | 22 |
| `SBFullScreenToHomeSlideOverSwitcherModifier` | 25 | 24 | 533 | 1 |
| `SBFullScreenToHomeSystemApertureSwitcherModifier` | 32 | 26 | 1269 | 7 |
| `SBGestureSwitcherModifierEvent` | 34 | 32 | 147 | 2 |
| `SBGridToActiveAppLayoutsSwitcherModifier` | 27 | 17 | 574 | 12 |
| `SBHomeGestureDockSwitcherModifier` | 23 | 17 | 546 | 6 |
| `SBMainDisplayLayoutState` | 27 | 13 | 202 | 14 |
| `SBReduceMotionHomeGestureSwitcherModifier` | 31 | 19 | 666 | 14 |
| `SBShelfExpansionSwitcherModifier` | 25 | 23 | 1038 | 2 |
| `SBShelfRootSwitcherModifier` | 28 | 26 | 513 | 2 |
| `SBShelfZoomTransitionModifier` | 23 | 19 | 919 | 7 |
| `SBSwipeToKillSwitcherModifier` | 23 | 19 | 1021 | 5 |
| `SBSwitcherAppSuggestionViewController` | 28 | 21 | 458 | 7 |
| `SBSwitcherLayoutTransitionNotes` | 25 | 4 | 42 | 21 |
| `SBSwitcherSnapshotImageView` | 25 | 24 | 473 | 2 |
| `SBTransitionSwitcherModifier` | 27 | 21 | 368 | 7 |
| `SBWindowScene` | 36 | 34 | 797 | 2 |
| `SBWindowScenePIPManager` | 22 | 4 | 51 | 18 |
| `SBWindowSceneStatusBarAssertionManager` | 41 | 14 | 256 | 27 |
| `SBWindowSceneStatusBarLayoutManager` | 18 | 1 | 19 | 17 |
| `SBWindowSceneStatusBarManager` | 24 | 13 | 244 | 11 |
| `SBWindowSceneStatusBarSettingsAssertion` | 16 | 8 | 132 | 8 |

## Skip Breakdown

- `verify fail`: **90**
- `raw 27.3.1 ivar offset`: **58**
- `unresolvable gsym(s)`: **32**
- `27.3.1-only ivar(s)`: **15**
- `27.3.1-only cls`: **13**
- `abi mismatch`: **11**
- `too large (250 insns > 220)`: **2**
- `missing 16.0 gsym`: **2**
- `too large (315 insns > 220)`: **1**
- `too large (429 insns > 220)`: **1**
- `too large (292 insns > 220)`: **1**
- `too large (221 insns > 220)`: **1**
- `too large (507 insns > 220)`: **1**
- `too large (308 insns > 220)`: **1**
- `too large (289 insns > 220)`: **1**
- `too large (257 insns > 220)`: **1**
- `too large (233 insns > 220)`: **1**
