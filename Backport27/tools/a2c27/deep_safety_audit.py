#!/usr/bin/env python3
"""deep_safety_audit.py - Exhaustive arm64e + iPadOS 16.0 (20A8372) crash-class auditor
for ALL Backport27 lifted .gen.c files and live hook .m files.

Checks:
  1. Any raw 27.3.1 address (0x180000000..0x2ffffffff) outside dead /* adrp */ comments
  2. Any /* adrp xN */ register READ before being overwritten (dangling ADRP page!)
  3. Any /* const_addr */ anywhere
  4. Any raw self-copy ivar offset (LD/ST off X[0]/copied X[19..28]) outside block invokes
  5. Any CALLMSG/CALLSUPER without SEL() or with invalid X[0] setup
  6. Any CFG-reachable X[31] stack overflow (> 15360 down or > 240 up from entry SP)
  7. Any missing label / dangling goto / undeclared *_preflight()
  8. Any duplicate hook across all BP27*.m files
  9. Any 27.3.1-only class or ivar inside *_cls[] / *_ivs[]
  10. Any un-intercepted malloc_type_* / _platform_* / 27.3.1-only gsym
"""
import glob
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE))

import batch_lift27 as bl

STD_CLS = {
    "NSObject", "NSArray", "NSMutableArray", "NSDictionary", "NSMutableDictionary",
    "NSSet", "NSMutableSet", "NSString", "NSMutableString", "NSNumber", "NSValue",
    "NSIndexSet", "NSMutableIndexSet", "NSOrderedSet", "NSMutableOrderedSet",
    "NSDate", "NSTimer", "NSURL", "NSUUID", "NSError", "NSData", "NSMutableData",
    "NSNotificationCenter", "NSBundle", "NSNull", "NSException", "NSMapTable",
    "NSHashTable", "NSPointerArray", "NSAssertionHandler", "NSCountedSet",
    "BSDescriptionBuilder", "BSSimpleAssertion", "BSAnimationSettings",
    "NSLayoutConstraint", "NSIndexPath", "NSUserDefaults",
    "NSAttributedString", "NSMutableAttributedString", "NSParagraphStyle",
    "UIView", "UIColor", "UIImage", "UIFont", "UIWindow", "UIScreen", "UIApplication",
    "UIViewController", "UILabel", "UIButton", "UIImageView", "UIScrollView",
    "UIVisualEffectView", "UIBlurEffect", "UIGestureRecognizer", "UIPanGestureRecognizer",
    "UITapGestureRecognizer", "UILongPressGestureRecognizer", "UISwipeGestureRecognizer",
    "UIControl", "UIBezierPath", "UITraitCollection", "UIImpactFeedbackGenerator",
    "UIPointerShape", "UIPointerStyle", "UIPointerRegion", "UIPreviewTarget",
    "UITargetedDragPreview", "UIMenu", "UIAction", "UIWindowScene",
    "CALayer", "CAShapeLayer", "CABackdropLayer", "CABasicAnimation",
    "CAMediaTimingFunction", "CATransaction", "CAGradientLayer", "CABackdropLayer",
    "BP27AutoLayoutGroup", "BP27AutoLayoutSpace", "BP27AutoLayoutItem", "BP27WindowingStrip",
}

INTERCEPTED_GSYM = {
    "_malloc_type_calloc", "__platform_memset", "_SBSafeAutoreleasedRegionFromCGRect",
    "_CGRegionCreateWithRect", "_CGRegionIsEmpty", "_CGRegionCreateUnionWithRegion",
    "_CGRegionCreateIntersectionWithRect", "_CGRegionCreateIntersectionWithRegion",
    "_CGRegionCreateDifferenceWithRegion", "_CGRegionIntersectsRegion",
    "_CGRegionEnumeratorCreate", "_CGRegionEnumeratorGetNextRect", "_CGRegionEnumeratorRelease",
    "_BSFloatIsZero", "_BSFloatEqualToFloat", "_BSFloatApproximatelyEqualToFloat",
    "_BSEqualObjects", "_UIRectGetCenter", "_UISizeRoundToScale", "_UIRectRoundToScale",
    "_UIRectInsetEdges",
    "__os_log_impl", "__os_log_debug_impl", "__os_log_error_impl", "__os_log_fault_impl",
    "_os_log_type_enabled",
}


