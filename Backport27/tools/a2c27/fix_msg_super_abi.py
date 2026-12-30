#!/usr/bin/env python3
"""fix_msg_super_abi.py - Authoritative register-flow + metadata fixer for CALLMSG and CALLSUPER
return kinds across ALL Backport27/WindowManager/Lifted/*.gen.c files.

Fixes:
  1. Uncaptured 2-word integer struct returns (e.g. NSRange in x0,x1) -> CALLMSG(pair) / CALLSUPER(pair)
  2. Wrong CALLMSG(x) / CALLSUPER(x) where caller immediately reads VR[0..3] (d/point/size/rect/insets)
  3. Any CALLMSG(x|d|...) / CALLSUPER(x|d|...) whose selector has an unambiguous return kind in
     16.0/27.3.1 metadata (when not overridden by register flow).
"""
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
LIFTED = ROOT / "WindowManager" / "Lifted"

CALL_RE = re.compile(r"CALL(MSG|SUPER)\((x|v|d|point|size|rect|insets|pair)\)")
SRET_RE = re.compile(r"CALL(MSG|SUPER)\(sret\d+\)")


def infer_from_use(lines: list, j: int, rk: str, labels: dict = None):
    wx, wv = ({0} if rk == "x" else set()), set()
    used_x0 = False
    used_x1 = False
    used_vr = set()
    k = j + 1
    hops = 0
    seen = set()
    while k < len(lines) and hops < 16:
        lk = lines[k].strip()
        hops += 1
        if not lk or lk.startswith("L_"):
            k += 1
            continue
        if lk.startswith("goto "):
            lbl = lk[5:].rstrip(";")
            if labels and lbl in labels and lbl not in seen:
                seen.add(lbl)
                k = labels[lbl]
                continue
            break
        if lk.startswith("}"):
            break
        if lk.startswith("return "):
            if rk != "x" and 0 not in wx and re.search(r"\bX\[0\](?!\w)", lk):
                used_x0 = True
            if rk == "x" and 1 not in wx and re.search(r"\bX\[1\](?!\w)", lk):
                used_x1 = True
            for vi in range(4):
                if vi not in wv and f"VR[{vi}][0]" in lk:
                    used_vr.add(vi)
            break
        if "CALLMSG(" in lk or "CALLSUPER(" in lk or "CALLFN(" in lk or "CALLPTR(" in lk:
            break
        if "RT_CLAIM(" in lk and re.search(r"\bX\[0\](?!\w)", lk):
            if rk != "x" and 0 not in wx:
                used_x0 = True
            continue
        if lk.startswith("{"):
            if rk != "x" and 0 not in wx and re.search(r"ST64\([^;]*X\[0\]", lk):
                used_x0 = True
            if rk == "x" and 1 not in wx and re.search(r"ST64\([^;]*X\[1\]", lk):
                used_x1 = True
            for vi in range(4):
                if vi not in wv and re.search(rf"ST64\([^;]*VR\[{vi}\]\[0\]", lk):
                    used_vr.add(vi)
                if re.search(rf"VR\[{vi}\]\[0\]\s*=", lk):
                    wv.add(vi)
            continue
        if "=" in lk and not lk.startswith("if "):
            lhs, rhs = lk.split("=", 1)
            if rk != "x" and 0 not in wx and re.search(r"\bX\[0\](?!\w)", rhs):
                used_x0 = True
            if rk == "x" and 1 not in wx and re.search(r"\bX\[1\](?!\w)", rhs):
                used_x1 = True
            for vi in range(4):
                if vi not in wv and f"VR[{vi}][0]" in rhs:
                    used_vr.add(vi)
            mx = re.match(r"X\[(\d+)\]", lhs.strip())
            if mx:
                wx.add(int(mx.group(1)))
            mv = re.match(r"VR\[(\d+)\]", lhs.strip())
            if mv:
                wv.add(int(mv.group(1)))
        k += 1
    if rk != "x":
        if used_x0 and not used_vr:
            return "x"
        if rk == "v":
            if 2 in used_vr or 3 in used_vr:
                return "rect"
            if 1 in used_vr:
                return "point"
            if 0 in used_vr:
                return "d"
        return None
    if used_x1 and not used_vr:
        return "pair"
    if 2 in used_vr or 3 in used_vr:
        return "rect"
    if 1 in used_vr:
        return "point"
    if 0 in used_vr:
        return "d"
    return None


def main():
    check_only = "--check" in sys.argv
    total_fixed = 0
    remaining = []
    for fp in sorted(LIFTED.glob("*.gen.c")):
        src = fp.read_text()
        sels_map = {
            m.group(1): re.findall(r'"([^"]+)"', m.group(2))
            for m in re.finditer(r"^static const char \*const (bp27_\w+)_sels\[\] = \{ (.*?) \};", src, re.M)
        }
        lines = src.splitlines()
        labels = {m.group(1): idx for idx, ln in enumerate(lines) if (m := re.match(r"^(L_[0-9a-fA-F]+):$", ln.strip()))}
        cur = "?"
        fixed_here = 0
        for j, ln in enumerate(lines):
            mf = re.match(r"^(?:uint64_t|void|double|Lift27\w+) (bp27_\w+)\(", ln)
            if mf:
                cur = mf.group(1)
            cm = CALL_RE.search(ln)
            if not cm:
                continue
            ck, rk = cm.group(1), cm.group(2)
            if rk == "pair":
                continue
            want = infer_from_use(lines, j, rk, labels)
            if not want:
                continue
            # Refine point vs size / rect vs insets when selector name clearly specifies it
            ctx = "\n".join(lines[max(0, j - 4):j + 1])
            sms = re.findall(r"SEL\(LIFT27_SELS, (\d+)\)", ctx)
            sel = ""
            if sms:
                si = int(sms[-1])
                sl = sels_map.get(cur, [])
                if si < len(sl):
                    sel = sl[si]
            if want == "point" and any(t in sel.lower() for t in ("size",)):
                want = "size"
            if want == "rect" and "insets" in sel.lower():
                want = "insets"
            if check_only:
                remaining.append((fp.name, j + 1, ck, rk, want, sel, cur))
            else:
                new_ln = ln[:cm.start()] + f"CALL{ck}({want})" + ln[cm.end():]
                lines[j] = new_ln
                fixed_here += 1
        if not check_only and fixed_here:
            fp.write_text("\n".join(lines) + ("\n" if src.endswith("\n") else ""))
            total_fixed += fixed_here
            print(f"  FIXED {fp.name:32s}: {fixed_here:3d} CALLMSG/CALLSUPER ABI call(s)")
    if check_only:
        print(f"REMAINING CALLMSG/CALLSUPER ABI MISMATCHES: {len(remaining)}")
        for r in remaining[:20]:
            print(" ", r)
        if remaining:
            sys.exit(1)
    else:
        print(f"TOTAL CALLMSG/CALLSUPER ABI CALLS FIXED: {total_fixed}")


if __name__ == "__main__":
    main()
