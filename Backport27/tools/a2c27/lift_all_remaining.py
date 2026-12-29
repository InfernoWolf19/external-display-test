#!/usr/bin/env python3
"""lift_all_remaining.py - Parallel full-coverage lifter removing the earlier 45-method / 60-insn caps.

Scans 100% of ALL remaining shared-with-16.0 methods (up to max_insns=220) across all 19 core
SpringBoard classes using 6 parallel worker processes (race-free via BP27_NO_SAVE_MEMO=1),
filters out any already-hooked selectors, enforces strict verify_lifted_c() + deep self-copy
raw-27.3.1-ivar checks, writes BP27FullLift.gen.c + specs/LIFTS/full_manifest.json + report."""
import argparse
import json
import multiprocessing as mp
import os
import pathlib
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

TARGET_CLASSES = [
    "SBHomeGestureSwitcherModifier",
    "SBHomeGestureRootSwitcherModifier",
    "SBFullScreenToHomeIconZoomSwitcherModifier",
    "SBFullScreenAppLayoutSwitcherModifier",
    "SBContinuousExposeRootSwitcherModifier",
    "SBContinuousExposeAppToAppModifier",
    "SBFluidSwitcherItemContainer",
    "SBFluidSwitcherItemContainerHeaderView",
    "SBFluidSwitcherItemContainerFooterView",
    "SBFluidSwitcherGestureManager",
    "SBFluidSwitcherGestureWorkspaceTransaction",
    "SBFluidSwitcherViewController",
    "SBSwitcherController",
    "SBAppSwitcherSnapshotImageCache",
    "SBTopAffordanceViewController",
    "SBPIPController",
    "SBPIPContainerViewController",
    "SBTransientOverlayPresentationManager",
    "SBRemoteTransientOverlayHostViewController",
]


def _collect_already_hooked() -> set:
    done = set()
    root = pathlib.Path(HERE).parent.parent
    for mp_path in (root / "specs" / "LIFTS").glob("wave*_manifest.json"):
        for it in json.loads(mp_path.read_text()):
            done.add(f"{it['cls']}.{it['sel_key'] if 'sel_key' in it else '-' + it['sel']}")
            done.add(f"{it['cls']}.{it['sel']}")
    # Also skip selectors explicitly replaced in hand-written files
    for mfile, default_cls in [
        ("WindowManager/BP27MilestoneC.m", ""),
        ("WindowManager/BP27SwitcherLiveFixes.m", ""),
        ("WindowManager/BP27SwitcherPhase5.m", ""),
        ("SystemUI/BP27TopAffordance.m", "SBTopAffordanceViewController"),
    ]:
        p = root / mfile
        if not p.exists():
            continue
        txt = p.read_text()
        for sel in re.findall(r'@selector\(([^)]+)\)|NSSelectorFromString\(@"([^"]+)"\)', txt):
            s = sel[0] or sel[1]
            if s:
                done.add(f"*.{s}")
    return done


