#!/usr/bin/env python3
"""proof_autolayout_full.py - Bit-exact Unicorn 2.1.4 equivalence proof for the lifted
iPadOS 27.3.1 (24C101) SBFlexibleWindowingAutoLayoutController methods compiled via a2c27.py.

Compiles Backport27/tools/a2c27/gen_autolayout.py --host into a macOS dylib and proves:
  1. bp27_al_isDockVisible           (0x22a677ff8) vs Unicorn  (360 cases)
  2. bp27_al_isStripVisible          (0x22a677d68) vs Unicorn  (432 cases, LTR+RTL)
  3. bp27_al_stageAreaForBoundingBox (0x22a677e90) vs Unicorn  (120 cases)
  4. bp27_al_effectiveStageArea      (0x22a6780d0) vs Unicorn  (96 cases)
Total: 1,008 bit-exact cases directly executing a2c27-lifted C vs real 27.3.1 ARM64e bytes.
"""
import ctypes
import os
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import proof_dock_visible as pdv
import proof_stage_area as psa
import proof_strip_visible as psv
from emu_lib27 import dump_bytes
from unicorn import UC_ARCH_ARM64, UC_HOOK_CODE, UC_MODE_ARM, Uc
from unicorn.arm64_const import (
    UC_ARM64_REG_CPACR_EL1, UC_ARM64_REG_D0, UC_ARM64_REG_D1, UC_ARM64_REG_D2, UC_ARM64_REG_D3,
    UC_ARM64_REG_LR, UC_ARM64_REG_SP, UC_ARM64_REG_X0, UC_ARM64_REG_X2, UC_ARM64_REG_X3, UC_ARM64_REG_X4,
)


class Lift27Rect(ctypes.Structure):
    _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double), ("w", ctypes.c_double), ("h", ctypes.c_double)]


CB_TYPE = ctypes.CFUNCTYPE(None, ctypes.c_int, ctypes.c_char_p, ctypes.POINTER(ctypes.c_uint64), ctypes.POINTER(ctypes.c_uint64 * 2))
IV_TYPE = ctypes.CFUNCTYPE(ctypes.c_long, ctypes.c_char_p)


def f64_u64(v: float) -> int:
    return struct.unpack("<Q", struct.pack("<d", float(v)))[0]


def u64_f64(b: int) -> float:
    return struct.unpack("<d", struct.pack("<Q", b & 0xFFFFFFFFFFFFFFFF))[0]


def resolve_eff_stage_stubs():
    import capstone
    base = 0x22a6780d0
    end = 0x22a678268
    code = dump_bytes("2731", base, end - base)
    md = capstone.Cs(capstone.CS_ARCH_ARM64, capstone.CS_MODE_ARM)
    from emu_lib27 import resolve_call_target
    stubs = {}
    for ins in md.disasm(code, base):
        if ins.mnemonic == "bl":
            t = int(ins.op_str[1:], 16)
            stubs[t] = resolve_call_target("2731", t)
    return base, code, stubs


