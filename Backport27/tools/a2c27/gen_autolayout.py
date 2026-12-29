#!/usr/bin/env python3
"""gen_autolayout.py - Reproducibly lifts ALL 17 methods + ALL 8 stack-block closures of
iPadOS 27.3.1 (24C101) SBFlexibleWindowingAutoLayoutController into:
  - Backport27/WindowManager/Lifted/BP27AutoLayoutLift.gen.c  (device build, liftdev27.h)
  - --host <path>                                             (Unicorn equivalence test, liftest27.h)
Zero raw 27.3.1 pointers, zero unlifted instructions.
"""
import argparse
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import a2c27

METHODS = [
    ("spaceByPerformingFlexibleAutoLayout", 0x22a6754a0, 0x22a675c9c, "x,x,x,x,x,x,x", "x"),
    ("snapPositionIfNecessary",             0x22a675c9c, 0x22a675f10, "x,x,x,x,x,x", "x"),
    ("snapPositionToRect",                  0x22a675f10, 0x22a67663c, "x,x,x,x,x,x,x,x,d,d,d,d", "x"),
    ("snapSizeIfNecessary",                 0x22a67663c, 0x22a67690c, "x,x,x,x,x,x", "x"),
    ("snapSizeToRect",                      0x22a67690c, 0x22a676d24, "x,x,x,x,x,x,x,x,d,d,d,d", "x"),
    ("updateOcclusion",                     0x22a676d24, 0x22a676fb8, "x,x,x,d,d,d,d", "v"),
    ("updateOccupiedArea",                  0x22a676fb8, 0x22a677220, "x,x,x,x", "v"),
    ("updateGroupings",                     0x22a677220, 0x22a677830, "x,x,x,x", "v"),
    ("boundingBoxForSpace",                 0x22a677830, 0x22a677adc, "x,x,x,x", "rect"),
    ("updateCompactedFrames",               0x22a677adc, 0x22a677d68, "x,x,x,x", "v"),
    ("isStripVisible",                      0x22a677d68, 0x22a677e90, "x,x,x,x,d,d,d,d,d", "x"),
    ("stageAreaForBoundingBox",             0x22a677e90, 0x22a677ff8, "x,x,x,x,d,d,d,d,d", "rect"),
    ("isDockVisible",                       0x22a677ff8, 0x22a6780d0, "x,x,x,x,d,d,d,d", "x"),
    ("effectiveStageArea",                  0x22a6780d0, 0x22a678268, "x,x,x,x,x", "rect"),
    ("updateOwnedRectEdges",                0x22a678268, 0x22a678604, "x,x,x,x", "v"),
    ("updateExposeFrames",                  0x22a678604, 0x22a678dfc, "x,x,x,x", "v"),
    ("clusterForExpose",                    0x22a678dfc, 0x22a679bd0, "x,x,x,x,x,d,d,d,d,d,d,d", "v"),
]

# All 8 stack-block invoke closures immediately following their parent methods (0 copy/dispose helpers).
BLOCKS = [
    ("bbox_enum", 0x22a6779f4, 0x22a677adc, "x,x,x,x", "v"),
    ("expose_b0", 0x22a679bd0, 0x22a679bfc, "x,x",     "v"),
    ("expose_b1", 0x22a679bfc, 0x22a679c78, "x,x",     "x"),
    ("expose_b2", 0x22a679c78, 0x22a679d30, "x,x",     "x"),
    ("expose_b3", 0x22a679d30, 0x22a679dac, "x,x",     "x"),
    ("expose_b4", 0x22a679dac, 0x22a679edc, "x,x",     "x"),
    ("expose_b5", 0x22a679edc, 0x22a67a0cc, "x,x",     "x"),
    ("expose_b6", 0x22a67a0cc, 0x22a67a19c, "x,x",     "x"),
]

DESCS = [
    (0x268a60f00, "bp27_blkdesc_bbox_enum", 0, 64, "v32@?0@\"SBMutableFlexibleWindowingAutoLayoutItem\"8Q16^B24", 0x40),
    (0x268a57a50, "bp27_blkdesc_expose_b0", 0, 56, "v8@?0", 0x0),
    (0x268a60f20, "bp27_blkdesc_expose_b1", 0, 48, "q8@?0", 0x0),
    (0x268a60f48, "bp27_blkdesc_expose_b2", 0, 80, "q8@?0", 0x100),
    (0x268a60f68, "bp27_blkdesc_expose_b3", 0, 56, "q8@?0", 0x0),
    (0x268a60f90, "bp27_blkdesc_expose_b4", 0, 96, "q8@?0", 0x20),
    (0x268a60fb8, "bp27_blkdesc_expose_b5", 0, 88, "q8@?0", 0x120),
    (0x268a60fd8, "bp27_blkdesc_expose_b6", 0, 64, "q8@?0", 0x0),
]

BLOCK_MAP = {s: f"bp27_blk_{name}" for name, s, _, _, _ in BLOCKS}
DESC_MAP = {va: cname for va, cname, _, _, _, _ in DESCS}

