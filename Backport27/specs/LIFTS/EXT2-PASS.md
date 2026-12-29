# Extended Shared `SB*` Lift Pass (`BP27Ext2Lift.gen.c`)

Strictly-audited pass across 15 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+794 surviving lifted methods (+13,807 insns, 705 live hooks; 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms, 0 ABI mismatches)**.

Post-lift safety quarantine (`scrub_unsafe_lifted.py` + `c_abi_fix.py`) removed 8 methods from the raw 802-method output:
- 2 `_OUTLINED_FUNCTION_2` internal helpers in `SBAppPlatterDragPreview` (`_updateIconViewComponentVisibility`, `handleCleanup`)
- 5 nested-struct ABI methods (`SBAppPlatterDragPreview` `diffuseShadowParameters` / `rimShadowParameters` / `setDiffuseShadowParameters:` / `setRimShadowParameters:`, `SBDefaultImplementationsSwitcherModifier` `presentationAttributesForShelf:`)
- 1 32-bit `float` `s0` caller (`SBAppPlatterDragPreview` `_updateShadowView` -> `CALayer.setShadowOpacity:`)
- Plus 25 `CALLFN` AAPCS64 return-kind fixes via `c_abi_fix.py` (`_sin`, `_CGAffineTransformMakeRotation` `sret48`, `_BSPointRoundForScale`, `_BSSizeRoundForScale`, `_UIRectCentered*`, `_SBTransformedRectWithScale`, `_SBUnintegralizedRectCenteredAboutPoint`, `_CGRectApplyAffineTransform`).

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAppPlatterDragPreview` | 84 | 68 | 1627 | 16 |
| `SBDeckSwitcherModifier` | 126 | 111 | 2041 | 18 |
| `SBDefaultImplementationsSwitcherModifier` | 56 | 51 | 300 | 6 |
| `SBDragAndDropWorkspaceTransaction` | 80 | 48 | 1428 | 32 |
| `SBFullScreenContinuousExposeSwitcherModifier` | 51 | 46 | 1148 | 6 |
| `SBGridLayoutSwitcherModifier` | 57 | 49 | 951 | 10 |
| `SBInCallTransientOverlayViewController` | 51 | 36 | 707 | 15 |
| `SBMinimumViableSwitcherTableViewController` | 69 | 60 | 344 | 9 |
| `SBMixedGridSwitcherModifier` | 90 | 75 | 2151 | 20 |
| `SBPIPPegasusContainerAdapter` | 51 | 9 | 125 | 42 |
| `SBShelfCarouselSwitcherModifier` | 96 | 84 | 1367 | 15 |
| `SBSpotlightTransientOverlayViewController` | 57 | 46 | 608 | 11 |
| `SBSwitcherShelfViewController` | 58 | 47 | 906 | 11 |
| `SBVoiceControlTransientOverlayViewController` | 59 | 53 | 445 | 6 |
| `SBWindowSceneContext` | 51 | 22 | 133 | 29 |

## Skip Breakdown

- `verify fail`: **122**
- `raw 27.3.1 ivar offset`: **51**
- `27.3.1-only cls`: **20**
- `abi mismatch`: **15**
- `unresolvable gsym(s)`: **12**
- `27.3.1-only ivar(s)`: **9**
- `missing 16.0 gsym`: **3**
- `too large (256 insns > 220)`: **1**
- `too large (221 insns > 220)`: **1**
- `custom struct arg`: **1**
- `too large (236 insns > 220)`: **1**
- `too large (301 insns > 220)`: **1**
- `too large (391 insns > 220)`: **1**
- `too large (281 insns > 220)`: **1**
- `too large (223 insns > 220)`: **1**
- `too large (546 insns > 220)`: **1**
- `too large (235 insns > 220)`: **1**
- `too large (874 insns > 220)`: **1**
- `too large (652 insns > 220)`: **1**
- `too large (498 insns > 220)`: **1**
- `too large (493 insns > 220)`: **1**
- `too large (605 insns > 220)`: **1**
- `too large (250 insns > 220)`: **1**
- `too large (273 insns > 220)`: **1**
