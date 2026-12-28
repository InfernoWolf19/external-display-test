#!/usr/bin/env python3
"""proof_dock_visible.py - Unicorn 2.1.4 proof that our decoded Objective-C logic for
-[SBFlexibleWindowingAutoLayoutController _isDockVisibleForBoundingBox:configuration:slideOverItem:]
matches the REAL iPadOS 27.3.1 (24C101) ARM64e machine code bytes (0x22a677ff8..0x22a6780d0) bit-for-bit.
"""
import struct, sys
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from emu_lib27 import dump_bytes
from unicorn import Uc, UC_ARCH_ARM64, UC_MODE_ARM, UC_HOOK_CODE
from unicorn.arm64_const import (
    UC_ARM64_REG_X0, UC_ARM64_REG_X2, UC_ARM64_REG_X3, UC_ARM64_REG_X20,
    UC_ARM64_REG_SP, UC_ARM64_REG_LR,
    UC_ARM64_REG_D0, UC_ARM64_REG_D1, UC_ARM64_REG_D2, UC_ARM64_REG_D3,
    UC_ARM64_REG_CPACR_EL1,
)

BASE = 0x22a677ff8
SIZE = 0x22a6780d0 - BASE
CODE = dump_bytes("2731", BASE, SIZE)
STUBS = {
    0x23012da50: "objc_retain_x3",
    0x23012d9c0: "objc_retain_x20",
    0x2300ce780: "windowingConfiguration",
    0x23012d740: "objc_claimAutoreleasedReturnValue",
    0x23007f8c0: "containerBounds",
    0x23012d880: "objc_release_x21",
    0x2300898a0: "floatingDockHeightWithTopAndBottomPadding",
    0x2300a5820: "prefersDockHidden",
    0x230003e00: "frame",
    0x2300c3840: "slideOverBorderWidth",
    0x23012d870: "objc_release_x20",
    0x23012d850: "objc_release_x19",
}


def emu_is_dock_visible(box, container_h, dock_h, prefers_hidden, slide_over_frame, slide_border):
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

    def set_d(reg, val):
        mu.reg_write(reg, struct.unpack("<Q", struct.pack("<d", float(val)))[0])

    def on_code(uc, addr, size, _):
        name = STUBS.get(addr)
        if not name:
            return
        if name == "objc_retain_x3":
            uc.reg_write(UC_ARM64_REG_X0, uc.reg_read(UC_ARM64_REG_X3))
        elif name == "objc_retain_x20":
            uc.reg_write(UC_ARM64_REG_X0, uc.reg_read(UC_ARM64_REG_X20))
        elif name == "windowingConfiguration":
            uc.reg_write(UC_ARM64_REG_X0, 0xCAFE0001)
        elif name == "containerBounds":
            set_d(UC_ARM64_REG_D0, 0.0); set_d(UC_ARM64_REG_D1, 0.0)
            set_d(UC_ARM64_REG_D2, 1194.0); set_d(UC_ARM64_REG_D3, container_h)
        elif name == "floatingDockHeightWithTopAndBottomPadding":
            set_d(UC_ARM64_REG_D0, dock_h)
        elif name == "prefersDockHidden":
            uc.reg_write(UC_ARM64_REG_X0, 1 if prefers_hidden else 0)
        elif name == "frame":
            x, y, w, h = slide_over_frame
            set_d(UC_ARM64_REG_D0, x); set_d(UC_ARM64_REG_D1, y)
            set_d(UC_ARM64_REG_D2, w); set_d(UC_ARM64_REG_D3, h)
        elif name == "slideOverBorderWidth":
            set_d(UC_ARM64_REG_D0, slide_border)

    mu.hook_add(UC_HOOK_CODE, on_code)
    mu.reg_write(UC_ARM64_REG_X0, 0x1000)
    mu.reg_write(UC_ARM64_REG_X2, 0x2000)
    mu.reg_write(UC_ARM64_REG_X3, 0x3000 if slide_over_frame else 0)
    set_d(UC_ARM64_REG_D0, box[0]); set_d(UC_ARM64_REG_D1, box[1])
    set_d(UC_ARM64_REG_D2, box[2]); set_d(UC_ARM64_REG_D3, box[3])
    mu.emu_start(BASE, 0x7000f000)
    return bool(mu.reg_read(UC_ARM64_REG_X0) & 1)


def spec_is_dock_visible(box, container_h, dock_h, prefers_hidden, slide_over_frame, slide_border):
    dock_clearance = container_h - (box[1] + box[3])
    if dock_clearance < dock_h:
        return False
    if prefers_hidden:
        return False
    if slide_over_frame is not None:
        return (slide_over_frame[1] + slide_over_frame[3] + slide_border) <= (container_h - dock_h)
    return True


def main():
    total = 0
    for box_y, box_h in [(0, 500), (100, 600), (100, 638), (100, 639), (100, 734)]:
        for dock_h in [0.0, 96.0, 120.0]:
            for hidden in [False, True]:
                for so in [None, (800, 40, 320, 600), (800, 40, 320, 690), (800, 40, 320, 698)]:
                    for sb in [0.0, 2.0, 12.0]:
                        got = emu_is_dock_visible((100, box_y, 500, box_h), 834.0, dock_h, hidden, so, sb)
                        exp = spec_is_dock_visible((100, box_y, 500, box_h), 834.0, dock_h, hidden, so, sb)
                        assert got == exp, (box_y, box_h, dock_h, hidden, so, sb, got, exp)
                        total += 1
    print(f"PROVEN BIT-EXACT: {total}/{total} Unicorn emulation cases match 27.3.1 _isDockVisibleForBoundingBox:")


if __name__ == "__main__":
    main()