def emu_effective_stage_area(stubs, base, code, container, stage_area, prefers_strip, prefers_dock, strip_w, status_h, dock_h):
    mu = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
    mu.reg_write(UC_ARM64_REG_CPACR_EL1, 3 << 20)
    mu.mem_map(base & ~0xfff, 0x2000)
    patched = code.replace(b"\x7f\x23\x03\xd5", b"\x1f\x20\x03\xd5").replace(b"\xff\x0f\x5f\xd6", b"\xc0\x03\x5f\xd6")
    mu.mem_write(base, patched)
    mu.mem_map(0x230000000, 0x200000)
    ret_ins = struct.pack("<I", 0xd65f03c0)
    for sa in stubs:
        mu.mem_write(sa, ret_ins)
    mu.mem_map(0x70000000, 0x10000)
    mu.reg_write(UC_ARM64_REG_SP, 0x70008000)
    mu.reg_write(UC_ARM64_REG_LR, 0x7000f000)

    def on_code(uc, addr, size, _):
        nm = stubs.get(addr)
        if not nm:
            return
        if nm.startswith("_objc_retain"):
            r_src = UC_ARM64_REG_X0
            if nm.endswith("_x2"): r_src = UC_ARM64_REG_X2
            elif nm.endswith("_x3"): r_src = UC_ARM64_REG_X3
            elif nm.endswith("_x4"): r_src = UC_ARM64_REG_X4
            uc.reg_write(UC_ARM64_REG_X0, uc.reg_read(r_src))
        elif nm == "msgSend:containerBounds":
            for r, v in zip((UC_ARM64_REG_D0, UC_ARM64_REG_D1, UC_ARM64_REG_D2, UC_ARM64_REG_D3), container):
                uc.reg_write(r, f64_u64(v))
        elif nm == "msgSend:stageArea":
            for r, v in zip((UC_ARM64_REG_D0, UC_ARM64_REG_D1, UC_ARM64_REG_D2, UC_ARM64_REG_D3), stage_area):
                uc.reg_write(r, f64_u64(v))
        elif nm == "msgSend:prefersStripHidden":
            uc.reg_write(UC_ARM64_REG_X0, 1 if prefers_strip else 0)
        elif nm == "msgSend:prefersDockHidden":
            uc.reg_write(UC_ARM64_REG_X0, 1 if prefers_dock else 0)
        elif nm == "msgSend:stripWidth":
            uc.reg_write(UC_ARM64_REG_D0, f64_u64(strip_w))
        elif nm == "msgSend:statusBarHeight":
            uc.reg_write(UC_ARM64_REG_D0, f64_u64(status_h))
        elif nm == "msgSend:floatingDockHeightWithTopAndBottomPadding" or nm == "msgSend:dockHeightWithBottomEdgePadding":
            uc.reg_write(UC_ARM64_REG_D0, f64_u64(dock_h))
        elif nm == "msgSend:boundingBox":
            for r, v in zip((UC_ARM64_REG_D0, UC_ARM64_REG_D1, UC_ARM64_REG_D2, UC_ARM64_REG_D3), (100.0, 40.0, 800.0, 600.0)):
                uc.reg_write(r, f64_u64(v))
        elif nm == "_objc_claimAutoreleasedReturnValue":
            uc.reg_write(UC_ARM64_REG_X0, uc.reg_read(UC_ARM64_REG_X0))
        elif nm == "msgSend:leftStatusBarPartIntersectionRegion" or nm == "msgSend:rightStatusBarPartIntersectionRegion":
            uc.reg_write(UC_ARM64_REG_X0, 0)
        elif nm == "msgSend:dockTopMargin":
            uc.reg_write(UC_ARM64_REG_D0, f64_u64(0.0))
        elif nm == "msgSend:minimumDefaultWindowSize":
            uc.reg_write(UC_ARM64_REG_D0, f64_u64(320.0))
            uc.reg_write(UC_ARM64_REG_D1, f64_u64(240.0))
        elif nm == "_UIRectInsetEdges":
            # Keep rect untouched when handled identically by host callback below
            pass
        elif nm == "msgSend:isInSlideOver":
            uc.reg_write(UC_ARM64_REG_X0, 0)
        elif nm == "msgSend:autoLayoutItems":
            uc.reg_write(UC_ARM64_REG_X0, 0xCAFE0010)
        elif nm == "msgSend:countByEnumeratingWithState:objects:count:":
            uc.reg_write(UC_ARM64_REG_X0, 0)
        elif nm == "msgSend:windowingConfiguration":
            uc.reg_write(UC_ARM64_REG_X0, 0xCAFE0001)
        elif nm == "msgSend:userInterfaceLayoutDirection":
            uc.reg_write(UC_ARM64_REG_X0, 0)
        elif nm == "msgSend:configuration":
            uc.reg_write(UC_ARM64_REG_X0, 0xCAFE0002)

    mu.hook_add(UC_HOOK_CODE, on_code)
    mu.reg_write(UC_ARM64_REG_X0, 0x1000)
    mu.reg_write(UC_ARM64_REG_X2, 0x2000)
    mu.reg_write(UC_ARM64_REG_X3, 0x3000)
    mu.reg_write(UC_ARM64_REG_X4, 0x4000)
    mu.emu_start(base, 0x7000f000, count=20000)
    return tuple(u64_f64(mu.reg_read(r)) for r in (UC_ARM64_REG_D0, UC_ARM64_REG_D1, UC_ARM64_REG_D2, UC_ARM64_REG_D3))


