# Extended Shared `SB*` Lift Pass (`BP27Ext3Lift.gen.c`)

Strictly-audited pass across 20 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+598 surviving lifted methods (+10,536 insns, 447 live hooks, 258/258 Unicorn bit-exact; 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms, 0 ABI mismatches)**.

Post-lift audit quarantined 1 method (`scrub_unsafe_lifted.py`), fixed 11 `CALLFN` return kinds (`c_abi_fix.py`), and fixed `CALLMSG`/`CALLSUPER`/`NSRange` (`pair`) return kinds (`fix_msg_super_abi.py` + metadata check).

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAppSwitcherContinuousExposeSwitcherModifier` | 45 | 38 | 891 | 8 |
| `SBAppSwitcherReusableSnapshotView` | 30 | 13 | 245 | 17 |
| `SBChainableModifier` | 59 | 20 | 432 | 39 |
| `SBFloatingDockController` | 122 | 31 | 499 | 91 |
| `SBFloatingDockRootViewController` | 102 | 89 | 1784 | 13 |
| `SBFloatingDockSuggestionsModel` | 59 | 16 | 235 | 43 |
| `SBFloatingDockSuggestionsViewController` | 62 | 42 | 943 | 20 |
| `SBFluidSwitcherLayoutContext` | 35 | 10 | 58 | 25 |
| `SBFluidSwitcherRootSwitcherModifier` | 44 | 28 | 280 | 16 |
| `SBFluidSwitcherSpaceOverlayAccessoryView` | 47 | 38 | 704 | 9 |
| `SBFluidSwitcherSpaceUnderlayAccessoryView` | 40 | 34 | 863 | 6 |
| `SBFullScreenSwitcherLiveContentOverlayCoordinator` | 38 | 10 | 158 | 28 |
| `SBHomeGrabberView` | 56 | 21 | 539 | 35 |
| `SBIndirectPanGestureRecognizer` | 93 | 83 | 1068 | 10 |
| `SBRevealContinuousExposeStripOverflowGestureModifier` | 28 | 11 | 397 | 18 |
| `SBSceneResizeGestureSwitcherModifier` | 42 | 33 | 826 | 10 |
| `SBShelfLiveContentOverlay` | 40 | 27 | 56 | 13 |
| `SBSwitcherAnimationAttributes` | 35 | 9 | 55 | 26 |
| `SBSwitcherModifier` | 45 | 35 | 246 | 10 |
| `SBSwitcherTransitionRequest` | 38 | 11 | 332 | 27 |

## Skip Breakdown

- `raw 27.3.1 ivar offset`: **206**
- `verify fail`: **143**
- `27.3.1-only cls`: **36**
- `27.3.1-only ivar(s)`: **29**
- `unresolvable gsym(s)`: **22**
- `abi mismatch`: **3**
- `too large (274 insns > 220)`: **2**
- `too large (514 insns > 220)`: **2**
- `too large (229 insns > 220)`: **1**
- `too large (443 insns > 220)`: **1**
- `too large (452 insns > 220)`: **1**
- `missing 16.0 gsym`: **1**
- `too large (623 insns > 220)`: **1**
- `too large (380 insns > 220)`: **1**
- `too large (282 insns > 220)`: **1**
- `too large (243 insns > 220)`: **1**
- `too large (279 insns > 220)`: **1**
- `custom struct arg`: **1**
- `too large (311 insns > 220)`: **1**
- `too large (266 insns > 220)`: **1**
- `too large (325 insns > 220)`: **1**
- `too large (233 insns > 220)`: **1**
- `too large (248 insns > 220)`: **1**
- `too large (287 insns > 220)`: **1**
- `too large (696 insns > 220)`: **1**
- `too large (298 insns > 220)`: **1**
- `too large (238 insns > 220)`: **1**
- `too large (265 insns > 220)`: **1**
- `too large (255 insns > 220)`: **1**
