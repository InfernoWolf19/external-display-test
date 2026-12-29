# Extended Shared `SB*` Lift Pass (`BP27Ext7Lift.gen.c`)

Strictly-audited pass across 20 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+189 surviving lifted methods (+5,769 insns, 157 live hooks, 54/54 Unicorn bit-exact; 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms, 0 ABI mismatches)**.

Post-lift audit quarantined `3` `_OUTLINED_FUNCTION_0` abstract methods (`SBGestureRootSwitcherModifier`), fixed `3` `CALLFN` return kinds (`c_abi_fix.py`), and fixed `24` `CALLMSG`/`CALLSUPER` return kinds (`fix_msg_super_abi.py`).

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAppExposeToFullScreenSwitcherModifier` | 13 | 10 | 434 | 4 |
| `SBAppSwitcherSnapshotCacheEntry` | 14 | 5 | 36 | 9 |
| `SBCrossblurDosidoSwitcherModifier` | 17 | 16 | 902 | 1 |
| `SBFluidSwitcherIconOverlayView` | 13 | 9 | 305 | 4 |
| `SBFluidSwitcherPanGestureRecognizer` | 16 | 15 | 293 | 1 |
| `SBGestureRootSwitcherModifier` | 13 | 9 | 148 | 4 |
| `SBGestureSwitcherModifier` | 13 | 12 | 255 | 1 |
| `SBGridSwipeUpGestureSwitcherModifier` | 16 | 13 | 308 | 3 |
| `SBGridSwitcherModifier` | 13 | 10 | 429 | 3 |
| `SBHomeGestureToHomeSwitcherModifier` | 13 | 12 | 190 | 2 |
| `SBOverridePreferredFrameSwitcherModifier` | 13 | 7 | 74 | 6 |
| `SBPlusSwitcherPageContentView` | 14 | 6 | 99 | 8 |
| `SBSceneResizeTransitionSwitcherModifier` | 12 | 8 | 304 | 6 |
| `SBShelfSwitcherModifier` | 12 | 7 | 337 | 6 |
| `SBSwipeToKillSwitcherModifierEvent` | 14 | 14 | 236 | 0 |
| `SBSwitcherScrollViewAttributes` | 15 | 8 | 46 | 7 |
| `SBSwitcherShelf` | 12 | 4 | 23 | 8 |
| `SBWindowCommitSwitcherModifier` | 12 | 9 | 458 | 4 |
| `SBWindowDeclineSwitcherModifier` | 12 | 9 | 462 | 4 |
| `SBWindowDeleteSwitcherModifier` | 13 | 9 | 466 | 5 |

## Skip Breakdown

- `verify fail`: **29**
- `raw 27.3.1 ivar offset`: **21**
- `27.3.1-only ivar(s)`: **13**
- `unresolvable gsym(s)`: **12**
- `abi mismatch`: **8**
- `27.3.1-only cls`: **2**
- `too large (302 insns > 220)`: **1**