KIND_OVERRIDES = {
    "containerBounds": "rect",
    "frame": "rect",
    "compactedFrame": "rect",
    "exposedFrame": "rect",
    "stageArea": "rect",
    "boundingBox": "rect",
    "compactedBoundingBox": "rect",
    "_boundingBoxForSpace:configuration:": "rect",
    "_stageAreaForBoundingBox:configuration:effectiveStripWidth:slideOverItem:": "rect",
    "_effectiveStageAreaForSnappingItem:inSpace:configuration:": "rect",
    "statusBarHeight": "d",
    "dockHeight": "d",
    "dockHeightWithPadding": "d",
    "floatingDockHeightWithTopAndBottomPadding": "d",
    "dockTopMargin": "d",
    "stripWidth": "d",
    "stageStripWidth": "d",
    "screenScale": "d",
    "stageInterItemSpacing": "d",
    "minimumWindowWidth": "d",
    "minimumWindowHeight": "d",
    "minimumOnscreenWindowMargin": "d",
    "switcherPileCompactingFactor": "d",
    "occupiedArea": "d",
    "edgePadding": "d",
    "fullScreenSnapPadding": "d",
    "interItemPadding": "d",
    "multiAppCenterPadding": "d",
    "singleAppCenterPadding": "d",
    "snapDistance": "d",
    "slideOverBorderWidth": "d",
    "minimumSize": "size",
    "preferredSize": "size",
    "size": "size",
    "contentSize": "size",
    "origin": "point",
    "center": "point",
}


def extract_c_array(src: str, prefix: str) -> list:
    m = re.search(rf"static const char \*const {re.escape(prefix)}\[\] = \{{ (.*?) \}};", src)
    if not m:
        return []
    return re.findall(r'"((?:\\.|[^"\\])*)"', m.group(1))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(HERE, "../../WindowManager/Lifted/BP27AutoLayoutLift.gen.c"))
    ap.add_argument("--host", action="store_true")
    args = ap.parse_args()

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    header = "liftest27.h" if args.host else "liftdev27.h"
    parts = [
        "// BP27AutoLayoutLift.gen.c - Auto-generated by tools/a2c27/gen_autolayout.py",
        "// Source: iPadOS 27.3.1 (24C101) SBFlexibleWindowingAutoLayoutController (17/17 methods + 8/8 block closures)",
        "// Zero raw 27.3.1 pointers, zero unlifted instructions. DO NOT EDIT BY HAND.",
        f'#include "{header}"',
        "",
        "typedef struct { unsigned long reserved; unsigned long size; const char *signature; unsigned long layout; } BP27BlockDesc;",
    ]
    for _, cname, rsv, sz, sig, lay in DESCS:
        sig_esc = sig.replace('"', '\\"')
        parts.append(f'static const BP27BlockDesc {cname} = {{ {rsv}UL, {sz}UL, "{sig_esc}", 0x{lay:x}UL }};')
    parts.append("")

    # Emit block closures first so their symbols are in scope for parent methods.
    all_gsym, all_cls, all_ivs, all_sels = set(), set(), set(), set()
    total_ins = 0
    total_unl = 0

    for label, s, e, sig, ret in [(f"bp27_blk_{n}", s, e, sg, r) for n, s, e, sg, r in BLOCKS] + [
        (f"bp27_al_{n}", s, e, sg, r) for n, s, e, sg, r in METHODS
    ]:
        src = a2c27.emit_func("2731", s, e, label, sig.split(","), ret_kind=ret,
                              kind_overrides=KIND_OVERRIDES, host_mode=args.host,
                              block_map=BLOCK_MAP, desc_map=DESC_MAP)
        lines = src.splitlines()
        m = re.search(r"\((\d+) insns, (\d+) unlifted\)", lines[0])
        ni, nu = int(m.group(1)), int(m.group(2))
        total_ins += ni
        total_unl += nu
        body = "\n".join(ln for ln in lines if not ln.startswith(f'#include "{header}"'))
        parts.append(body)
        parts.append("")
        all_gsym.update(extract_c_array(src, f"{label}_gsym"))
        all_cls.update(extract_c_array(src, f"{label}_cls"))
        all_ivs.update(extract_c_array(src, f"{label}_ivs"))
        all_sels.update(extract_c_array(src, f"{label}_sels"))

    parts.append("const char *bp27_autolayout_preflight_all(void) {")
    parts.append("    const char *r;")
    for name, _, _, _, _ in BLOCKS:
        parts.append(f"    if ((r = bp27_blk_{name}_preflight()) != 0) return r;")
    for name, _, _, _, _ in METHODS:
        parts.append(f"    if ((r = bp27_al_{name}_preflight()) != 0) return r;")
    parts.append("    return 0;")
    parts.append("}")
    parts.append("")

    with open(args.out, "w") as f:
        f.write("\n".join(parts))

    verr = a2c27.verify_lifted_c("\n".join(parts), args.out)
    print(f"wrote {args.out}: {len(METHODS)} methods + {len(BLOCKS)} blocks, {total_ins} insns, {total_unl} unlifted, verify_errs={len(verr)}")
    print(f"unique deps: gsym={len(all_gsym)} cls={len(all_cls)} ivs={len(all_ivs)} sels={len(all_sels)}")
    for ve in verr[:10]:
        print("  VERIFY FAIL:", ve)
    if total_unl or verr:
        sys.exit(1)


if __name__ == "__main__":
    main()