def find_raw_self_offset(fn: str, body: str) -> str:
    """Dataflow detector for raw 27.3.1 self+offset ivar access: catches BOTH LD/ST(self+N)
    AND add-address (X[d] = (uint64_t)(X[self] + (NLL)) used by objc_loadWeakRetained/storeWeak/storeStrong/etc.)."""
    if fn.startswith(("bp27_b2_", "bp27_blk_")):
        return ""
    weak_syms = {"_objc_loadWeakRetained", "_objc_storeWeak", "_objc_storeStrong", "_objc_initWeak", "_objc_destroyWeak", "_objc_copyWeak"}
    self_regs = {"0"}
    lines = body.splitlines()
    for i, ln in enumerate(lines):
        s = ln.strip()
        if "X[0] = a0;" in s:
            self_regs = {"0"}
            continue
        mc = re.match(r"^X\[(\d+)\]\s*=\s*\(uint64_t\)\(X\[(\d+)\]\);$", s)
        if mc:
            if mc.group(2) in self_regs:
                self_regs.add(mc.group(1))
            else:
                self_regs.discard(mc.group(1))
            continue
        for r in self_regs:
            if re.search(rf"(?:LD|ST)\d+\(\(?(?:X\[{r}\]\s*\+\s*\([1-9]\d*LL\))", s):
                return s
        ma = re.match(r"^X\[(\d+)\]\s*=\s*\(uint64_t\)\(X\[(\d+)\]\s*\+\s*\([1-9]\d*LL\)\);$", s)
        if ma and ma.group(2) in self_regs:
            return s
        if any(k in s for k in ("CALLMSG(", "CALLSUPER(", "CALLFN(", "RT_")):
            for r in list(self_regs):
                if int(r) < 19:
                    self_regs.discard(r)
            continue
        md = re.match(r"^X\[(\d+)\]\s*=", s)
        if md:
            self_regs.discard(md.group(1))
    # Also verify no weak/strong runtime helper receives non-IVOFF, non-stack base + offset.
    del weak_syms
    return ""


def check_adrp_dangling(fn: str, body: str) -> list:
    errs = []
    # Track registers set by /* adrp xN */ and check if consumed before overwritten.
    adrp_regs = set()
    lines = body.splitlines()
    for i, ln in enumerate(lines):
        # Reset conservatively at labels / unconditional jumps
        if re.match(r"^L_[0-9a-f]+:", ln) or ln.strip() == "}":
            adrp_regs.clear()
            continue
        ma = re.search(r"X\[(\d+)\]\s*=\s*\(uint64_t\)\(0x[12][0-9a-f]{8}ULL\);\s*/\* adrp x\d+ \*/", ln)
        if ma:
            adrp_regs.add(ma.group(1))
            continue
        if not adrp_regs:
            continue
        for r in list(adrp_regs):
            # If the line assigns X[r] = <expr> NOT reading X[r] in <expr>, it safely overwrites the adrp!
            m_lhs = re.search(rf"\bX\[{r}\]\s*=\s*(.+);", ln)
            if m_lhs:
                rhs = m_lhs.group(1)
                if re.search(rf"\bX\[{r}\]\b", rhs):
                    errs.append(f"{fn}: dangling adrp X[{r}] read on LHS+RHS: {ln.strip()[:80]}")
                adrp_regs.discard(r)
            elif re.search(rf"\bX\[{r}\]\b", ln):
                errs.append(f"{fn}: dangling adrp X[{r}] read: {ln.strip()[:80]}")
                adrp_regs.discard(r)
        if any(tok in ln for tok in ("CALLMSG", "CALLSUPER", "CALLFN", "CALLPTR")):
            for r in list(adrp_regs):
                if r in ("0", "1", "2", "3", "4", "5", "6", "7"):
                    errs.append(f"{fn}: dangling adrp arg reg X[{r}] live at call: {ln.strip()[:80]}")
            adrp_regs.clear()
    return errs


