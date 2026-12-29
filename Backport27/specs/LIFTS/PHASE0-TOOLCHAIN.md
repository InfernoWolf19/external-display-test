# Phase 0 — `a2c27` Static Recompiler & `bodydiff27` Toolchain

**Status:** `VERIFIED (host + Unicorn)` — ready for Phase 1 full lifts.
**Scope:** Reproducible ARM64(e) → C static lifting, Slide v5 pointer resolution, selector/ivar mapping, and cross-version method triage for iPadOS `16.0` (`20A8372`), `16.2` (`20C65`), and `27.3.1` (`24C101`).

## Files Added / Upgraded
| File | Purpose |
|---|---|
| `tools/a2c27/emu_lib27.py` | DSC reader, Slide v5 chained-fixup pointer resolver (`resolve_dsc_ptr`), fixed `read_cfstr()`, memoized `a2s_info()`, `find_func_range()`, direct C-string `objc_msgSend$` + selref stub decoding |
| `tools/a2c27/selmap27.py` | Parses all ObjC dumps into cached `selmap_{160,2731}.json` (**22,654** / **36,845** unique selectors) for automatic call return-kind inference (`v`/`x`/`d`/`point`/`size`/`rect`/`insets`) |
| `tools/a2c27/ivarmap27.py` | Parses class ivar layouts & offsets into cached `ivarmap_{160,2731}.json` (**1,863** / **2,766** classes) + cross-version `diff` |
| `tools/a2c27/liftcommon27.h` | Shared C runtime macros (register file `X[32]` / `VR[32][2]`, NZCV helpers, IEEE-754 `FCMP`/`FMIN`/`FMAX`/`FMINNM`/`FMAXNM`/`FMA`, conversions, division, rotate/rbit, ARM64e PAC intrinsics) |
| `tools/a2c27/liftdev27.h` | Pure-C device glue (zero ARC/ObjC headers), `NAME_preflight()`, `LIFT27_ARGS`/`PARAMS` AAPCS64 dispatch (`x0..x7`, `d0..d7`, 12 stack words) |
| `tools/a2c27/liftest27.h` | macOS host-test harness header routing all `msgSend`/C-calls/ivar lookups/ARC events through Python `ctypes` callbacks |
| `tools/a2c27/a2c27.py` | Full ARM64(e) → C static recompiler (modeled on `Backport162/tools/a2c/a2c.py`, read-only reference) with automatic `NAME_preflight()` and `--host` mode |
| `tools/a2c27/bodydiff27.py` | Cross-version ObjC method triage tool outputting Markdown + JSON reports |
| `tools/a2c27/test_a2c27_stage_area.py` | End-to-end self-test compiling `a2c27.py`'s output and comparing bit-for-bit against Unicorn 2.1.4 |

## Key `27.3.1` Binary Findings Uncovered in Phase 0
1. **Slide v5 chained-fixup CFString pointers:** e.g. `0x1e6688840` stores `ptr = 0x002000003c98d477` (tag/next in high bits, offset in low 32 bits from `DSC_BASE = 0x180000000`). `resolve_dsc_ptr()` decodes it directly to `0x1bc98d477` → `'SBSwitcherBottomEdgeGestureSwipeCount'`.
2. **Register-specialized ARC helpers:** `27.3.1` calls `_objc_retain_x3`, `_objc_retain_x19`, `_objc_release_x22`, `_objc_release_x23`, `_objc_release_x19`, and `_objc_claimAutoreleasedReturnValue`. `resolve_arc_call()` maps all of them directly to `RT_RETAIN(X[n])` / `RT_RELEASE(X[n])` / `RT_CLAIM(X[0])` so lifted device code never attempts `dlsym("_objc_retain_xN")`.
3. **Ivar offset shifts confirmed:** e.g. `SBFluidSwitcherItemContainer._delegate` moved from offset `488` (`0x1e8`) in `16.0` to `528` (`0x210`) in `27.3.1` (`+25` added ivars). Symbolic `IVOFF(...)` emission prevents every offset mismatch.
4. **Exact `SBMenuBar*` class count:** `2731/sb_objc.txt` contains **21** `@interface SBMenuBar*` classes (correcting the earlier rough count of `23`).

## Verification Results
- `emu_lib27.py 2731 0x1e6688840 cfstr` → `'SBSwitcherBottomEdgeGestureSwipeCount'`
- `emu_lib27.py 2731 0x2300ce780 stub` → `'msgSend:windowingConfiguration'`
- `selmap27.py`: `160` = **22,654** selectors, `2731` = **36,845** selectors
- `ivarmap27.py`: `160` = **1,863** classes, `2731` = **2,766** classes
- `test_a2c27_stage_area.py`: **124 lines emitted, 0 UNLIFTED instructions, 0 exceptions, 120/120 BIT-EXACT** vs Unicorn 2.1.4 running real `27.3.1` ARM64e machine code (`0x22a677e90..0x22a677ff8`).
- `bodydiff27.py`: baseline saved to `specs/LIFTS/bodydiff_phase0_baseline.{md,json}`.

## Next Phase
Phase 1: Complete `SBFlexibleWindowingAutoLayoutController` (all 17 methods lifted via `a2c27.py` + Unicorn bit-exact proofs + live wiring replacing the single-call `stageAreaForBoundingBox:` bridge).
