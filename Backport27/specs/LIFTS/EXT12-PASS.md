# Extended Shared `SB*` Lift Pass (`BP27Ext12Lift.gen.c`)

Strictly-audited pass across the 11 core classes (`max_insns=650`) after folding `oslogstring` + `0xfeedfacf` `dso_handle`, adding 7 verified `16.0` system classes, and enforcing dataflow `find_raw_self_offset`: **+21 surviving lifted methods (15 live hooks, 21/21 compiled `-Wall -Wextra -Werror`; 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms, 0 ABI mismatches)**.

Post-lift audit quarantined `1` method; remaining `255` raw-ivar + `109` `27.3.1`-only-ivar + `23` `27.3.1`-only-cls methods are genuinely incompatible with `16.0` object layout.

| Class | Scanned | Lifted | Insns | Skipped |
|---|---:|---:|---:|---:|
| `SBAppSwitcherSnapshotImageCache` | 44 | 0 | 0 | 44 |
| `SBContinuousExposeAppToAppModifier` | 7 | 0 | 0 | 7 |
| `SBContinuousExposeRootSwitcherModifier` | 7 | 0 | 0 | 7 |
| `SBFloatingDockController` | 98 | 4 | 173 | 94 |
| `SBFluidSwitcherGestureManager` | 156 | 2 | 88 | 154 |
| `SBFluidSwitcherGestureWorkspaceTransaction` | 22 | 2 | 127 | 20 |
| `SBFluidSwitcherItemContainer` | 28 | 6 | 230 | 26 |
| `SBFluidSwitcherViewController` | 203 | 7 | 236 | 198 |
| `SBSwitcherController` | 74 | 0 | 0 | 74 |
| `SBTopAffordanceViewController` | 9 | 1 | 29 | 8 |
| `SBWindowScene` | 2 | 0 | 0 | 2 |

## Skip Breakdown

- `raw 27.3.1 ivar offset`: **255**
- `verify fail`: **197**
- `27.3.1-only ivar(s)`: **109**
- `unresolvable gsym(s)`: **32**
- `27.3.1-only cls`: **23**
- `abi mismatch`: **6**
- `custom struct arg`: **3**
- `missing 16.0 gsym`: **2**
- `too large (766 insns > 650)`: **1**
- `too large (1750 insns > 650)`: **1**
- `too large (837 insns > 650)`: **1**
- `too large (880 insns > 650)`: **1**
- `too large (752 insns > 650)`: **1**
- `too large (714 insns > 650)`: **1**
- `emit error`: **1**
