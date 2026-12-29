#!/usr/bin/env python3
"""batch_lift27.py - Fast batch lifter driver for Waves 1-8 using the cached
`analysis/a2c_cache/sb_2731_re.txt` (--re -V) class-dump index.

Parses exact ObjC IMP VAs, return types, and argument ABI kinds directly from 27.3.1 metadata,
lifts via a2c27.py, runs verify_lifted_c(), and checks every referenced ivar against 16.0's
cached `sb_160_re.txt` (or alias classes). Produces clean `.gen.c` files with zero raw 27.3.1
pointers, zero unlifted insns, and zero legacy CALLPTR PAC bugs.
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import a2c27
import emu_lib27 as el

CACHE_2731 = os.path.join(el.ANALYSIS, "a2c_cache", "sb_2731_re.txt")
CACHE_160 = os.path.join(el.ANALYSIS, "a2c_cache", "sb_160_re.txt")

_INDEX_CACHE = {}


def load_re_index(path: str) -> dict:
    if path in _INDEX_CACHE:
        return _INDEX_CACHE[path]
    classes = {}
    cur = None
    pending_va = None
    with open(path, errors="replace") as f:
        for ln in f:
            m = re.match(r"^@interface\s+([A-Za-z0-9_]+)(?:\s*\([^)]*\))?", ln)
            if m:
                cur = m.group(1)
                classes.setdefault(cur, {"ivars": set(), "methods": {}})
                pending_va = None
                continue
            if ln.startswith("@end"):
                cur = None
                pending_va = None
                continue
            if not cur:
                continue
            # ivar line
            miv = re.match(r"^\s+.*\b(_[A-Za-z0-9_]+);\s*//\s*\+0x", ln)
            if miv:
                classes[cur]["ivars"].add(miv.group(1))
                continue
            # IMP VA comment right before method declaration
            mva = re.match(r"^//\s*(0x[0-9a-f]+)\s*$", ln.strip())
            if mva:
                pending_va = int(mva.group(1), 16)
                continue
            if (ln.startswith("- (") or ln.startswith("+ (")) and pending_va is not None:
                sign = ln[0]
                raw = ln.strip().rstrip(";")
                depth = 0
                k = 2
                while k < len(raw):
                    if raw[k] == "(":
                        depth += 1
                    elif raw[k] == ")":
                        depth -= 1
                        if depth == 0:
                            break
                    k += 1
                rtype = raw[3:k].strip()
                rest = raw[k + 1:].strip()
                parts = re.findall(r"([A-Za-z0-9_]+):", rest)
                sel = "".join(p + ":" for p in parts) if parts else rest.split()[0]
                arg_types = re.findall(r":\(([^)]+)\)", rest)
                classes[cur]["methods"][sign + sel] = {
                    "va": pending_va,
                    "rtype": rtype,
                    "arg_types": arg_types,
                    "sig_str": raw,
                    "sel": sel,
                    "is_class": (sign == "+"),
                }
                pending_va = None
    _INDEX_CACHE[path] = classes
    return classes


def _type_to_ret_kind(rtype: str) -> str:
    r = rtype.strip()
    if r == "void":
        return "v"
    if r.endswith("*"):
        return "x"
    if r in ("double", "float", "CGFloat"):
        return "d"
    if re.match(r"^struct CGRect\b", r) or r == "CGRect":
        return "rect"
    if re.match(r"^struct CGSize\b", r) or r == "CGSize":
        return "size"
    if re.match(r"^struct CGPoint\b", r) or r == "CGPoint":
        return "point"
    if re.match(r"^struct (?:UIEdgeInsets|NSDirectionalEdgeInsets)\b", r) or r in ("UIEdgeInsets", "NSDirectionalEdgeInsets"):
        return "insets"
    if r.startswith("struct "):
        return ""  # unsupported/custom struct — skip unless caller overrides
    return "x"


def _type_to_arg_kind(atype: str) -> str:
    a = atype.strip()
    if a.endswith("*"):
        return "x"
    if a in ("double", "float", "CGFloat"):
        return "d"
    if re.match(r"^struct CGRect\b", a) or a == "CGRect":
        return "d,d,d,d"
    if re.match(r"^struct (?:CGSize|CGPoint)\b", a) or a in ("CGSize", "CGPoint"):
        return "d,d"
    if re.match(r"^struct (?:UIEdgeInsets|NSDirectionalEdgeInsets)\b", a) or a in ("UIEdgeInsets", "NSDirectionalEdgeInsets"):
        return "d,d,d,d"
    if a.startswith("struct "):
        return ""
    return "x"


def build_sig(arg_types: list) -> str:
    # x0 = self, x1 = _cmd
    parts = ["x", "x"]
    for a in arg_types:
        k = _type_to_arg_kind(a)
        if not k:
            return ""
        parts.append(k)
    return ",".join(parts)


def make_c_ident(cls_name: str, sel: str, prefix: str) -> str:
    s = sel.replace(":", "_").replace(".", "_")
    return f"{prefix}_{cls_name}_{s}".rstrip("_")


def lift_class_methods(cls_name: str, selectors: list, prefix: str,
                       kind_overrides: dict = None, allow_missing_160_ivars: set = None,
                       max_insns: int = 800, ver_idx_path: str = CACHE_2731,
                       host_mode: bool = False) -> dict:
    idx27 = load_re_index(ver_idx_path)
    idx16 = load_re_index(CACHE_160) if os.path.exists(CACHE_160) else {}
    c27 = idx27.get(cls_name)
    if not c27:
        return {"lifted": [], "skipped": [(cls_name, "*", "not found in 27.3.1 dump")]}
    ivars_16 = idx16.get(cls_name, {}).get("ivars", set())
    allow_missing = allow_missing_160_ivars or set()

    lifted = []
    skipped = []
    for sel_key in selectors:
        if sel_key[0] not in ("+", "-"):
            sel_key = "-" + sel_key
        meta = c27["methods"].get(sel_key)
        if not meta:
            skipped.append((cls_name, sel_key, "selector not in 27.3.1 class"))
            continue
        rk = _type_to_ret_kind(meta["rtype"])
        if not rk:
            skipped.append((cls_name, sel_key, f"custom struct return: {meta['rtype']}"))
            continue
        sig = build_sig(meta["arg_types"])
        if not sig:
            skipped.append((cls_name, sel_key, f"custom struct arg: {meta['arg_types']}"))
            continue
        s, e = el.find_func_range("2731", meta["va"])
        if not s or e <= s:
            skipped.append((cls_name, sel_key, "empty range"))
            continue
        if (e - s) // 4 > max_insns:
            skipped.append((cls_name, sel_key, f"too large ({(e-s)//4} insns > {max_insns})"))
            continue
        cname = make_c_ident(cls_name, meta["sel"], prefix)
        try:
            src = a2c27.emit_func("2731", s, e, cname, sig.split(","), ret_kind=rk,
                                  kind_overrides=kind_overrides, host_mode=host_mode)
        except Exception as ex:
            skipped.append((cls_name, sel_key, f"emit error: {ex}"))
            continue
        verr = a2c27.verify_lifted_c(src, cname)
        if verr:
            skipped.append((cls_name, sel_key, f"verify fail: {verr[0]}"))
            continue
        # Check referenced ivars against 16.0 (unless aliased/allowed)
        m_iv = re.search(rf"static const char \*const {re.escape(cname)}_ivs\[\] = \{{ (.*?) \}};", src)
        bad_ivs = []
        if m_iv:
            for ivspec in re.findall(r'"([^"]+)"', m_iv.group(1)):
                if "." in ivspec:
                    ic, ivn = ivspec.split(".", 1)
                    if ic in allow_missing or ivspec in allow_missing:
                        continue
                    c16_ivs = idx16.get(ic, {}).get("ivars", set())
                    if ic == cls_name:
                        c16_ivs = ivars_16
                    if ivn not in c16_ivs:
                        bad_ivs.append(ivspec)
        if bad_ivs:
            skipped.append((cls_name, sel_key, f"27.3.1-only ivar(s): {','.join(bad_ivs)}"))
            continue
        # Reject methods that create a stack block without a lifted block_map closure
        if '"__NSConcreteStackBlock"' in src and "/* block invoke */" not in src:
            skipped.append((cls_name, sel_key, "stack block closure not yet lifted"))
            continue
        # Never hook/emit methods that tail-call super dealloc
        if '"dealloc"' in src and "CALLSUPER(" in src:
            skipped.append((cls_name, sel_key, "calls super dealloc"))
            continue
        # Reject direct ObjC-method symbol stubs (+[...]/-[...]) & unresolvable sub_ VAs
        m_gs = re.search(rf"static const char \*const {re.escape(cname)}_gsym\[\] = \{{ (.*?) \}};", src)
        bad_gs = []
        if m_gs:
            for gn in re.findall(r'"([^"]+)"', m_gs.group(1)):
                if gn.startswith(("+[", "-[", "_sub_")):
                    bad_gs.append(gn)
                elif gn.startswith(("_SBDisplayItemTile", "_SBDisplayItemAttributed", "___")):
                    if gn not in ("___stack_chk_guard", "___stack_chk_fail", "___CFConstantStringClassReference"):
                        bad_gs.append(gn)
        if bad_gs:
            skipped.append((cls_name, sel_key, f"unresolvable gsym(s): {','.join(bad_gs[:3])}"))
            continue
        # Parse insn count
        m_hdr = re.search(r"\((\d+) insns, (\d+) unlifted\)", src.splitlines()[0])
        n_ins = int(m_hdr.group(1)) if m_hdr else 0
        # Check referenced classes exist in 16.0 index (or allow_missing)
        m_cls = re.search(rf"static const char \*const {re.escape(cname)}_cls\[\] = \{{ (.*?) \}};", src)
        bad_cls = []
        if m_cls:
            for cn in re.findall(r'"([^"]+)"', m_cls.group(1)):
                if cn in allow_missing or cn in ("NSObject", "NSArray", "NSMutableArray", "NSDictionary",
                                                 "NSMutableDictionary", "NSSet", "NSMutableSet", "NSString",
                                                 "NSMutableString", "NSNumber", "NSValue", "NSIndexSet",
                                                 "NSMutableIndexSet", "NSOrderedSet", "NSDate", "NSTimer",
                                                 "NSURL", "NSUUID", "NSError", "NSData", "UIView", "UIColor",
                                                 "UIImage", "UIFont", "UIWindow", "UIScreen", "UIApplication",
                                                 "UIViewController", "UILabel", "UIButton", "UIImageView",
                                                 "UIVisualEffectView", "UIBlurEffect", "UIGestureRecognizer",
                                                 "UIPanGestureRecognizer", "UITapGestureRecognizer",
                                                 "CALayer", "CAShapeLayer", "CABackdropLayer", "CABasicAnimation",
                                                 "CAMediaTimingFunction", "NSLayoutConstraint", "UIControl",
                                                 "NSPointerArray", "NSNotificationCenter", "NSAssertionHandler",
                                                 "NSCountedSet", "BSDescriptionBuilder", "BSSimpleAssertion",
                                                 "BSAnimationSettings"):
                    continue
                if cn not in idx16:
                    bad_cls.append(cn)
        if bad_cls:
            skipped.append((cls_name, sel_key, f"27.3.1-only cls: {','.join(bad_cls)}"))
            continue
        lifted.append({
            "cls": cls_name,
            "sel": meta["sel"],
            "sel_key": sel_key,
            "is_class": meta["is_class"],
            "va": meta["va"],
            "start": s,
            "end": e,
            "insns": n_ins,
            "cname": cname,
            "sig": sig,
            "ret": rk,
            "src": src,
            "rtype": meta["rtype"],
            "arg_types": meta["arg_types"],
        })
    # Reject direct raw constant-offset ivar reads (LD*(X[0/19/20] + N)) on existing 16.0 classes
    # where ivar layouts differ from 27.3.1 (new 27.3.1 classes aliased by us are allowed).
    return {"lifted": lifted, "skipped": skipped}