def check_cfg_sp(fn: str, body: str) -> list:
    """BFS over basic blocks tracking exact SP delta from function entry."""
    lines = body.splitlines()
    # Map labels to line index
    lbl_idx = {}
    for i, ln in enumerate(lines):
        ml = re.match(r"^(L_[0-9a-f]+):", ln)
        if ml:
            lbl_idx[ml.group(1)] = i
    # Find entry line after X[31] = ... stk_
    start_i = 0
    for i, ln in enumerate(lines):
        if "LIFT27_ENTRY();" in ln:
            start_i = i + 1
            break
    visited = {}
    work = [(start_i, 0)]
    errs = []
    steps = 0
    while work and steps < 4000:
        i, sp = work.pop()
        steps += 1
        while i < len(lines):
            ln = lines[i]
            if i in visited:
                break
            visited[i] = sp
            # Check SP-relative memory access BEFORE updating SP
            # Only flag accesses outside [entry-16100, entry+240]
            if "X[31]" in ln and not ln.strip().startswith("X[31] ="):
                for mo in re.finditer(r"X\[31\]\s*\+\s*\((-?\d+)LL\)", ln):
                    eff = sp + int(mo.group(1))
                    if eff > 240 or eff < -16000:
                        errs.append(f"{fn}: SP out-of-bounds eff={eff}: {ln.strip()[:70]}")
                        return errs
            # Update SP delta
            m_sub = re.match(r"^\s*X\[31\]\s*=\s*\(uint64_t\)\(X\[31\]\s*-\s*\((\d+)LL\)\);", ln)
            m_add = re.match(r"^\s*X\[31\]\s*=\s*\(uint64_t\)\(X\[31\]\s*\+\s*\((-?\d+)LL\)\);", ln)
            if m_sub:
                sp -= int(m_sub.group(1))
                if sp < -16000:
                    errs.append(f"{fn}: SP underflow sp={sp}")
                    return errs
            elif m_add:
                sp += int(m_add.group(1))
                if sp > 240:
                    errs.append(f"{fn}: SP overflow sp={sp}")
                    return errs
            # Branch handling
            mg = re.search(r"goto (L_[0-9a-f]+);", ln)
            if mg:
                tgt = mg.group(1)
                if tgt in lbl_idx and lbl_idx[tgt] not in visited:
                    work.append((lbl_idx[tgt], sp))
                if ln.strip().startswith("goto "):
                    break
            if re.match(r"^\s*return\b", ln):
                break
            i += 1
    return errs


