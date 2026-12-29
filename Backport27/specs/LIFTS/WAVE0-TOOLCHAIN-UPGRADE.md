# Wave 0 — Lifter Toolchain Upgrade & `arm64e` PAC Fix

## Bugs Caught & Fixed (Critical for M2 iPad Pro `arm64e`)
1. **`blraa` / `blrab` discriminator dropped in `a2c27.py`:** `BP27AutoLayoutLift.gen.c` emitted 4 calls to `LIFT27_CALLPTR(X[n], 0, 0)` instead of authenticating with the exact ARM64e modifier register (`X[8]` / `X[9]`), causing a guaranteed hardware PAC fault on M2 iPad Pro.
   - **Fix:** Split `liftcommon27.h` into `LIFT27_CALLRAW(p)` (for plain `blr`), `LIFT27_CALLPTR_IA(p, m)` (`blraa`/`blraaz`), and `LIFT27_CALLPTR_IB(p, m)` (`blrab`/`blrabz`).
   - **Verified:** Regenerated `BP27AutoLayoutLift.gen.c` lines 284, 620, 5364 (`LIFT27_CALLPTR_IA(X[9], X[8])`) and 5595 (`LIFT27_CALLPTR_IA(X[10], X[9])`).
2. **Pre-existing `effectiveStageArea` Unicorn stub inversion:** `proof_autolayout_full.py` had inverted `prefersStripHidden` / `prefersDockHidden` mock polarity and omitted `boundingBox` / `dockHeightWithBottomEdgePadding`. Fixed in `proof_autolayout_full.py`.
3. **Lifter capability upgrades (`a2c27.py`, `liftdev27.h`, `liftest27.h`, `BP27LiftRT.m`):**
   - Added `_objc_msgSendSuper2` (`CALLSUPER(kind)`).
   - Added `x8` indirect struct return (`sret24`, `sret32`, `sret48`, `sret64`, `sret80`) + `insets` tail-call return.
   - Added `br` jump-table detection emitting C `switch` over target labels.
   - Added `bfxil`, `rev`/`rev64`/`rev32`/`rev16`, `umulh`/`smulh`.
   - Added weak-reference ObjC runtime declarations in `liftdev27.h`.
   - Added explicit `lift27_msg_fix` selector-shim table in `BP27LiftRT.m` (currently maps renamed `isOccludedInContinuousExposeStage` → `isOccludedInCenterStage` on `16.0` receivers when needed).
   - Added `verify_lifted_c()` static hygiene verifier (checks `0` `UNLIFTED`, `0` non-adrp raw `27.3.1` pointers, `0` legacy `LIFT27_CALLPTR(`, `0` double-offset pre-index writebacks).
   - Added `discover_blocks()` helper for auto-discovering stack block closures.
4. **Honesty cleanup:** Rewrote `PHASE7-160-BUG-AUDIT.md` removing premature `SUPERSEDED_BY_2731_LIFT` entries.

## Verification Results
- `gen_autolayout.py`: `17 methods + 8 blocks, 4985 insns, 0 unlifted, verify_errs=0`
- `gen_switcher.py`: `5 methods, 57 insns, 0 unlifted`
- `gen_milestone_c.py`: `4 methods, 22 insns, 0 unlifted`
- `proof_autolayout_all17.py`: **976/976 bit-exact** (`isDockVisible` 360/360, `isStripVisible` 432/432, `stageAreaForBoundingBox` 120/120, `effectiveStageArea` 64/64) + **6/6 smoke** + **17/17 exported symbols** under `-Wall -Wextra -Werror`.
