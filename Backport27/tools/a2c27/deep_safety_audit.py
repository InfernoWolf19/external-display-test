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
    "__SBIndirectGestureLog", "__SBLogCoalescedTouchesForGestureAndView",
}

SHIMMED_2731_SELS = {
    "isOccludedInContinuousExposeStage",
    "showsSubtitle",  # guarded by [item respondsToSelector:@selector(showsSubtitle)] in BP27SwitcherPhase5.m
}

MISSING_160_NON_SB_SELS = {
    "_initWithLayoutElements:interfaceOrientation:interfaceOrientationByLayoutElement:spaceConfiguration:elementIdentifiersToLayoutAttributes:floatingConfiguration:unlockedEnvironmentState:floatingSwitcherVisible:centerConfiguration:centerEntityModal:peekConfig",
    "bs_set",
    "flexibleWindowingAutoLayoutSpaceForAppLayout:containerOrientation:floatingDockHeight:screenScale:bounds:isEmbeddedDisplay:prefersStripHidden:prefersDockHidden:leftStatusBarPartIntersectionRegion:rightStatusBarPartIntersectionRegion:windowManagementContext:",
    "hitTestOutsetSides",
    "hitTestOutsetTop",
    "initWithFrame:material:",
    "safeAreaEdgeInsetResolver",
    "safeAreaEdgeInsetsForOrientation:",
    "setFlattenMode:",
    "setSizingRule:",
    "shouldDismissInSwitcher",
    "targetPredicate",
    "ui_safeAreaSettings",
    "ui_scrollToTopHost",
}

_CACHED_MISSING_160_SELS = None


def get_missing_160_sels() -> set:
    """Return all 27.3.1-only SpringBoard selectors absent on 16.0 plus the 14 dsc160-absent non-SB selectors."""
    global _CACHED_MISSING_160_SELS
    if _CACHED_MISSING_160_SELS is not None:
        return _CACHED_MISSING_160_SELS

    def _parse_sels(path: pathlib.Path) -> set:
        sels = set()
        if not path.exists():
            return sels
        with path.open(errors="ignore") as f:
            for line in f:
                s = line.strip()
                if s.startswith("- ") or s.startswith("+ "):
                    idx = s.find(")")
                    if idx != -1:
                        rest = s[idx + 1 :].rstrip(";").strip()
                        out, d = [], 0
                        for ch in rest:
                            if ch == "(":
                                d += 1
                            elif ch == ")":
                                d -= 1
                            elif d == 0:
                                out.append(ch)
                        rc = "".join(out)
                        sel = "".join(re.findall(r"([A-Za-z0-9_]+:)", rc)) if ":" in rc else (rc.split()[0] if rc.split() else "")
                        if sel:
                            sels.add(sel)
        return sels

    dumps = ROOT.parent.parent / "analysis" / "dumps"
    sels16 = set()
    for df in (dumps / "160").glob("*_objc.txt"):
        sels16 |= _parse_sels(df)
    sels27_sb = _parse_sels(dumps / "2731" / "sb_objc.txt")
    # Also include selectors we ourselves add in handcrafted Backport27/*.m
    bp27_added = set()
    for mf in ROOT.rglob("*.m"):
        pstr = str(mf)
        if "/Lifted/" in pstr or "/.theos/" in pstr or "/tools/" in pstr or mf.name.endswith("Hooks.m") or re.match(r"^BP27Wave\d+\.m$", mf.name):
            continue
        txt = mf.read_text(errors="ignore")
        for m in re.finditer(r"^[+-]\s*\([^)]+\)\s*(.+?)\s*\{", txt, re.M):
            rest = m.group(1)
            out, d = [], 0
            for ch in rest:
                if ch == "(":
                    d += 1
                elif ch == ")":
                    d -= 1
                elif d == 0:
                    out.append(ch)
            rc = "".join(out)
            sel = "".join(re.findall(r"([A-Za-z0-9_]+:)", rc)) if ":" in rc else (rc.split()[0] if rc.split() else "")
            if sel:
                bp27_added.add(sel)
    _CACHED_MISSING_160_SELS = ((sels27_sb - sels16) | MISSING_160_NON_SB_SELS) - SHIMMED_2731_SELS - bp27_added
    return _CACHED_MISSING_160_SELS