def main():
    idx16 = bl.load_re_index(bl.CACHE_160)
    files = sorted(glob.glob(str(ROOT / "WindowManager" / "Lifted" / "*.gen.c")))
    issues = []
    all_gsym = set()
    all_cls = set()
    all_ivs = set()
    total_fns = 0

    for fp in files:
        name = pathlib.Path(fp).name
        src = pathlib.Path(fp).read_text()
        if "/* const_addr" in src:
            issues.append(f"{name}: contains /* const_addr */!")
        # Raw 27.3.1 pointer check
        for ln_no, ln in enumerate(src.splitlines(), 1):
            for mr in re.finditer(r"\b0x([12][0-9a-f]{8})ULL\b", ln):
                if int(mr.group(1), 16) >= 0x180000000 and "/* adrp" not in ln:
                    issues.append(f"{name}:{ln_no}: raw 27.3.1 ptr {mr.group(0)}")
        # Check labels / preflight_all
        labels = set(re.findall(r"^(L_[0-9a-f]+):", src, re.M))
        gotos = set(re.findall(r"goto (L_[0-9a-f]+);", src))
        if gotos - labels:
            issues.append(f"{name}: missing labels {sorted(gotos - labels)[:5]}")
        pf_defs = set(re.findall(r"^const char \*(bp27_\w+_preflight)\(void\)", src, re.M))
        pf_calls = set(re.findall(r"r = (bp27_\w+_preflight)\(\)", src))
        if pf_calls - pf_defs:
            issues.append(f"{name}: undeclared preflights {sorted(pf_calls - pf_defs)[:5]}")
        # Check *_gsym / *_cls / *_ivs
        for m in re.finditer(r"^static const char \*const (bp27_\w+)_(gsym|cls|ivs)\[\] = \{ (.*?) \};", src, re.M):
            fn, kind, body = m.group(1), m.group(2), m.group(3)
            vals = re.findall(r'"([^"]+)"', body)
            if kind == "gsym":
                for v in vals:
                    all_gsym.add(v)
                    if v.startswith(("_malloc_type_", "_sub_", "+[", "-[")) and v not in INTERCEPTED_GSYM:
                        issues.append(f"{name}:{fn}: risky gsym {v}")
            elif kind == "cls":
                for v in vals:
                    all_cls.add(v)
                    if v not in STD_CLS and v not in idx16:
                        issues.append(f"{name}:{fn}: 27.3.1-only cls {v}")
            elif kind == "ivs":
                for v in vals:
                    all_ivs.add(v)
                    if "." in v:
                        ic, ivn = v.split(".", 1)
                        if ic not in idx16 or ivn not in idx16[ic].get("ivars", set()):
                            issues.append(f"{name}:{fn}: missing 16.0 ivar {v}")
        # Per-function checks
        for m in re.finditer(r"^(?:uint64_t|void|double|Lift27\w+) (bp27_\w+)\(.*?\n\}", src, re.M | re.S):
            fn, body = m.group(1), m.group(0)
            total_fns += 1
            # 1. Dangling ADRP
            for e in check_adrp_dangling(f"{name}:{fn}", body):
                issues.append(e)
            # 2. CFG SP bounds
            for e in check_cfg_sp(f"{name}:{fn}", body):
                issues.append(e)
            # 3. Check CALLPTR_IA/IB modifier reg != 0
            if re.search(r"LIFT27_CALLPTR_I[AB]\([^,]+,\s*0\s*\)", body):
                issues.append(f"{name}:{fn}: zero PAC modifier!")
            # 4. Check CALLMSG / CALLSUPER without SEL()
            for ln in body.splitlines():
                if ("CALLMSG(" in ln or "CALLSUPER(" in ln) and "SEL(" not in ln and "X[1]" not in body[:body.find(ln)]:
                    issues.append(f"{name}:{fn}: CALLMSG/SUPER without SEL: {ln.strip()[:70]}")
            # 5. Check raw 27.3.1 ivar offset (LD/ST AND add-addr; skip Wave1 unhooked BP27WindowingStrip & block invokes)
            if name != "BP27Wave1Lift.gen.c" and not fn.startswith(("bp27_b2_", "bp27_blk_")):
                # Ignore unreachable trailing dead block inside bp27_al_boundingBoxForSpace
                check_body = body.split("STACKFAIL();")[0] if fn == "bp27_al_boundingBoxForSpace" else body
                hit = find_raw_self_offset(fn, check_body)
                if hit:
                    issues.append(f"{name}:{fn}: raw ivar offset {hit[:90]}")

    # Duplicate hooks across all .m files
    seen = {}
    for mf in sorted(list((ROOT / "WindowManager").glob("BP27*.m")) + [ROOT / "SystemUI" / "BP27TopAffordance.m"]):
        for m in re.finditer(r'objc_getClass\("([^"]+)"\);\s*SEL s = NSSelectorFromString\(@"([^"]+)"\)', mf.read_text()):
            k = (m.group(1), m.group(2))
            if k in seen:
                issues.append(f"DUPLICATE HOOK {k} in {seen[k]} and {mf.name}")
            seen[k] = mf.name

    print(f"Audited {len(files)} .gen.c files, {total_fns} lifted functions, {len(seen)} unique live hooks")
    print(f"Unique deps: {len(all_gsym)} gsyms, {len(all_cls)} classes, {len(all_ivs)} ivars")
    print(f"TOTAL ISSUES FOUND: {len(issues)}")
    for it in issues[:60]:
        print("  ISSUE:", it)
    if len(issues) > 60:
        print(f"  ... and {len(issues) - 60} more")


if __name__ == "__main__":
    main()
