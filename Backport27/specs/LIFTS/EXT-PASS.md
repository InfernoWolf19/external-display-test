# Extended Shared `SB*` Lift Pass (`BP27ExtLift.gen.c`)

Strictly-audited pass across 15 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+982 newly lifted methods (+11079 insns, 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms)**.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAppSwitcherPageView` | 89 | 74 | 1020 | 17 |
| `SBAppSwitcherSettings` | 105 | 103 | 603 | 2 |
| `SBFluidSwitcherAnimationSettings` | 138 | 138 | 811 | 0 |
| `SBFluidSwitcherDragAndDropManager` | 68 | 23 | 314 | 45 |
| `SBFullScreenSwitcherSceneLiveContentOverlay` | 75 | 24 | 388 | 51 |
| `SBMainSwitcherControllerCoordinator` | 167 | 57 | 1514 | 111 |
| `SBMedusaDecoratedDeviceApplicationSceneViewController` | 104 | 85 | 1104 | 19 |
| `SBMedusaSettings` | 139 | 139 | 737 | 1 |
| `SBPIPInteractionController` | 98 | 24 | 356 | 75 |
| `SBPIPInteractionSettings` | 32 | 32 | 160 | 0 |
| `SBRemoteTransientOverlayViewController` | 80 | 21 | 306 | 59 |
| `SBRoutingSwitcherModifier` | 182 | 7 | 215 | 178 |
| `SBTransientOverlayScenePresenter` | 92 | 43 | 1128 | 49 |
| `SBTransientOverlayViewController` | 137 | 117 | 1728 | 22 |
| `SBTransitionSwitcherModifierEvent` | 115 | 96 | 750 | 19 |

## Skip Breakdown

- `verify fail`: **340**
- `raw 27.3.1 ivar offset`: **160**
- `27.3.1-only ivar(s)`: **62**
- `27.3.1-only cls`: **20**
- `unresolvable gsym(s)`: **14**
- `abi mismatch`: **10**
- `custom struct arg`: **6**
- `too large (314 insns > 220)`: **2**
- `too large (284 insns > 220)`: **2**
- `too large (400 insns > 220)`: **1**
- `too large (397 insns > 220)`: **1**
- `too large (345 insns > 220)`: **1**
- `too large (375 insns > 220)`: **1**
- `too large (355 insns > 220)`: **1**
- `too large (236 insns > 220)`: **1**
- `too large (1136 insns > 220)`: **1**
- `too large (1259 insns > 220)`: **1**
- `too large (758 insns > 220)`: **1**
- `too large (290 insns > 220)`: **1**
- `too large (366 insns > 220)`: **1**
- `too large (378 insns > 220)`: **1**
- `too large (329 insns > 220)`: **1**
- `too large (574 insns > 220)`: **1**
- `too large (269 insns > 220)`: **1**
- `too large (1422 insns > 220)`: **1**
- `too large (1063 insns > 220)`: **1**
- `too large (241 insns > 220)`: **1**
- `emit error`: **1**
- `too large (967 insns > 220)`: **1**
- `too large (223 insns > 220)`: **1**
- `too large (263 insns > 220)`: **1**
- `too large (519 insns > 220)`: **1**
- `too large (370 insns > 220)`: **1**
- `too large (1218 insns > 220)`: **1**
- `too large (234 insns > 220)`: **1**
- `too large (261 insns > 220)`: **1**
- `too large (427 insns > 220)`: **1**
- `too large (319 insns > 220)`: **1**
- `too large (385 insns > 220)`: **1**
- `too large (833 insns > 220)`: **1**
- `too large (252 insns > 220)`: **1**
- `missing 16.0 gsym`: **1**
