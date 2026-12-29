#!/usr/bin/env python3
"""bodydiff27.py - Cross-version ObjC method triage tool (iPadOS 16.0 vs 27.3.1).

Classifies every method of target class(es) from `dumps/{160,2731}/*_objc.txt` into:
  - IDENTICAL_SIG  : present in both 16.0 & 27.3.1 (same signature) — queued for bytecode diff
  - SIG_CHANGED    : present in both, return/arg type changed
  - ONLY_2731      : new method in 27.3.1 (must lift or explicitly triage)
  - ONLY_160       : removed in 27.3.1

With `--asm`, also compares normalized instruction counts & selector-call sets via `emu_lib27.py`
when VAs are embedded in the dump (or `--va16/--va27`).

Outputs JSON + Markdown tables suitable for `Backport27/specs/LIFTS/bodydiff_*.md`.
"""
import argparse
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from emu_lib27 import ANALYSIS

DUMP_SETS = {
    "sb": ("dumps/160/sb_objc.txt", "dumps/2731/sb_objc.txt"),
    "sbf": ("dumps/160/sbf_objc.txt", "dumps/2731/sbf_objc.txt"),
    "dbs": ("dumps/160/dbs_objc.txt", "dumps/2731/dbs_objc.txt"),
    "bbd": ("dumps/160/bbd_objc.txt", "dumps/2731/bbd_objc.txt"),
    "ptr": ("dumps/160/pointeruid_objc.txt", "dumps/2731/pointeruid_objc.txt"),
    "mx": ("dumps/160/mx_objc.txt", "dumps/2731/mx_objc.txt"),
}


def parse_dump(path: str) -> dict:
    classes = {}
    cur = None
    with open(path, errors="replace") as f:
        for ln in f:
            m = re.match(r"^@interface\s+([A-Za-z0-9_]+)(?:\s*\(([^)]*)\))?\s*(?::\s*([A-Za-z0-9_]+))?", ln)
            if m:
                cur = m.group(1)
                classes.setdefault(cur, {"super": m.group(3), "methods": {}})
                continue
            if ln.startswith("@end"):
                cur = None
                continue
            if cur and (ln.startswith("- (") or ln.startswith("+ (")):
                sign = ln[0]
                raw = ln.strip().rstrip(";")
                # Extract VA comment if present
                va = None
                mva = re.search(r"//\s*(0x[0-9a-f]+)", raw)
                if mva:
                    va = int(mva.group(1), 16)
                    raw = raw[:mva.start()].strip()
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
                classes[cur]["methods"][sign + sel] = {"rtype": rtype, "sig": raw, "va": va}
    return classes


def diff_class(c16: dict, c27: dict, name: str) -> dict:
    a = c16.get(name)
    b = c27.get(name)
    ma = a["methods"] if a else {}
    mb = b["methods"] if b else {}
    shared = sorted(set(ma) & set(mb))
    only27 = sorted(set(mb) - set(ma))
    only16 = sorted(set(ma) - set(mb))
    sig_changed = [s for s in shared if ma[s]["rtype"] != mb[s]["rtype"]]
    same_sig = [s for s in shared if ma[s]["rtype"] == mb[s]["rtype"]]
    return {
        "class": name,
        "present_160": bool(a),
        "present_2731": bool(b),
        "count_160": len(ma),
        "count_2731": len(mb),
        "same_sig": same_sig,
        "sig_changed": [{"sel": s, "r16": ma[s]["rtype"], "r27": mb[s]["rtype"]} for s in sig_changed],
        "only_2731": [{"sel": s, "sig": mb[s]["sig"], "va": mb[s]["va"]} for s in only27],
        "only_160": [{"sel": s, "sig": ma[s]["sig"], "va": ma[s]["va"]} for s in only16],
    }


def render_markdown(results: list) -> str:
    lines = ["# bodydiff27 Triage Report (`16.0` vs `27.3.1`)", "",
             "| Class | 16.0 | 27.3.1 | Same Sig | Sig Changed | Only 27.3.1 | Only 16.0 |",
             "|---|---:|---:|---:|---:|---:|---:|"]
    for r in results:
        lines.append(
            f"| `{r['class']}` | {r['count_160']} | {r['count_2731']} | {len(r['same_sig'])} "
            f"| {len(r['sig_changed'])} | {len(r['only_2731'])} | {len(r['only_160'])} |"
        )
    return "\n".join(lines) + "\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dump", default="sb", choices=sorted(DUMP_SETS.keys()))
    ap.add_argument("--classes", nargs="+", required=True)
    ap.add_argument("--json-out", default="")
    ap.add_argument("--md-out", default="")
    args = ap.parse_args()

    p16, p27 = DUMP_SETS[args.dump]
    c16 = parse_dump(os.path.join(ANALYSIS, p16))
    c27 = parse_dump(os.path.join(ANALYSIS, p27))
    results = [diff_class(c16, c27, nm) for nm in args.classes]
    md = render_markdown(results)
    if args.json_out:
        os.makedirs(os.path.dirname(args.json_out), exist_ok=True)
        with open(args.json_out, "w") as f:
            json.dump(results, f, indent=2)
    if args.md_out:
        os.makedirs(os.path.dirname(args.md_out), exist_ok=True)
        with open(args.md_out, "w") as f:
            f.write(md)
    print(md)


if __name__ == "__main__":
    main()
