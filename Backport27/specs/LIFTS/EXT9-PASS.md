# Extended Shared `SB*` Lift Pass (`BP27Ext9Lift.gen.c`)

Strictly-audited pass across 20 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+119 surviving lifted methods (+3,376 insns, 94 live hooks, 72/72 Unicorn bit-exact; 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms, 0 ABI mismatches)**.

Post-lift audit filtered `6` missing `dsc160` `_SBHIconGridSizeClass*` gsyms, quarantined `1` unsafe method, fixed `1` `CALLFN` return kind (`c_abi_fix.py`), and fixed `8` `CALLMSG`/`CALLSUPER` return kinds (`fix_msg_super_abi.py`).

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAppSwitcherServiceSet` | 10 | 1 | 18 | 9 |
| `SBContinuousExposeWindowDragDestinationSwitcherModifier` | 9 | 5 | 33 | 4 |
| `SBEntityRemovalCrossblurSwitcherModifier` | 9 | 8 | 452 | 1 |
| `SBEntityRemovalSlideOffscreenSwitcherModifier` | 9 | 7 | 382 | 2 |
| `SBFluidSwitcherGestureExclusionCompositeShape` | 9 | 3 | 65 | 6 |
| `SBGestureInitiatedIconZoomAnimationAttributesSwitcherModifier` | 10 | 9 | 877 | 1 |
| `SBHighlightSwitcherModifier` | 8 | 7 | 323 | 2 |
| `SBHomeGestureToMixedGridSwitcherSwitcherModifier` | 10 | 3 | 99 | 7 |
| `SBHomeGestureToZoomDownSwitcherModifier` | 10 | 8 | 71 | 2 |
| `SBHomeGrabberRotationView` | 9 | 7 | 158 | 2 |
| `SBHomeScreenContinuousExposeSwitcherModifier` | 9 | 9 | 145 | 0 |
| `SBHomeToSwitcherSwitcherModifier` | 10 | 9 | 327 | 1 |
| `SBInsertionSwitcherModifier` | 9 | 5 | 134 | 4 |
| `SBMixedGridHomeGestureRootSwitcherModifier` | 9 | 6 | 47 | 3 |
| `SBRouteToMixedGridSwitcherModifier` | 9 | 4 | 88 | 5 |
| `SBScrollSwitcherModifierEvent` | 10 | 10 | 165 | 0 |
| `SBScrunchGestureSwitcherModifierEvent` | 10 | 10 | 83 | 0 |
| `SBSplitDisplayItemPulseTransitionSwitcherModifier` | 10 | 6 | 140 | 4 |
| `SBSwitcherModelRemovalResults` | 8 | 0 | 0 | 8 |
| `SBSwitcherToAppExposeSwitcherModifier` | 9 | 8 | 421 | 1 |

## Skip Breakdown

- `verify fail`: **29**
- `raw 27.3.1 ivar offset`: **21**
- `missing 16.0 gsym`: **5**
- `27.3.1-only ivar(s)`: **4**
- `unresolvable gsym(s)`: **3**
- `27.3.1-only cls`: **2**
- `too large (233 insns > 220)`: **1**
- `abi mismatch`: **1**
- `too large (1117 insns > 220)`: **1**
