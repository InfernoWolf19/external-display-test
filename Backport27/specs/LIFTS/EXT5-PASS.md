# Extended Shared `SB*` Lift Pass (`BP27Ext5Lift.gen.c`)

Strictly-audited pass across 25 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+799 surviving lifted methods (+15,570 insns, 658 live hooks, 234/234 Unicorn bit-exact; 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms, 0 ABI mismatches)**.

Post-lift audit quarantined 2 unsafe methods, filtered 1 missing `dsc160` gsym (`_STUIStyleOverridesForBackgroundActivityIdentifiers`), fixed 6 `CALLFN` return kinds (`c_abi_fix.py`), and fixed 16 register-flow + 25 metadata `CALLMSG`/`CALLSUPER` return kinds (`fix_msg_super_abi.py`).

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAppDragAndDropGestureSwitcherModifier` | 22 | 12 | 487 | 11 |
| `SBAppSwitcherTransientOverlayPageContentView` | 21 | 20 | 253 | 1 |
| `SBAppViewController` | 65 | 49 | 965 | 16 |
| `SBArcSwipeSwitcherModifier` | 19 | 15 | 311 | 6 |
| `SBChainableModifierEventResponse` | 18 | 3 | 65 | 15 |
| `SBDeviceApplicationSceneHandle` | 111 | 73 | 1408 | 38 |
| `SBDeviceApplicationSceneViewController` | 94 | 77 | 1798 | 17 |
| `SBEntityRemovalToHomeSwitcherModifier` | 21 | 19 | 259 | 2 |
| `SBExternalDisplayCoverSheetController` | 34 | 8 | 36 | 26 |
| `SBExternalDisplayCoverSheetViewController` | 23 | 21 | 300 | 2 |
| `SBFluidSwitcherButton` | 23 | 16 | 541 | 7 |
| `SBFullScreenToHomePIPSwitcherModifier` | 21 | 19 | 586 | 3 |
| `SBHomeScreenOverlayController` | 108 | 51 | 758 | 57 |
| `SBHomeScreenOverlayViewController` | 83 | 57 | 799 | 26 |
| `SBHomeToDeckSwitcherModifier` | 20 | 11 | 150 | 10 |
| `SBMainDisplaySceneLayoutStatusBarView` | 65 | 48 | 1629 | 18 |
| `SBMainSwitcherRootSwitcherModifier` | 21 | 16 | 597 | 5 |
| `SBShelfLiveContentOverlayCoordinator` | 22 | 12 | 37 | 10 |
| `SBSplitRemovalSwitcherModifier` | 18 | 16 | 865 | 4 |
| `SBSwitcherAppSuggestionBannerView` | 23 | 13 | 368 | 10 |
| `SBSwitcherWallpaperPageContentView` | 23 | 20 | 231 | 3 |
| `SBToAppsWorkspaceTransaction` | 78 | 56 | 1068 | 22 |
| `SBUIAnimationController` | 98 | 67 | 844 | 31 |
| `SBViewMorphAnimator` | 104 | 28 | 347 | 76 |
| `SBWorkspaceApplicationSceneTransitionContext` | 98 | 76 | 1120 | 22 |

## Skip Breakdown

- `verify fail`: **180**
- `raw 27.3.1 ivar offset`: **132**
- `27.3.1-only cls`: **38**
- `unresolvable gsym(s)`: **32**
- `27.3.1-only ivar(s)`: **19**
- `abi mismatch`: **8**
- `missing 16.0 gsym`: **3**
- `too large (325 insns > 220)`: **2**
- `too large (423 insns > 220)`: **1**
- `too large (316 insns > 220)`: **1**
- `too large (314 insns > 220)`: **1**
- `too large (227 insns > 220)`: **1**
- `too large (348 insns > 220)`: **1**
- `too large (287 insns > 220)`: **1**
- `too large (495 insns > 220)`: **1**
- `too large (390 insns > 220)`: **1**
- `too large (512 insns > 220)`: **1**
- `too large (268 insns > 220)`: **1**
- `too large (400 insns > 220)`: **1**
- `too large (365 insns > 220)`: **1**
- `too large (228 insns > 220)`: **1**
- `too large (356 insns > 220)`: **1**
- `too large (335 insns > 220)`: **1**
- `too large (547 insns > 220)`: **1**
- `too large (352 insns > 220)`: **1**
- `too large (289 insns > 220)`: **1**
- `too large (541 insns > 220)`: **1**
- `too large (222 insns > 220)`: **1**
- `too large (342 insns > 220)`: **1**
- `too large (310 insns > 220)`: **1**
- `too large (237 insns > 220)`: **1**
- `too large (249 insns > 220)`: **1**
- `too large (566 insns > 220)`: **1**
- `too large (416 insns > 220)`: **1**
