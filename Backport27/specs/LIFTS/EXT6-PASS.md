# Extended Shared `SB*` Lift Pass (`BP27Ext6Lift.gen.c`)

Strictly-audited pass across 21 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+244 surviving lifted methods (+5,777 insns, 207 live hooks, 138/138 Unicorn bit-exact; 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms, 0 ABI mismatches)**.

Post-lift audit quarantined `0` unsafe methods, fixed `2` `CALLFN` return kinds (`c_abi_fix.py`), and fixed `12` `CALLMSG`/`CALLSUPER` return kinds (`fix_msg_super_abi.py`).

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAppSwitcherModel` | 17 | 4 | 114 | 13 |
| `SBAppSwitcherPageShadowView` | 19 | 14 | 202 | 5 |
| `SBBannerUnfurlToFullScreenSwitcherModifier` | 16 | 14 | 468 | 4 |
| `SBDeckToFullScreenSwitcherModifier` | 18 | 15 | 399 | 5 |
| `SBDosidoSwitcherModifier` | 18 | 17 | 389 | 2 |
| `SBDragAndDropGestureSwitcherModifierEvent` | 20 | 20 | 142 | 0 |
| `SBFloatingDockBehaviorAssertion` | 15 | 4 | 57 | 11 |
| `SBFluidSwitcherGesture` | 15 | 3 | 25 | 12 |
| `SBFluidSwitcherPageContentViewProvider` | 19 | 8 | 133 | 11 |
| `SBFluidSwitcherSpaceTitleItem` | 17 | 4 | 10 | 13 |
| `SBFullScreenFluidSwitcherRootSwitcherModifier` | 18 | 14 | 568 | 4 |
| `SBFullScreenToHomeCenterZoomDownSwitcherModifier` | 19 | 19 | 481 | 1 |
| `SBHomeGestureFinalDestinationSwitcherModifier` | 17 | 9 | 248 | 8 |
| `SBHomeGestureToSwitcherSwitcherModifier` | 18 | 11 | 259 | 8 |
| `SBHomeToGridSwitcherModifier` | 18 | 9 | 113 | 10 |
| `SBMedusaHostedKeyboardWindow` | 16 | 10 | 108 | 6 |
| `SBMixedGridToFullScreenSwitcherModifier` | 17 | 13 | 539 | 5 |
| `SBReduceMotionDeckSwitcherModifier` | 18 | 18 | 352 | 0 |
| `SBRemovalSwitcherModifier` | 17 | 9 | 515 | 9 |
| `SBSplitDisplayItemSwitcherModifier` | 19 | 15 | 400 | 4 |
| `SBUISwitcherAnimationController` | 18 | 14 | 255 | 4 |

## Skip Breakdown

- `verify fail`: **50**
- `raw 27.3.1 ivar offset`: **44**
- `unresolvable gsym(s)`: **13**
- `abi mismatch`: **10**
- `27.3.1-only cls`: **6**
- `27.3.1-only ivar(s)`: **4**
- `too large (295 insns > 220)`: **1**
- `too large (228 insns > 220)`: **1**
- `too large (254 insns > 220)`: **1**
- `too large (297 insns > 220)`: **1**
- `too large (230 insns > 220)`: **1**
- `too large (248 insns > 220)`: **1**
- `too large (1383 insns > 220)`: **1**
- `too large (473 insns > 220)`: **1**
