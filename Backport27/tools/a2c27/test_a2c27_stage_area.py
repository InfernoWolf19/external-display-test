#!/usr/bin/env python3
"""test_a2c27_stage_area.py - End-to-end bit-exact proof of a2c27.py!

1. Lifts 27.3.1 SBFlexibleWindowingAutoLayoutController _stageAreaForBoundingBox:
   (0x22a677e90..0x22a677ff8) straight into C via a2c27.py --host.
2. Asserts 0 UNLIFTED instructions.
3. Compiles lifted C with clang + liftest27.h into a macOS dylib.
4. Compares lifted C bit-for-bit against proof_stage_area.emu_stage_area (Unicorn 2.1.4
   running the real 27.3.1 ARM64e bytes) across 120 inputs (incl. prefersStripHidden).
"""
import ctypes
import os
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import a2c27
import proof_stage_area as psa


class Lift27Rect(ctypes.Structure):
    _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double), ("w", ctypes.c_double), ("h", ctypes.c_double)]


CB_TYPE = ctypes.CFUNCTYPE(None, ctypes.c_int, ctypes.c_char_p, ctypes.POINTER(ctypes.c_uint64), ctypes.POINTER(ctypes.c_uint64 * 2))
IV_TYPE = ctypes.CFUNCTYPE(ctypes.c_long, ctypes.c_char_p)


def f64_to_u64(v: float) -> int:
    return struct.unpack("<Q", struct.pack("<d", float(v)))[0]


def main():
    c_src = a2c27.emit_func(
        "2731", psa.BASE, psa.BASE + psa.SIZE, "lifted_stage_area",
        ["x", "x", "x", "x", "d", "d", "d", "d", "d"],
        ret_kind="rect",
        kind_overrides={
            "windowingConfiguration": "x",
            "containerBounds": "rect",
            "statusBarHeight": "d",
            "floatingDockHeightWithTopAndBottomPadding": "d",
            "_isDockVisibleForBoundingBox:configuration:slideOverItem:": "x",
            "_isStripVisibleForBoundingBox:configuration:effectiveStripWidth:slideOverItem:": "x",
            "prefersStripHidden": "x",
        },
        host_mode=True,
    )
    unlifted = [ln for ln in c_src.splitlines() if "UNLIFTED" in ln]
    print(f"a2c27 emitted {len(c_src.splitlines())} lines, {len(unlifted)} unlifted instructions")
    if unlifted:
        for u in unlifted:
            print(" ", u)
        sys.exit(1)

    c_path = "/tmp/bp27_a2c_stage_area.c"
    so_path = "/tmp/bp27_a2c_stage_area.dylib"
    with open(c_path, "w") as f:
        f.write(c_src + "\n")
    subprocess.run(["clang", "-shared", "-fPIC", "-O1", "-I" + HERE, c_path, "-o", so_path], check=True)

    lib = ctypes.CDLL(so_path)
    lib.lifted_stage_area.argtypes = [ctypes.c_uint64] * 4 + [ctypes.c_double] * 5
    lib.lifted_stage_area.restype = Lift27Rect

    state = {}

    def cb(is_msg, name_b, xp, vrp):
        nm = (name_b or b"").decode("utf-8", "replace")
        if nm == "windowingConfiguration":
            xp[0] = 0xCAFE0001
        elif nm == "containerBounds":
            for i, v in enumerate((0.0, 0.0, state["cw"], state["ch"])):
                vrp[i][0] = f64_to_u64(v)
        elif nm == "statusBarHeight":
            vrp[0][0] = f64_to_u64(state["sb_h"])
        elif nm == "floatingDockHeightWithTopAndBottomPadding":
            vrp[0][0] = f64_to_u64(state["dock_h"])
        elif nm.startswith("_isDockVisible"):
            xp[0] = 1 if state["dock_vis"] else 0
        elif nm.startswith("_isStripVisible"):
            xp[0] = 1 if state["strip_vis"] else 0
        elif nm == "prefersStripHidden":
            xp[0] = 1 if state["prefers_hidden"] else 0
        else:
            raise AssertionError(f"unexpected call in lifted code: is_msg={is_msg} name={nm!r}")

    cb_ref = CB_TYPE(cb)
    iv_ref = IV_TYPE(lambda _: 0)
    lib.lift27_set(cb_ref, iv_ref)

    boxes = [
        (0.0, 0.0, 1194.0, 834.0),
        (10.0, 24.0, 900.0, 700.0),
        (120.0, 60.0, 800.0, 600.0),
        (0.0, 11.9, 1000.0, 750.0),
        (0.0, 12.1, 1000.0, 750.0),
    ]
    total = 0
    mismatches = 0
    for box in boxes:
        for dock_vis in (False, True):
            for strip_vis in (False, True):
                for prefers_hidden in (False, True):
                    for strip_w in (0.0, 136.0, 160.0):
                        cw, ch, sb_h, dock_h = 1194.0, 834.0, 24.0, 98.0
                        state.update(cw=cw, ch=ch, sb_h=sb_h, dock_h=dock_h,
                                     dock_vis=dock_vis, strip_vis=strip_vis,
                                     prefers_hidden=prefers_hidden)
                        u_res = psa.emu_stage_area(box, cw, ch, strip_w, sb_h, dock_h,
                                                   strip_vis, dock_vis, prefers_hidden)
                        c_r = lib.lifted_stage_area(0x1000, 0x2000, 0x3000, 0,
                                                    box[0], box[1], box[2], box[3], strip_w)
                        c_res = (c_r.x, c_r.y, c_r.w, c_r.h)
                        total += 1
                        if any(f64_to_u64(a) != f64_to_u64(b) for a, b in zip(u_res, c_res)):
                            mismatches += 1
                            if mismatches <= 5:
                                print(f"MISMATCH box={box} dv={dock_vis} sv={strip_vis} ph={prefers_hidden} sw={strip_w}: uc={u_res} c={c_res}")
    print(f"a2c27 self-test (_stageAreaForBoundingBox:): {total - mismatches}/{total} BIT-EXACT")
    sys.exit(0 if mismatches == 0 else 1)


if __name__ == "__main__":
    main()
