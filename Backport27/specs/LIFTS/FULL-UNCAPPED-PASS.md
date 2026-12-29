# Full Uncapped `27.3.1` Shared-Class Lift Pass (`BP27FullLift.gen.c`)

Scanned **all remaining** shared-with-`16.0` methods (`max_insns=220`, NO per-class cap): **+553 newly lifted methods (+14407 insns, 0 unlifted, 0 verify errors)**.

| Class | Remaining Scanned | Newly Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAppSwitcherSnapshotImageCache` | 35 | 0 | 0 | 35 |
| `SBContinuousExposeAppToAppModifier` | 5 | 0 | 0 | 5 |
| `SBContinuousExposeRootSwitcherModifier` | 8 | 0 | 0 | 8 |
| `SBFluidSwitcherGestureManager` | 154 | 43 | 453 | 111 |
| `SBFluidSwitcherGestureWorkspaceTransaction` | 37 | 19 | 427 | 18 |
| `SBFluidSwitcherItemContainer` | 136 | 111 | 1774 | 25 |
| `SBFluidSwitcherItemContainerFooterView` | 18 | 7 | 666 | 11 |
| `SBFluidSwitcherItemContainerHeaderView` | 9 | 1 | 135 | 8 |
| `SBFluidSwitcherViewController` | 468 | 264 | 7200 | 204 |
| `SBFullScreenAppLayoutSwitcherModifier` | 1 | 0 | 0 | 1 |
| `SBFullScreenToHomeIconZoomSwitcherModifier` | 7 | 0 | 0 | 7 |
| `SBHomeGestureRootSwitcherModifier` | 3 | 1 | 134 | 2 |
| `SBHomeGestureSwitcherModifier` | 30 | 7 | 800 | 23 |
| `SBPIPContainerViewController` | 84 | 34 | 1189 | 50 |
| `SBPIPController` | 70 | 12 | 477 | 58 |
| `SBRemoteTransientOverlayHostViewController` | 50 | 18 | 126 | 32 |
| `SBSwitcherController` | 75 | 35 | 962 | 40 |
| `SBTopAffordanceViewController` | 5 | 1 | 64 | 4 |
| `SBTransientOverlayPresentationManager` | 26 | 0 | 0 | 26 |

## Skip Breakdown (Honest Blocker Reasons)

- `verify fail`: **229**
- `27.3.1-only ivar(s)`: **141**
- `raw 27.3.1 ivar offset`: **129**
- `27.3.1-only cls`: **44**
- `unresolvable gsym(s)`: **39**
- `custom struct return`: **7**
- `custom struct arg`: **4**
- `too large (356 insns > 220)`: **2**
- `too large (361 insns > 220)`: **2**
- `too large (257 insns > 220)`: **2**
- `too large (226 insns > 220)`: **2**
- `too large (276 insns > 220)`: **2**
- `too large (396 insns > 220)`: **1**
- `too large (221 insns > 220)`: **1**
- `too large (409 insns > 220)`: **1**
- `too large (225 insns > 220)`: **1**
- `too large (315 insns > 220)`: **1**
- `too large (1750 insns > 220)`: **1**
- `too large (227 insns > 220)`: **1**
- `too large (238 insns > 220)`: **1**
- `too large (527 insns > 220)`: **1**
- `too large (239 insns > 220)`: **1**
- `too large (335 insns > 220)`: **1**
- `too large (981 insns > 220)`: **1**
- `too large (1110 insns > 220)`: **1**
- `too large (431 insns > 220)`: **1**
- `too large (288 insns > 220)`: **1**
- `too large (329 insns > 220)`: **1**
- `too large (590 insns > 220)`: **1**
- `too large (424 insns > 220)`: **1**
- `too large (275 insns > 220)`: **1**
- `too large (271 insns > 220)`: **1**
- `too large (433 insns > 220)`: **1**
- `too large (766 insns > 220)`: **1**
- `too large (837 insns > 220)`: **1**
- `too large (381 insns > 220)`: **1**
- `too large (372 insns > 220)`: **1**
- `too large (621 insns > 220)`: **1**
- `too large (310 insns > 220)`: **1**
- `too large (296 insns > 220)`: **1**
- `too large (332 insns > 220)`: **1**
- `too large (280 insns > 220)`: **1**
- `too large (532 insns > 220)`: **1**
- `too large (260 insns > 220)`: **1**
- `too large (300 insns > 220)`: **1**
- `too large (350 insns > 220)`: **1**
- `too large (346 insns > 220)`: **1**
- `too large (307 insns > 220)`: **1**
- `too large (266 insns > 220)`: **1**
- `too large (591 insns > 220)`: **1**
- `too large (573 insns > 220)`: **1**
- `too large (283 insns > 220)`: **1**
- `too large (337 insns > 220)`: **1**
- `too large (308 insns > 220)`: **1**
- `too large (454 insns > 220)`: **1**
- `too large (341 insns > 220)`: **1**
- `too large (262 insns > 220)`: **1**
- `too large (250 insns > 220)`: **1**
- `too large (880 insns > 220)`: **1**
- `too large (319 insns > 220)`: **1**
- `too large (306 insns > 220)`: **1**
- `too large (270 insns > 220)`: **1**
- `too large (254 insns > 220)`: **1**
- `too large (752 insns > 220)`: **1**
- `too large (284 insns > 220)`: **1**
- `too large (242 insns > 220)`: **1**
- `too large (399 insns > 220)`: **1**
- `too large (224 insns > 220)`: **1**
- `too large (647 insns > 220)`: **1**
- `too large (383 insns > 220)`: **1**
- `too large (714 insns > 220)`: **1**
- `too large (462 insns > 220)`: **1**
- `too large (228 insns > 220)`: **1**
- `too large (261 insns > 220)`: **1**
- `too large (464 insns > 220)`: **1**
- `too large (640 insns > 220)`: **1**
- `too large (460 insns > 220)`: **1**
