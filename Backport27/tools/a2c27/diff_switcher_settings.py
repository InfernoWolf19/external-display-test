#!/usr/bin/env python3
"""diff_switcher_settings.py - Reusable Unicorn 2.1.4 side-by-side differ for
SBFluidSwitcherAnimationSettings between iPadOS 16.0 (20A8372) and 27.3.1 (24C101).

Executes real ARM64e bytes for userInterfaceIdiom == 1 (iPad), records every
setter call on `self` and child spring objects (returned dynamically by getter
selectors), and prints the exact behavioral diff.
"""
import re, struct, sys
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from emu_lib27 import dump_bytes, read_cstr, read_sel, strip_ptr
import capstone
from unicorn import Uc, UC_ARCH_ARM64, UC_MODE_ARM, UC_HOOK_CODE, UC_HOOK_MEM_UNMAPPED
from unicorn.arm64_const import (
    UC_ARM64_REG_X0, UC_ARM64_REG_X1, UC_ARM64_REG_X2, UC_ARM64_REG_X3,
    UC_ARM64_REG_X16, UC_ARM64_REG_X19, UC_ARM64_REG_X20, UC_ARM64_REG_X21,
    UC_ARM64_REG_SP, UC_ARM64_REG_LR,
    UC_ARM64_REG_D0, UC_ARM64_REG_D1, UC_ARM64_REG_D2, UC_ARM64_REG_D3,
    UC_ARM64_REG_CPACR_EL1,
)

MD = capstone.Cs(capstone.CS_ARCH_ARM64, capstone.CS_MODE_ARM)

SPRING_DOUBLE_SETTERS = {
    "setDampingRatio:", "setResponse:", "setRetargetImpulse:",
    "setTrackingDampingRatio:", "setTrackingResponse:", "setTrackingRetargetImpulse:",
    "setDampingRatioSmoothing:", "setResponseSmoothing:",
    "setInertialProjectionDeceleration:",
}
INT_SETTERS_HINT = {
    "setPerformTwoPhaseFullScreenToPeekTransition:",
    "setApplyScaleOnMainThread:",
    "setAllowDynamicFrameRate:",
    "setFrameRateRange:",
}


def decode_stub_fast(ver: str, target: int) -> str:
    """Fast stub decoder with zero subprocess a2s calls."""
    target = strip_ptr(target)
    try:
        code = dump_bytes(ver, target & ~0xfff, 0x1000)
        off = target & 0xfff
        ins = list(MD.disasm(code[off:off + 24], target))
    except Exception:
        return f"sub_{target:x}"
    if len(ins) >= 2 and ins[0].mnemonic == "adrp" and ins[0].op_str.startswith("x1,"):
        pg = int(ins[0].op_str.split("#")[1], 16)
        if ins[1].mnemonic == "add" and ins[1].op_str.startswith("x1,"):
            o = int(ins[1].op_str.split("#")[-1], 0)
            s = read_cstr(ver, pg + o, 128)
            if s:
                return "sel:" + s
        elif ins[1].mnemonic == "ldr" and ins[1].op_str.startswith("x1,"):
            m = re.search(r"#(0x[0-9a-f]+|\d+)\]", ins[1].op_str)
            ref = pg + (int(m.group(1), 0) if m else 0)
            try:
                s = read_sel(ver, ref)
                if s:
                    return "sel:" + s
            except Exception:
                pass
    # objc_msgSendSuper2 / retain / release / claimAutoreleasedReturnValue patterns are ignored gracefully
    return f"fn_{target:x}"


def read_d(mu, reg):
    return struct.unpack("<d", struct.pack("<Q", mu.reg_read(reg)))[0]


def read_f(mu, reg):
    # In arm64 s0 shares low 32 bits of d0
    return struct.unpack("<f", struct.pack("<I", mu.reg_read(reg) & 0xffffffff))[0]


