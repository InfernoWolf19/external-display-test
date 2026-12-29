#!/usr/bin/env python3
"""selmap27.py - Build and query selector return-kind / signature tables from ObjC dumps
for iPadOS 16.0 (20A8372) and 27.3.1 (24C101).

Caches parsed JSON maps under <BP27_ANALYSIS_DIR>/a2c_cache/selmap_{ver}.json.
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from emu_lib27 import ANALYSIS, CACHE_DIR

DUMP_FILES = {
    "160": [
        "dumps/160/sb_objc.txt",
        "dumps/160/sbf_objc.txt",
        "dumps/160/dbs_objc.txt",
        "dumps/160/ce_module_objc.txt",
        "dumps/160/bbd_objc.txt",
        "dumps/160/pointeruid_objc.txt",
        "dumps/160/mx_objc.txt",
    ],
    "2731": [
        "dumps/2731/sb_objc.txt",
        "dumps/2731/sbf_objc.txt",
        "dumps/2731/dbs_objc.txt",
        "dumps/2731/suiwk_objc.txt",
        "dumps/2731/sbdisplay_objc.txt",
        "dumps/2731/shellscene_objc.txt",
        "dumps/2731/uikit_objc.txt",
        "dumps/2731/bbd_objc.txt",
        "dumps/2731/pointeruid_objc.txt",
        "dumps/2731/mx_objc.txt",
    ],
}


def classify_ret_type(t: str) -> str:
    t = t.strip()
    if t == "void":
        return "v"
    if t.endswith("*"):
        return "x"
    if t in ("double", "float", "CGFloat"):
        return "d"
    if re.match(r"^struct CGRect\b", t) or t == "CGRect":
        return "rect"
    if re.match(r"^struct CGSize\b", t) or t == "CGSize":
        return "size"
    if re.match(r"^struct CGPoint\b", t) or t == "CGPoint":
        return "point"
    if re.match(r"^struct (?:UIEdgeInsets|NSDirectionalEdgeInsets)\b", t) or t in ("UIEdgeInsets", "NSDirectionalEdgeInsets"):
        return "insets"
    if t.startswith("struct "):
        return "struct"
    return "x"


def extract_selector(rest: str):
    for _ in range(4):
        rest = re.sub(r"\{[^{}]*\}", "", rest)
    rest = re.sub(r"\((?:[^()]|\([^()]*\))*\)", "", rest.split(";")[0])
    parts = re.findall(r"([A-Za-z0-9_]+):", rest)
    if parts:
        return "".join(p + ":" for p in parts)
    toks = rest.split()
    return toks[0].strip() if toks else None


def build_selmap(ver: str, force: bool = False) -> dict:
    out_path = os.path.join(CACHE_DIR, f"selmap_{ver}.json")
    if not force and os.path.exists(out_path):
        return json.load(open(out_path))
    smap = {}
    for rel in DUMP_FILES.get(ver, []):
        path = os.path.join(ANALYSIS, rel)
        if not os.path.exists(path):
            continue
        with open(path, errors="replace") as f:
            for ln in f:
                if not (ln.startswith("- (") or ln.startswith("+ (")):
                    continue
                depth = 0
                k = 2
                while k < len(ln):
                    if ln[k] == "(":
                        depth += 1
                    elif ln[k] == ")":
                        depth -= 1
                        if depth == 0:
                            break
                    k += 1
                if k >= len(ln):
                    continue
                rtype = classify_ret_type(ln[3:k])
                sel = extract_selector(ln[k + 1:])
                if not sel:
                    continue
                prev = smap.get(sel)
                if prev is None:
                    smap[sel] = [rtype]
                elif rtype not in prev:
                    prev.append(rtype)
    with open(out_path, "w") as f:
        json.dump(smap, f)
    return smap


def get_ret_kinds(ver: str, sel: str) -> list:
    return build_selmap(ver).get(sel, [])


if __name__ == "__main__":
    ver = sys.argv[1] if len(sys.argv) > 1 else "2731"
    force = "--force" in sys.argv
    m = build_selmap(ver, force=force)
    print(f"selmap[{ver}]: {len(m)} unique selectors cached")
    if len(sys.argv) > 2 and not sys.argv[2].startswith("--"):
        q = sys.argv[2]
        print(f"  {q} -> {m.get(q, [])}")
