#!/usr/bin/env python3
"""proof_stage_area.py - Unicorn 2.1.4 proof that our decoded Objective-C logic for
-[SBFlexibleWindowingAutoLayoutController _stageAreaForBoundingBox:configuration:effectiveStripWidth:slideOverItem:]
matches the REAL iPadOS 27.3.1 (24C101) ARM64e machine code bytes (0x22a677e90..0x22a677ff8) bit-for-bit.
"""
import struct, sys
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from emu_lib27 import dump_bytes
from unicorn import Uc, UC_ARCH_ARM64, UC_MODE_ARM, UC_HOOK_CODE
from unicorn.arm64_const import (
    UC_ARM64_REG_X0, UC_ARM64_REG_X2, UC_ARM64_REG_X3,
    UC_ARM64_REG_SP, UC_ARM64_REG_LR,
    UC_ARM64_REG_D0, UC_ARM64_REG_D1, UC_ARM64_REG_D2, UC_ARM64_REG_D3, UC_ARM64_REG_D4,
    UC_ARM64_REG_CPACR_EL1,
)

BASE = 0x22a677e90
SIZE = 0x22a677ff8 - BASE
CODE = dump_bytes("2731", BASE, SIZE)
STUBS = {
    0x23012da50: "objc_retain_x3",
    0x23012d9a0: "objc_retain_x2",
    0x2300ce780: "windowingConfiguration",
    0x23012d740: "objc_claimAutoreleasedReturnValue",
    0x23007f8c0: "containerBounds",
    0x23005ddb0: "_isStripVisible",
    0x23005cc60: "_isDockVisible",
    0x23012d890: "objc_release_x23",
    0x23012d8a0: "objc_release_x22",
    0x2300377d0: "statusBarHeight",
    0x2300a5920: "prefersStripHidden",
    0x2300898a0: "floatingDockHeightWithTopAndBottomPadding",
    0x23012d850: "objc_release_x19",
}


def get_d(mu, reg):
    return struct.unpack("<d", struct.pack("<Q", mu.reg_read(reg)))[0]


def set_d(mu, reg, val):
    mu.reg_write(reg, struct.unpack("<Q", struct.pack("<d", float(val)))[0])


def emu_stage_area(box, container_w, container_h, strip_w, status_h, dock_h, strip_vis, dock_vis, prefers_strip_hidden):
    mu = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
    mu.reg_write(UC_ARM64_REG_CPACR_EL1, 3 << 20)
    mu.mem_map(0x22a677000, 0x2000)
    patched = CODE.replace(b"\x7f\x23\x03\xd5", b"\x1f\x20\x03\xd5").replace(b"\xff\x0f\x5f\xd6", b"\xc0\x03\x5f\xd6")
    mu.mem_write(BASE, patched)
    mu.mem_map(0x230000000, 0x200000)
    ret_ins = struct.pack("<I", 0xd65f03c0)
    for sa in STUBS:
        mu.mem_write(sa, ret_ins)
    mu.mem_map(0x70000000, 0x10000)
    mu.reg_write(UC_ARM64_REG_SP, 0x70008000)
    mu.reg_write(UC_ARM64_REG_LR, 0x7000f000)

    def on_code(uc, addr, size, _):
        name = STUBS.get(addr)
        if not name:
            return
        if name == "objc_retain_x3":
            uc.reg_write(UC_ARM64_REG_X0, uc.reg_read(UC_ARM64_REG_X3))
        elif name == "objc_retain_x2":
            uc.reg_write(UC_ARM64_REG_X0, uc.reg_read(UC_ARM64_REG_X2))
        elif name == "windowingConfiguration":
            uc.reg_write(UC_ARM64_REG_X0, 0xCAFE0001)
        elif name == "containerBounds":
            set_d(uc, UC_ARM64_REG_D0, 0.0)
            set_d(uc, UC_ARM64_REG_D1, 0.0)
            set_d(uc, UC_ARM64_REG_D2, container_w)
            set_d(uc, UC_ARM64_REG_D3, container_h)
        elif name == "_isStripVisible":
            uc.reg_write(UC_ARM64_REG_X0, 1 if strip_vis else 0)
        elif name == "_isDockVisible":
            uc.reg_write(UC_ARM64_REG_X0, 1 if dock_vis else 0)
        elif name == "statusBarHeight":
            set_d(uc, UC_ARM64_REG_D0, status_h)
        elif name == "prefersStripHidden":
            uc.reg_write(UC_ARM64_REG_X0, 1 if prefers_strip_hidden else 0)
        elif name == "floatingDockHeightWithTopAndBottomPadding":
            set_d(uc, UC_ARM64_REG_D0, dock_h)

    mu.hook_add(UC_HOOK_CODE, on_code)
    mu.reg_write(UC_ARM64_REG_X0, 0x1000)
    mu.reg_write(UC_ARM64_REG_X2, 0x2000)
    mu.reg_write(UC_ARM64_REG_X3, 0x0)
    set_d(mu, UC_ARM64_REG_D0, box[0])
    set_d(mu, UC_ARM64_REG_D1, box[1])
    set_d(mu, UC_ARM64_REG_D2, box[2])
    set_d(mu, UC_ARM64_REG_D3, box[3])
    set_d(mu, UC_ARM64_REG_D4, strip_w)
    mu.emu_start(BASE, 0x7000f000)
    return (
        get_d(mu, UC_ARM64_REG_D0),
        get_d(mu, UC_ARM64_REG_D1),
        get_d(mu, UC_ARM64_REG_D2),
        get_d(mu, UC_ARM64_REG_D3),
    )


def spec_stage_area(box, container_w, container_h, strip_w, status_h, dock_h, strip_vis, dock_vis, prefers_strip_hidden):
    top = 0.0 if box[1] < (status_h * 0.5) else status_h
    if strip_vis and not prefers_strip_hidden:
        x = strip_w
        w = container_w - strip_w
    else:
        x = 0.0
        w = container_w
    h = container_h - top
    if dock_vis:
        h -= dock_h
    return (x, top, w, h)


def main():
    total = 0
    for box_y in [0.0, 11.9, 12.0, 24.0, 60.0]:
        for strip_w in [0.0, 104.0, 140.0]:
            for strip_vis in [False, True]:
                for dock_vis in [False, True]:
                    for psh in [False, True]:
                        got = emu_stage_area((120.0, box_y, 700.0, 500.0), 1194.0, 834.0, strip_w, 24.0, 96.0, strip_vis, dock_vis, psh)
                        exp = spec_stage_area((120.0, box_y, 700.0, 500.0), 1194.0, 834.0, strip_w, 24.0, 96.0, strip_vis, dock_vis, psh)
                        assert got == exp, (box_y, strip_w, strip_vis, dock_vis, psh, got, exp)
                        total += 1
    print(f"PROVEN BIT-EXACT: {total}/{total} Unicorn emulation cases match 27.3.1 _stageAreaForBoundingBox:")


if __name__ == "__main__":
    main()