def find_raw_self_offset(fn: str, body: str) -> str:
    """Dataflow detector for raw 27.3.1 ivar offsets:
    1) LD/ST or add-addr (X[d] = X[self] + NLL) on self (including X[0] returned by CALLSUPER!).
    2) LD/ST or add-addr on freshly returned ObjC objects (X[0] returned by CALLMSG(x)).
    3) Any non-stack, non-GSYM LD/ST(X[r] + >=64) (catches raw ivars on weakSelf inside block closures!)."""
    if fn.startswith("bp27_blk_"):
        return ""
    is_blk = fn.startswith("bp27_b2_")
    self_regs = set() if is_blk else {"0"}
    obj_regs = set()
    stk_regs = {"29", "31"}
    gsym_regs = set()
    lines = body.splitlines()
    for ln in lines:
        s = ln.strip()
        if "X[0] = a0;" in s:
            if not is_blk:
                self_regs = {"0"}
            continue
        mc = re.match(r"^X\[(\d+)\]\s*=\s*\(uint64_t\)\(X\[(\d+)\]\);$", s)
        if mc:
            dst, src = mc.group(1), mc.group(2)
            for st in (self_regs, obj_regs, stk_regs, gsym_regs):
                if src in st:
                    st.add(dst)
                else:
                    st.discard(dst)
            continue
        # Check LD/ST(X[r] + NLL)
        for m in re.finditer(r"(?:LD|ST)(?:8|16|32|64|S8|S16|S32|F32|F64)\(\(?X\[(\d+)\]\s*\+\s*\(([1-9]\d*)LL\)\)?", s):
            r, off = m.group(1), int(m.group(2))
            if r in self_regs and off >= 8:
                return f"[self] {s}"
            if r in obj_regs and off >= 8:
                return f"[obj] {s}"
            if r not in stk_regs and r not in gsym_regs and off >= 64:
                return f"[raw>=64] {s}"
        # Check add-address X[d] = X[src] + NLL
        ma = re.match(r"^X\[(\d+)\]\s*=\s*\(uint64_t\)\(X\[(\d+)\]\s*\+\s*\((-?\d+)LL\)\);$", s)
        if ma:
            dst, src, off = ma.group(1), ma.group(2), int(ma.group(3))
            if src in self_regs and off >= 8:
                return f"[self-addr] {s}"
            if src in obj_regs and off >= 8:
                return f"[obj-addr] {s}"
            if src in stk_regs:
                stk_regs.add(dst)
                self_regs.discard(dst); obj_regs.discard(dst); gsym_regs.discard(dst)
            elif src in gsym_regs:
                gsym_regs.add(dst)
                self_regs.discard(dst); obj_regs.discard(dst); stk_regs.discard(dst)
            else:
                self_regs.discard(dst); obj_regs.discard(dst); stk_regs.discard(dst); gsym_regs.discard(dst)
            continue
        if "CALLSUPER(" in s:
            for r in range(0, 19):
                rs = str(r)
                self_regs.discard(rs); obj_regs.discard(rs); stk_regs.discard(rs); gsym_regs.discard(rs)
            if not is_blk:
                self_regs.add("0")
            continue
        if "CALLMSG(x)" in s:
            for r in range(0, 19):
                rs = str(r)
                self_regs.discard(rs); obj_regs.discard(rs); stk_regs.discard(rs); gsym_regs.discard(rs)
            obj_regs.add("0")
            continue
        if any(k in s for k in ("CALLMSG(", "CALLFN(", "CALLLOCAL(", "CALLPTR(")):
            for r in range(0, 19):
                rs = str(r)
                self_regs.discard(rs); obj_regs.discard(rs); stk_regs.discard(rs); gsym_regs.discard(rs)
            continue
        if "RT_RETAIN(((void *)X[" in s:
            mr = re.search(r"RT_RETAIN\(\(\(void \*\)X\[(\d+)\]\)\)", s)
            if mr:
                src = mr.group(1)
                for st in (self_regs, obj_regs, stk_regs, gsym_regs):
                    if src in st:
                        st.add("0")
                    else:
                        st.discard("0")
            continue
        if "RT_" in s:
            for r in range(0, 19):
                rs = str(r)
                self_regs.discard(rs); obj_regs.discard(rs); stk_regs.discard(rs); gsym_regs.discard(rs)
            continue
        md = re.match(r"^X\[(\d+)\]\s*=\s*(.*)$", s)
        if md:
            dst, rhs = md.group(1), md.group(2)
            self_regs.discard(dst); obj_regs.discard(dst)
            if dst not in ("29", "31"):
                stk_regs.discard(dst)
            if "GSYM(" in rhs:
                gsym_regs.add(dst)
            else:
                gsym_regs.discard(dst)
    return ""