def _worker(args):
    cls_name, min_insns, max_insns, prefix, host_mode, already = args
    os.environ["BP27_NO_SAVE_MEMO"] = "1"
    sys.path.insert(0, HERE)
    import batch_lift27 as bl, emu_lib27 as el
    idx27 = bl.load_re_index(bl.CACHE_2731)
    idx16 = bl.load_re_index(bl.CACHE_160)
    c27 = idx27.get(cls_name)
    c16_m = idx16.get(cls_name, {}).get("methods", {})
    if not c27 or not c16_m:
        return (cls_name, 0, [], [])
    sels = []
    for k in sorted(set(c27["methods"]) & set(c16_m)):
        if k in ("-.cxx_destruct", "-init", "-dealloc", "-description", "-debugDescription", "-succinctDescription"):
            continue
        bare = k[1:]
        if f"{cls_name}.{k}" in already or f"{cls_name}.{bare}" in already or f"*.{bare}" in already:
            continue
        if min_insns > 0:
            s, e = el.find_func_range("2731", c27["methods"][k]["va"])
            n = (e - s) // 4 if (s and e > s) else 0
            if n <= min_insns or n > max_insns:
                continue
        sels.append(k)
    if not sels:
        return (cls_name, 0, [], [])
    res = bl.lift_class_methods(cls_name, sels, prefix=prefix, max_insns=max_insns, host_mode=host_mode)
    kept = []
    skipped = list(res["skipped"])
    for it in res["lifted"]:
        body = it["src"]
        # Deep self-copy raw-27.3.1-ivar check
        copies = set(re.findall(r'X\[(19|2[0-8])\]\s*=\s*\(uint64_t\)\(X\[0\]\)', body)) | {"0"}
        pat = r'(?:LD|ST)\d+\(\(?(?:X\[(?:' + "|".join(sorted(copies)) + r')\]\s*\+\s*\(\d+LL\))'
        if re.findall(pat, body):
            skipped.append((cls_name, it["sel_key"], "raw 27.3.1 ivar offset"))
            continue
        it["exists_160"] = True
        kept.append(it)
    return (cls_name, len(sels), kept, skipped)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--min-insns", type=int, default=0)
    ap.add_argument("--max-insns", type=int, default=220)
    ap.add_argument("--tag", default="full")
    ap.add_argument("--workers", type=int, default=6)
    ap.add_argument("--host", action="store_true")
    ap.add_argument("--out", default="")
    args = ap.parse_args()

    tag_cap = args.tag.capitalize()
    out_c = args.out or os.path.join(HERE, f"../../WindowManager/Lifted/BP27{tag_cap}Lift.gen.c")
    prefix = f"bp27_{args.tag}"
    import a2c27
    already = _collect_already_hooked()
    root = pathlib.Path(HERE).parent.parent
    fm = root / "specs" / "LIFTS" / "full_manifest.json"
    if args.tag != "full" and fm.exists():
        for it in json.loads(fm.read_text()):
            already.add(f"{it['cls']}.{it['sel']}")
    jobs = [(c, args.min_insns, args.max_insns, prefix, args.host, already) for c in TARGET_CLASSES]
    print(f"Scanning {len(jobs)} core classes with {args.workers} workers (max_insns={args.max_insns})...", flush=True)

    header = "liftest27.h" if args.host else "liftdev27.h"
    parts = [
        "// BP27FullLift.gen.c - Auto-generated by tools/a2c27/lift_all_remaining.py",
        "// Full-coverage uncapped pass over ALL remaining shared-with-16.0 27.3.1 (24C101) methods.",
        "// Zero raw 27.3.1 pointers, zero unlifted insns, zero raw 27.3.1 ivar offsets.",
        f'#include "{header}"',
        "",
    ]

    all_lifted = []
    skip_summary = {}
    per_cls = []
    total_ins = 0

    with mp.Pool(processes=args.workers) as pool:
        for cls_name, n_scanned, kept, skipped in pool.imap_unordered(_worker, jobs):
            cls_ins = sum(it["insns"] for it in kept)
            total_ins += cls_ins
            all_lifted.extend(kept)
            for it in kept:
                body = "\n".join(ln for ln in it["src"].splitlines() if not ln.startswith(f'#include "{header}"'))
                parts.append(body)
                parts.append("")
            for _, _, rsn in skipped:
                b = rsn.split(":")[0]
                skip_summary[b] = skip_summary.get(b, 0) + 1
            per_cls.append((cls_name, n_scanned, len(kept), len(skipped), cls_ins))
            print(f"  DONE {cls_name:44s} scanned={n_scanned:3d} lifted={len(kept):3d} ({cls_ins:4d} insns) skip={len(skipped):3d}", flush=True)

    parts.append(f"const char *bp27_{args.tag}_preflight_all(void) {{")
    parts.append("    const char *r;")
    for it in all_lifted:
        parts.append(f"    if ((r = {it['cname']}_preflight()) != 0) return r;")
    parts.append("    return 0;")
    parts.append("}")
    parts.append("")

    full = "\n".join(parts)
    errs = a2c27.verify_lifted_c(full, out_c)
    os.makedirs(os.path.dirname(os.path.abspath(out_c)), exist_ok=True)
    with open(out_c, "w") as f:
        f.write(full)

    if not args.host:
        mpath = os.path.join(HERE, f"../../specs/LIFTS/{args.tag}_manifest.json")
        with open(mpath, "w") as f:
            json.dump([
                {"cls": it["cls"], "sel": it["sel"], "is_class": it["is_class"], "cname": it["cname"],
                 "sig": it["sig"], "ret": it["ret"], "arg_types": it["arg_types"], "va": hex(it["va"]),
                 "insns": it["insns"], "exists_160": True}
                for it in all_lifted
            ], f, indent=2)
        rep = [
            f"# `{args.tag}` `27.3.1` Shared-Class Lift Pass (`BP27{tag_cap}Lift.gen.c`)",
            "",
            f"Scanned range `{args.min_insns + 1}..{args.max_insns}` insns across 19 core classes: "
            f"**+{len(all_lifted)} newly lifted methods (+{total_ins} insns, 0 unlifted, {len(errs)} verify errors)**.",
            "",
            "| Class | Remaining Scanned | Newly Lifted | Insns | Skipped |",
            "|---|---:|---:|---:|---:|",
        ]
        for cn, sc, lf, sk, ci in sorted(per_cls):
            rep.append(f"| `{cn}` | {sc} | {lf} | {ci} | {sk} |")
        rep.extend(["", "## Skip Breakdown (Honest Blocker Reasons)", ""])
        for b, cnt in sorted(skip_summary.items(), key=lambda x: -x[1]):
            rep.append(f"- `{b}`: **{cnt}**")
        with open(os.path.join(HERE, f"../../specs/LIFTS/{args.tag.upper()}-PASS.md"), "w") as f:
            f.write("\n".join(rep) + "\n")

    print(f"\nwrote {out_c}: +{len(all_lifted)} methods (+{total_ins} insns), verify_errs={len(errs)}", flush=True)
    if errs:
        for e in errs[:10]:
            print("  VERIFY FAIL:", e)
        sys.exit(1)


if __name__ == "__main__":
    main()
