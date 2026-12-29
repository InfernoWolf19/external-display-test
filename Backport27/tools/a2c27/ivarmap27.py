#!/usr/bin/env python3
"""ivarmap27.py - Build class ivar-layout maps for iPadOS 16.0 and 27.3.1, and compute
cross-version ivar compatibility (matched, missing in 16.0, offset shifted).

Caches under <BP27_ANALYSIS_DIR>/a2c_cache/ivarmap_{ver}.json.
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
        "dumps/2731/bbd_objc.txt",
        "dumps/2731/pointeruid_objc.txt",
        "dumps/2731/mx_objc.txt",
    ],
}


def build_ivarmap(ver: str, force: bool = False) -> dict:
    out_path = os.path.join(CACHE_DIR, f"ivarmap_{ver}.json")
    if not force and os.path.exists(out_path):
        return json.load(open(out_path))
    tab = {}
    for rel in DUMP_FILES.get(ver, []):
        path = os.path.join(ANALYSIS, rel)
        if not os.path.exists(path):
            continue
        cur = None
        with open(path, errors="replace") as f:
            for ln in f:
                m = re.match(r"^@interface\s+([A-Za-z0-9_]+)(?:\s*\(([^)]*)\))?\s*(?::\s*([A-Za-z0-9_]+))?", ln)
                if m and ("{" in ln):
                    cur = m.group(1)
                    tab.setdefault(cur, {"super": m.group(3), "ivars": {}})
                    continue
                if cur:
                    if ln.startswith("}"):
                        cur = None
                        continue
                    # ipsw class-dump format: "    Type _name; // +0x18 0x8" or without comment
                    m2 = re.match(r"^\s+(.+?)\b([A-Za-z_][A-Za-z0-9_]*)\s*;\s*(?://\s*\+0x([0-9a-f]+)\s+0x([0-9a-f]+))?", ln)
                    if m2:
                        name = m2.group(2)
                        off = int(m2.group(4), 16) if m2.group(4) else None
                        sz = int(m2.group(3), 16) if m2.group(3) else None
                        tab[cur]["ivars"][name] = {"off": off, "size": sz, "type": m2.group(1).strip()}
    with open(out_path, "w") as f:
        json.dump(tab, f)
    return tab


def find_ivar_by_offset(ver: str, cls_name: str, off: int):
    tab = build_ivarmap(ver)
    seen = set()
    cur = cls_name
    while cur and cur not in seen:
        seen.add(cur)
        info = tab.get(cur)
        if not info:
            break
        for nm, meta in info["ivars"].items():
            if meta["off"] == off:
                return (cur, nm, meta["type"], meta["size"])
        cur = info.get("super")
    return None


def diff_class_ivars(cls_name: str) -> dict:
    m16 = build_ivarmap("160").get(cls_name, {"ivars": {}})["ivars"]
    m27 = build_ivarmap("2731").get(cls_name, {"ivars": {}})["ivars"]
    shared = sorted(set(m16) & set(m27))
    added = sorted(set(m27) - set(m16))
    removed = sorted(set(m16) - set(m27))
    shifted = [(k, m16[k]["off"], m27[k]["off"]) for k in shared if m16[k]["off"] != m27[k]["off"]]
    return {"class": cls_name, "shared": len(shared), "added": added, "removed": removed, "shifted": shifted}


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("usage: ivarmap27.py <160|2731|diff> [ClassName] [--force]")
        sys.exit(2)
    force = "--force" in sys.argv
    cmd = sys.argv[1]
    if cmd == "diff" and len(sys.argv) > 2:
        print(json.dumps(diff_class_ivars(sys.argv[2]), indent=2))
    else:
        tab = build_ivarmap(cmd, force=force)
        print(f"ivarmap[{cmd}]: {len(tab)} classes with ivars cached")
        if len(sys.argv) > 2 and not sys.argv[2].startswith("--"):
            print(json.dumps(tab.get(sys.argv[2], {}), indent=2))