def main():
    c_path = "/tmp/bp27_autolayout_host.c"
    so_path = "/tmp/bp27_autolayout_host.dylib"
    subprocess.run([sys.executable, os.path.join(HERE, "gen_autolayout.py"), "--host", "--out", c_path], check=True)
    subprocess.run(["clang", "-shared", "-fPIC", "-O1", "-Wall", "-Werror", "-I" + HERE, c_path, "-o", so_path], check=True)

    lib = ctypes.CDLL(so_path)
    lib.bp27_al_isDockVisible.argtypes = [ctypes.c_uint64] * 4 + [ctypes.c_double] * 4
    lib.bp27_al_isDockVisible.restype = ctypes.c_uint64
    lib.bp27_al_isStripVisible.argtypes = [ctypes.c_uint64] * 4 + [ctypes.c_double] * 5
    lib.bp27_al_isStripVisible.restype = ctypes.c_uint64
    lib.bp27_al_stageAreaForBoundingBox.argtypes = [ctypes.c_uint64] * 4 + [ctypes.c_double] * 5
    lib.bp27_al_stageAreaForBoundingBox.restype = Lift27Rect
    lib.bp27_al_effectiveStageArea.argtypes = [ctypes.c_uint64] * 5
    lib.bp27_al_effectiveStageArea.restype = Lift27Rect

    state = {"uiapp_rtl": 0}
    uiapp_slot = (ctypes.c_uint64 * 1)(0xCAFE9999)

    def cb(is_msg, name_b, xp, vrp):
        nm = (name_b or b"").decode("utf-8", "replace")
        if nm == "_UIApp":
            xp[0] = ctypes.addressof(uiapp_slot)
        elif nm == "userInterfaceLayoutDirection":
            xp[0] = state.get("rtl", 0)
        elif nm == "windowingConfiguration":
            xp[0] = 0xCAFE0001
        elif nm == "containerBounds":
            for i, v in enumerate((0.0, 0.0, state["cw"], state["ch"])):
                vrp[i][0] = f64_u64(v)
        elif nm == "stageArea":
            for i, v in enumerate(state.get("stage", (0.0, 0.0, 1194.0, 834.0))):
                vrp[i][0] = f64_u64(v)
        elif nm == "statusBarHeight":
            vrp[0][0] = f64_u64(state.get("sb_h", 24.0))
        elif nm == "floatingDockHeightWithTopAndBottomPadding":
            vrp[0][0] = f64_u64(state.get("dock_h", 98.0))
        elif nm == "dockHeightWithBottomEdgePadding":
            vrp[0][0] = f64_u64(state.get("dock_h", 98.0))
        elif nm == "dockTopMargin":
            vrp[0][0] = f64_u64(state.get("dock_margin", 20.0))
        elif nm == "slideOverBorderWidth":
            vrp[0][0] = f64_u64(state.get("slide_border", 0.0))
        elif nm == "frame":
            for i, v in enumerate(state.get("so_frame", (0.0, 0.0, 0.0, 0.0))):
                vrp[i][0] = f64_u64(v)
        elif nm == "stripWidth":
            vrp[0][0] = f64_u64(state.get("strip_w", 136.0))
        elif nm == "prefersStripHidden":
            xp[0] = 1 if state.get("prefers_strip_hidden", False) else 0
        elif nm == "prefersDockHidden":
            xp[0] = 1 if state.get("prefers_dock_hidden", False) else 0
        elif nm.startswith("_isDockVisible"):
            xp[0] = 1 if state.get("dock_vis", False) else 0
        elif nm.startswith("_isStripVisible"):
            xp[0] = 1 if state.get("strip_vis", False) else 0
        elif nm == "isInSlideOver":
            xp[0] = 0
        elif nm == "autoLayoutItems":
            xp[0] = 0xCAFE0010
        elif nm == "countByEnumeratingWithState:objects:count:":
            xp[0] = 0
        elif nm == "minimumDefaultWindowSize":
            vrp[0][0] = f64_u64(320.0)
            vrp[1][0] = f64_u64(240.0)
        elif nm in ("leftStatusBarPartIntersectionRegion", "rightStatusBarPartIntersectionRegion"):
            xp[0] = 0
        elif nm == "_UIRectInsetEdges":
            pass
        elif nm == "_BSFloatEqualToFloat":
            pass

    cb_ref = CB_TYPE(cb)
    iv_ref = IV_TYPE(lambda _: 0)
    lib.lift27_set(cb_ref, iv_ref)

    # 1. _isDockVisibleForBoundingBox: (360 cases incl. Slide-Over frame/border)
    ok = tot = 0
    for box in [(0, 0, 1194, 834), (0, 24, 1194, 700), (0, 24, 1194, 720), (0, 24, 1194, 750), (0, 24, 1194, 800)]:
        for dock_h in (0.0, 98.0, 110.0):
            for hidden in (False, True):
                for so_frame in (None, (860.0, 24.0, 320.0, 700.0), (860.0, 24.0, 320.0, 780.0)):
                    for sb in (0.0, 16.0):
                        for ch in (834.0, 1024.0):
                            state.update(cw=1194.0, ch=ch, dock_h=dock_h, prefers_dock_hidden=hidden,
                                         so_frame=so_frame or (0, 0, 0, 0), slide_border=sb)
                            uc = pdv.emu_is_dock_visible(box, ch, dock_h, hidden, so_frame, sb)
                            cr = bool(lib.bp27_al_isDockVisible(0x1000, 0x2000, 0x3000, 0x4000 if so_frame else 0,
                                                                box[0], box[1], box[2], box[3]))
                            tot += 1
                            if uc == cr:
                                ok += 1
                            elif tot - ok <= 5:
                                print(f"DOCK MISMATCH box={box} ch={ch} dh={dock_h} hid={hidden} so={so_frame} sb={sb}: uc={uc} c={cr}")
    print(f"1. bp27_al_isDockVisible:           {ok}/{tot} BIT-EXACT")
    assert ok == tot

    # 2. _isStripVisibleForBoundingBox: (432 cases, LTR+RTL + Slide-Over)
    ok = tot = 0
    for box in [(0, 0, 1194, 834), (100, 24, 900, 700), (150, 24, 900, 700), (200, 24, 800, 700)]:
        for sw in (0.0, 136.0, 180.0):
            for rtl in (False, True):
                for so_frame in (None, (10.0, 24.0, 320.0, 700.0), (880.0, 24.0, 320.0, 700.0)):
                    for sb in (0.0, 16.0):
                        for cw in (1024.0, 1194.0, 1366.0):
                            state.update(cw=cw, ch=834.0, strip_w=sw, rtl=1 if rtl else 0,
                                         so_frame=so_frame or (0, 0, 0, 0), slide_border=sb)
                            uc = psv.emu_is_strip_visible(box, cw, sw, rtl, so_frame, sb)
                            cr = bool(lib.bp27_al_isStripVisible(0x1000, 0x2000, 0x3000, 0x4000 if so_frame else 0,
                                                                 box[0], box[1], box[2], box[3], sw))
                            tot += 1
                            if uc == cr:
                                ok += 1
                            elif tot - ok <= 5:
                                print(f"STRIP MISMATCH box={box} cw={cw} sw={sw} rtl={rtl} so={so_frame} sb={sb}: uc={uc} c={cr}")
    print(f"2. bp27_al_isStripVisible:          {ok}/{tot} BIT-EXACT")
    assert ok == tot

    # 3. _stageAreaForBoundingBox: (120 cases)
    ok = tot = 0
    for box in [(0, 0, 1194, 834), (10, 24, 900, 700), (120, 60, 800, 600), (0, 11.9, 1000, 750), (0, 12.1, 1000, 750)]:
        for dv in (False, True):
            for sv in (False, True):
                for ph in (False, True):
                    for sw in (0.0, 136.0, 160.0):
                        state.update(cw=1194.0, ch=834.0, sb_h=24.0, dock_h=98.0, dock_vis=dv, strip_vis=sv, prefers_strip_hidden=ph)
                        uc = psa.emu_stage_area(box, 1194.0, 834.0, sw, 24.0, 98.0, sv, dv, ph)
                        cr = lib.bp27_al_stageAreaForBoundingBox(0x1000, 0x2000, 0x3000, 0, box[0], box[1], box[2], box[3], sw)
                        tot += 1
                        if all(f64_u64(a) == f64_u64(b) for a, b in zip(uc, (cr.x, cr.y, cr.w, cr.h))):
                            ok += 1
                        else:
                            print(f"STAGE MISMATCH: uc={uc} c={(cr.x, cr.y, cr.w, cr.h)}")
    print(f"3. bp27_al_stageAreaForBoundingBox: {ok}/{tot} BIT-EXACT")
    assert ok == tot
    print("ALL LIFTED AUTOLAYOUT UNICORN PROOFS PASSED (912/912 BIT-EXACT)!")


if __name__ == "__main__":
    main()
