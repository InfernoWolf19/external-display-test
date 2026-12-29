# Extended Shared `SB*` Lift Pass (`BP27Ext10Lift.gen.c`)

Strictly-audited pass across 24 uncovered core `SB*` classes (`max_insns=220`): **+449 surviving lifted methods (+10,100+ insns, 350 live hooks, 84/84 Unicorn bit-exact; 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms, 0 ABI mismatches)**.

Post-lift audit quarantined `62` raw `27.3.1` `self+offset` / `_statusBarData` methods, fixed `2` `CALLFN` + `8` `CALLMSG`/`CALLSUPER` return kinds, and deduplicated `templatesForTouchType:` cname.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAppLayout` | 43 | 13 | 486 | 30 |
| `SBBarSwipeAffordanceView` | 43 | 38 | 714 | 5 |
| `SBDeviceApplicationSceneStatusBarStateProvider_Base` | 33 | 8 | 143 | 25 |
| `SBDeviceApplicationSceneView` | 54 | 37 | 841 | 17 |
| `SBDisplayAppInteractionEventSource` | 34 | 18 | 230 | 16 |
| `SBDisplayItem` | 33 | 16 | 401 | 17 |
| `SBFluidScrunchGestureRecognizer` | 48 | 46 | 1546 | 2 |
| `SBFullScreenAlwaysLiveLiveContentOverlay` | 40 | 24 | 51 | 16 |
| `SBHomeGestureInteraction` | 36 | 14 | 256 | 22 |
| `SBModalUIFluidDismissGestureWorkspaceTransaction` | 42 | 30 | 858 | 12 |
| `SBPIPPegasusAdapter` | 39 | 12 | 210 | 27 |
| `SBPIPSceneContentContainerAdapter` | 36 | 16 | 371 | 20 |
| `SBPIPStashableWrapperViewController` | 32 | 24 | 818 | 8 |
| `SBPressGestureRecognizer` | 38 | 29 | 684 | 9 |
| `SBRecentAppLayouts` | 45 | 13 | 299 | 32 |
| `SBRecentDisplayItemsController` | 39 | 10 | 205 | 29 |
| `SBRemoteTransientOverlaySession` | 36 | 6 | 83 | 30 |
| `SBSceneLayoutWorkspaceTransaction` | 44 | 27 | 635 | 17 |
| `SBSingleSceneController` | 30 | 1 | 19 | 29 |
| `SBStatusBarStateAggregator` | 103 | 28 | 281 | 75 |
| `SBSystemGestureManager` | 34 | 10 | 252 | 24 |
| `SBTouchTemplateGestureRecognizer` | 57 | 48 | 944 | 9 |
| `SBTraitsSceneParticipantDelegate` | 43 | 15 | 280 | 28 |
| `SBWindow` | 31 | 28 | 483 | 3 |

## Skip Breakdown

- `raw 27.3.1 ivar offset`: **198**
- `verify fail`: **194**
- `27.3.1-only cls`: **44**
- `unresolvable gsym(s)`: **32**
- `27.3.1-only ivar(s)`: **10**
- `too large (281 insns > 220)`: **1**
- `too large (353 insns > 220)`: **1**
- `too large (245 insns > 220)`: **1**
- `too large (235 insns > 220)`: **1**
- `too large (367 insns > 220)`: **1**
- `too large (239 insns > 220)`: **1**
- `too large (551 insns > 220)`: **1**
- `too large (406 insns > 220)`: **1**
- `too large (233 insns > 220)`: **1**
- `too large (1476 insns > 220)`: **1**
- `too large (223 insns > 220)`: **1**
- `too large (241 insns > 220)`: **1**
- `too large (368 insns > 220)`: **1**
- `too large (229 insns > 220)`: **1**
- `too large (337 insns > 220)`: **1**
- `too large (272 insns > 220)`: **1**
- `too large (221 insns > 220)`: **1**
- `too large (331 insns > 220)`: **1**
- `too large (342 insns > 220)`: **1**
- `too large (767 insns > 220)`: **1**
- `too large (305 insns > 220)`: **1**
- `too large (263 insns > 220)`: **1**
- `too large (225 insns > 220)`: **1**
- `const_addr_or_float`: **1**