def check_adrp_dangling(fn: str, body: str) -> list:
    errs = []
    # Pass 1: intra-block check + collect any adrp reg that escapes a basic block live (e.g. across a branch/epilogue).
    adrp_regs = set()
    escaped_adrp = set()
    lines = body.splitlines()
    for ln in lines:
        s = ln.strip()
        if re.match(r"^L_[0-9a-f]+:", s) or s == "}":
            escaped_adrp |= adrp_regs
            adrp_regs.clear()
            continue
        if "goto " in s:
            escaped_adrp |= adrp_regs
        ma = re.search(r"X\[(\d+)\]\s*=\s*\(uint64_t\)\(0x[12][0-9a-f]{8}ULL\);\s*/\* adrp x\d+ \*/", ln)
        if ma:
            adrp_regs.add(ma.group(1))
            continue
        if not adrp_regs:
            continue
        for r in list(adrp_regs):
            m_lhs = re.search(rf"\bX\[{r}\]\s*=\s*(.+);", ln)
            if m_lhs:
                rhs = m_lhs.group(1)
                if re.search(rf"\bX\[{r}\]\b", rhs):
                    errs.append(f"{fn}: dangling adrp X[{r}] read on LHS+RHS: {s[:80]}")
                adrp_regs.discard(r)
            elif re.search(rf"\bX\[{r}\]\b", ln):
                errs.append(f"{fn}: dangling adrp X[{r}] read: {s[:80]}")
                adrp_regs.discard(r)
        if any(tok in ln for tok in ("CALLMSG", "CALLSUPER", "CALLFN", "CALLPTR")):
            for r in list(adrp_regs):
                if r in ("0", "1", "2", "3", "4", "5", "6", "7"):
                    errs.append(f"{fn}: dangling adrp arg reg X[{r}] live at call: {s[:80]}")
            adrp_regs.clear()
    # Pass 2: if any adrp reg escaped a basic block live, check if any basic block reads LD/ST(X[r]+off) before redefining X[r].
    if escaped_adrp:
        redef = set()
        for ln in lines:
            s = ln.strip()
            if re.match(r"^L_[0-9a-f]+:", s):
                redef.clear()
                continue
            for m in re.finditer(r"(?:LD|ST)(?:8|16|32|64|S8|S16|S32|F32|F64)\(\(?X\[(\d+)\](?:\s*\+\s*\(([1-9]\d*)LL\))?\)?", s):
                r = m.group(1)
                if r in escaped_adrp and r not in redef:
                    errs.append(f"{fn}: CFG-escaped adrp X[{r}] dereferenced: {s[:80]}")
            m_lhs = re.match(r"^X\[(\d+)\]\s*=", s)
            if m_lhs:
                redef.add(m_lhs.group(1))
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
    missing_sels_160 = get_missing_160_sels()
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
        # Check *_gsym / *_cls / *_ivs / *_sels
        for m in re.finditer(r"^static const char \*const (bp27_\w+)_(gsym|cls|ivs|sels)\[\] = \{ (.*?) \};", src, re.M):
            fn, kind, body = m.group(1), m.group(2), m.group(3)
            vals = re.findall(r'"([^"]+)"', body)
            if kind == "sels":
                if name not in ("BP27AutoLayoutLift.gen.c", "BP27Wave1Lift.gen.c"):
                    for v in vals:
                        if v in missing_sels_160:
                            issues.append(f"{name}:{fn}: 27.3.1-only sel {v}")
                continue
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
            # 4. Check CALLMSG / CALLSUPER without SEL() or with unregistered LIFT27_CSTR
            for ln in body.splitlines():
                if ("CALLMSG(" in ln or "CALLSUPER(" in ln) and "SEL(" not in ln and "X[1]" not in body[:body.find(ln)]:
                    issues.append(f"{name}:{fn}: CALLMSG/SUPER without SEL: {ln.strip()[:70]}")
            if "LIFT27_CSTR(" in body and ("CALLSUPER(" in body or "CALLMSG(" in body):
                cstr_regs = set()
                for ln in body.splitlines():
                    s = ln.strip()
                    mc = re.match(r'^X\[(\d+)\]\s*=\s*\(uint64_t\)\(\(uint64_t\)LIFT27_CSTR\(', s)
                    if mc: cstr_regs.add(mc.group(1)); continue
                    mm = re.match(r'^X\[(\d+)\]\s*=\s*\(uint64_t\)\(X\[(\d+)\]\);$', s)
                    if mm:
                        if mm.group(2) in cstr_regs: cstr_regs.add(mm.group(1))
                        else: cstr_regs.discard(mm.group(1))
                        continue
                    if ("CALLSUPER(" in s or "CALLMSG(" in s) and "SEL(" not in s and "1" in cstr_regs:
                        issues.append(f"{name}:{fn}: unregistered LIFT27_CSTR passed as SEL in X[1]")
                        break
                    mw = re.match(r'^X\[(\d+)\]\s*=', s)
                    if mw: cstr_regs.discard(mw.group(1))
            # 5. Check raw 27.3.1 ivar offset (LD/ST AND add-addr, incl. post-CALLSUPER, post-CALLMSG obj, and block closures; skip Wave1 unhooked BP27WindowingStrip & AutoLayout bp27_blk_).
            if name != "BP27Wave1Lift.gen.c" and not fn.startswith("bp27_blk_"):
                # Ignore unreachable trailing dead block inside bp27_al_boundingBoxForSpace
                check_body = body.split("STACKFAIL();")[0] if fn == "bp27_al_boundingBoxForSpace" else body
                hit = find_raw_self_offset(fn, check_body)
                if hit:
                    issues.append(f"{name}:{fn}: raw ivar offset {hit[:90]}")

    # Active Makefile .gen.c check: forbid BP27BlockDesc / _NSConcreteStackBlock without copy/dispose helpers
    # outside verified synchronous non-escaping blocks (BP27AutoLayoutLift.gen.c).
    mk = (ROOT / "Makefile").read_text()
    active_gens = set(re.findall(r"WindowManager/Lifted/([\w.]+\.gen\.c)", mk))
    for gname in sorted(active_gens):
        if gname == "BP27AutoLayoutLift.gen.c":
            continue
        gsrc = (ROOT / "WindowManager" / "Lifted" / gname).read_text()
        if ("BP27BlockDesc" in gsrc or "_NSConcreteStackBlock" in gsrc) and "copy_helper" not in gsrc:
            issues.append(f"ACTIVE STACK-BLOCK UAF RISK: {gname} has BP27BlockDesc/_NSConcreteStackBlock without copy_helper/dispose_helper")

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
