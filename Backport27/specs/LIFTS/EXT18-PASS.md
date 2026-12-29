# Extended Shared `SB*` Lift Pass (`BP27Ext18Lift.gen.c`)

Strictly-audited pass across 20 additional shared-with-`16.0` SpringBoard classes (`max_insns=220`): **+234 newly lifted methods (+2405 insns, 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms)**.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBDodgingItem` | 21 | 6 | 12 | 15 |
| `SBDodgingModel` | 13 | 3 | 30 | 10 |
| `SBDodgingResolverViewController` | 50 | 41 | 698 | 9 |
| `SBEntityRemovalMedusaDefaultAnimationSettings` | 7 | 7 | 35 | 0 |
| `SBEntityRemovalMedusaSlideOutAnimationSettings` | 8 | 8 | 40 | 0 |
| `SBExternalDefaults` | 10 | 0 | 0 | 10 |
| `SBExternalDisplaySettings` | 4 | 4 | 20 | 0 |
| `SBExternalGlobalDefaults` | 9 | 9 | 143 | 0 |
| `SBFloatingSwitcherSettings` | 26 | 26 | 155 | 0 |
| `SBHomeGestureExclusionTrapezoidSettings` | 14 | 14 | 70 | 0 |
| `SBHomeGestureSettings` | 57 | 57 | 285 | 0 |
| `SBMedusa1oSettings` | 8 | 8 | 40 | 0 |
| `SBPIPContentViewLayoutMetrics` | 23 | 11 | 513 | 12 |
| `SBPIPContentViewLayoutSettings` | 17 | 2 | 90 | 15 |
| `SBPIPFadeInOutSettings` | 8 | 8 | 57 | 2 |
| `SBPIPSettings` | 6 | 6 | 30 | 0 |
| `SBPIPSizingSettings` | 6 | 6 | 30 | 0 |
| `SBPIPStashMaterialSettings` | 7 | 7 | 60 | 0 |
| `SBPIPStashVisualSettings` | 7 | 6 | 47 | 1 |
| `SBSlideOverTongueView` | 11 | 5 | 50 | 6 |

## Skip Breakdown

- `raw 27.3.1 ivar offset`: **46**
- `verify fail`: **22**
- `unresolvable gsym(s)`: **4**
- `27.3.1-only ivar(s)`: **4**
- `abi mismatch`: **2**
- `27.3.1-only cls`: **1**
- `too large (224 insns > 220)`: **1**