def run_method(ver: str, start: int, end: int, idiom: int = 1, pad_home: bool = True):
    size = end - start
    code = dump_bytes(ver, start, size)
    # Find all external bl/b targets inside [start, end)
    targets = set()
    for insn in MD.disasm(code, start):
        if insn.mnemonic in ("bl", "b") and insn.op_str.startswith("#"):
            t = int(insn.op_str[1:], 16)
            if not (start <= t < end):
                targets.add(t)
    stub_map = {t: decode_stub_fast(ver, t) for t in targets}

    # Map code region (page-aligned)
    mu = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
    mu.reg_write(UC_ARM64_REG_CPACR_EL1, 3 << 20)
    code_lo = start & ~0xfff
    code_hi = (end + 0xfff) & ~0xfff
    mu.mem_map(code_lo, code_hi - code_lo)
    # Patch PAC/RETAB instructions cleanly
    buf = bytearray(code)
    for i in range(0, len(buf) - 3, 4):
        w = struct.unpack_from("<I", buf, i)[0]
        if w in (0xd503237f, 0xd503233f, 0xd50323bf, 0xd50323ff):  # pacibsp/paciasp/autibsp/autiasp
            struct.pack_into("<I", buf, i, 0xd503201f)  # nop
        elif w in (0xd65f0fff, 0xd65f0bff):  # retab/retaa
            struct.pack_into("<I", buf, i, 0xd65f03c0)  # ret
    mu.mem_write(start, bytes(buf))

    # Map all stub pages and fill with `ret`
    ret_ins = struct.pack("<I", 0xd65f03c0)
    mapped_pages = set((p for p in range(code_lo, code_hi, 0x1000)))
    for t in stub_map:
        pg = t & ~0xfff
        if pg not in mapped_pages:
            mu.mem_map(pg, 0x1000)
            mapped_pages.add(pg)
        mu.mem_write(t, ret_ins)

    # Also pre-map data pages lazily on unmapped reads with dummy nonzero/valid data (for GOT/ivar offsets/const floats)
    def on_unmapped(uc, access, address, size, value, _):
        pg = address & ~0xfff
        if pg not in mapped_pages:
            try:
                raw = dump_bytes(ver, pg, 0x1000)
                uc.mem_map(pg, 0x1000)
                uc.mem_write(pg, raw)
                mapped_pages.add(pg)
                return True
            except Exception:
                uc.mem_map(pg, 0x1000)
                mapped_pages.add(pg)
                return True
        return False

    mu.hook_add(UC_HOOK_MEM_UNMAPPED, on_unmapped)

    # Stack & fake objects
    mu.mem_map(0x70000000, 0x20000)
    mu.reg_write(UC_ARM64_REG_SP, 0x70010000)
    mu.reg_write(UC_ARM64_REG_LR, 0x7001f000)
    mapped_pages.update(range(0x70000000, 0x70020000, 0x1000))

    SELF_OBJ = 0x71000000
    mu.mem_map(SELF_OBJ, 0x10000)
    mapped_pages.update(range(SELF_OBJ, SELF_OBJ + 0x10000, 0x1000))

    obj_names = {SELF_OBJ: "self"}
    name_to_obj = {}
    next_obj = [0x71000100]
    records = {}  # (obj_name, sel) -> val

    def get_child(name):
        if name not in name_to_obj:
            ptr = next_obj[0]
            next_obj[0] += 0x10
            name_to_obj[name] = ptr
            obj_names[ptr] = name
        return name_to_obj[name]

    def on_code(uc, addr, sz, _):
        name = stub_map.get(addr)
        if not name:
            return
        if name.startswith("fn_"):
            # Best-effort handling of objc_retain_xN / release / claim
            # Check x0/x2/x19-x22 isn't needed if it's a tail/helper; default keep x0
            return
        sel = name[4:]
        x0 = uc.reg_read(UC_ARM64_REG_X0)
        x2 = uc.reg_read(UC_ARM64_REG_X2)
        oname = obj_names.get(x0, f"obj_{x0:x}")

        if sel == "currentDevice":
            uc.reg_write(UC_ARM64_REG_X0, get_child("UIDevice"))
        elif sel == "userInterfaceIdiom":
            uc.reg_write(UC_ARM64_REG_X0, idiom)
        elif sel == "sbf_homeGrabberDisplayConfiguration":
            uc.reg_write(UC_ARM64_REG_X0, 1 if pad_home else 0)
        elif sel == "sbf_screenType":
            uc.reg_write(UC_ARM64_REG_X0, 0)
        elif sel in ("setDefaultCriticallyDampedValues", "setDefaultValues", "setDefaultValuesWithOptions:"):
            records[(oname, sel)] = True
        elif sel.startswith("set") and sel.endswith(":"):
            prop = sel[3:-1]
            # Decide if double vs int vs struct
            if sel in SPRING_DOUBLE_SETTERS or (oname != "self" and sel.startswith("set")):
                val = read_d(uc, UC_ARM64_REG_D0)
                if abs(val) > 1e-12 or x2 == 0:
                    records[(oname, sel)] = round(val, 6)
                else:
                    records[(oname, sel)] = x2
            elif sel in INT_SETTERS_HINT:
                records[(oname, sel)] = x2
            else:
                d0 = read_d(uc, UC_ARM64_REG_D0)
                d1 = read_d(uc, UC_ARM64_REG_D1)
                d2 = read_d(uc, UC_ARM64_REG_D2)
                if "FrameRateRange" in sel:
                    s0 = read_f(uc, UC_ARM64_REG_D0)
                    s1 = read_f(uc, UC_ARM64_REG_D1)
                    s2 = read_f(uc, UC_ARM64_REG_D2)
                    records[(oname, sel)] = (round(s0, 3), round(s1, 3), round(s2, 3))
                elif d0 != 0.0 and x2 == 0:
                    records[(oname, sel)] = round(d0, 6)
                elif d0 != 0.0 and abs(d0) < 1e6 and d0 == d0:
                    records[(oname, sel)] = (round(d0, 6), f"x2={x2}")
                else:
                    records[(oname, sel)] = x2
        else:
            # Getter -> return child spring/settings object named after selector
            uc.reg_write(UC_ARM64_REG_X0, get_child(sel))

    mu.hook_add(UC_HOOK_CODE, on_code)
    mu.reg_write(UC_ARM64_REG_X0, SELF_OBJ)
    try:
        mu.emu_start(start, 0x7001f000, count=20000)
    except Exception as e:
        print(f"  [warn] {ver}@0x{start:x} stopped: {e}")
    return records


def compare(title, a160, e160, a2731, e2731):
    print(f"\n==================== {title} ====================")
    r160 = run_method("160", a160, e160)
    r27 = run_method("2731", a2731, e2731)
    keys = sorted(set(r160.keys()) | set(r27.keys()))
    diffs = 0
    for k in keys:
        v1 = r160.get(k, "<absent>")
        v2 = r27.get(k, "<absent>")
        if v1 != v2:
            diffs += 1
            print(f"  DIFF {k[0]}.{k[1]}:  16.0={v1}  |  27.3.1={v2}")
    print(f"  -- total keys={len(keys)}, diffs={diffs}")


if __name__ == "__main__":
    compare("_setTopAffordanceTransitionDefaultValues", 0x1c5f104c8, 0x1c5f10634, 0x22a44dac8, 0x22a44dc34)
    compare("_setEntityPresentationDefaultValues",     0x1c5f10634, 0x1c5f10674, 0x22a44dc34, 0x22a44dc74)
    compare("_setKeyboardShortcutDefaultValues",       0x1c5f10674, 0x1c5f106fc, 0x22a44dc74, 0x22a44dcfc)
    compare("setDefaultValues",                        0x1c5f0f074, 0x1c5f104c8, 0x22a44bfd4, 0x22a44dac8)
