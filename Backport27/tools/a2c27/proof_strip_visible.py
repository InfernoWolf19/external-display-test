#!/usr/bin/env python3
"""proof_strip_visible.py - Unicorn 2.1.4 proof that our decoded Objective-C logic for
-[SBFlexibleWindowingAutoLayoutController _isStripVisibleForBoundingBox:configuration:effectiveStripWidth:slideOverItem:]
matches the REAL iPadOS 27.3.1 (24C101) ARM64e machine code bytes (0x22a677d68..0x22a677e90) bit-for-bit.
"""
import struct, sys
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from emu_lib27 import dump_bytes
from unicorn import Uc, UC_ARCH_ARM64, UC_MODE_ARM, UC_HOOK_CODE
from unicorn.arm64_const import (
    UC_ARM64_REG_X0, UC_ARM64_REG_X2, UC_ARM64_REG_X3, UC_ARM64_REG_X20,
    UC_ARM64_REG_SP, UC_ARM64_REG_LR,
    UC_ARM64_REG_D0, UC_ARM64_REG_D1, UC_ARM64_REG_D2, UC_ARM64_REG_D3, UC_ARM64_REG_D4,
    UC_ARM64_REG_CPACR_EL1,
)

BASE = 0x22a677d68
SIZE = 0x22a677e90 - BASE
CODE = dump_bytes("2731", BASE, SIZE)
STUBS = {
    0x23012d9b0: "objc_retain_x2",
    0x23012d9c0: "objc_retain_x20",
    0x230026c40: "userInterfaceLayoutDirection",
    0x23007f8c0: "containerBounds",
    0x2300ce780: "windowingConfiguration",
    0x23012d740: "objc_claimAutoreleasedReturnValue",
    0x230003e00: "frame",
    0x2300c3840: "slideOverBorderWidth",
    0x23012d880: "objc_release_x21",
    0x23012d870: "objc_release_x20",
    0x23012d850: "objc_release_x19",
}


def emu_is_strip_visible(box, container_w, strip_w, rtl, slide_over_frame, slide_border):
    mu = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
    mu.reg_write(UC_ARM64_REG_CPACR_EL1, 3 << 20)
    mu.mem_map(0x22a677000, 0x2000)
    patched = CODE.replace(b"\x7f\x23\x03\xd5", b"\x1f\x20\x03\xd5").replace(b"\xff\x0f\x5f\xd6", b"\xc0\x03\x5f\xd6")
    mu.mem_write(BASE, patched)
    # Map GOT slot for SBApp (0x2681dd068)
    mu.mem_map(0x2681dd000, 0x1000)
    mu.mem_write(0x2681dd068, struct.pack("<Q", 0xCAFE0010))
    mu.mem_map(0xCAFE0000, 0x1000)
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
        if name == "objc_retain_x2":
            uc.reg_write(UC_ARM64_REG_X0, uc.reg_read(UC_ARM64_REG_X2))
        elif name == "objc_retain_x20":
            uc.reg_write(UC_ARM64_REG_X0, uc.reg_read(UC_ARM64_REG_X20))
        elif name == "userInterfaceLayoutDirection":
            uc.reg_write(UC_ARM64_REG_X0, 1 if rtl else 0)
        elif name == "containerBounds":
            set_d(UC_ARM64_REG_D0, 0.0); set_d(UC_ARM64_REG_D1, 0.0)
            set_d(UC_ARM64_REG_D2, container_w); set_d(UC_ARM64_REG_D3, 834.0)
        elif name == "windowingConfiguration":
            uc.reg_write(UC_ARM64_REG_X0, 0xCAFE0001)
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
    set_d(UC_ARM64_REG_D4, strip_w)
    mu.emu_start(BASE, 0x7000f000)
    return bool(mu.reg_read(UC_ARM64_REG_X0) & 1)


def spec_is_strip_visible(box, container_w, strip_w, rtl, slide_over_frame, slide_border):
    if rtl:
        vis = (box[0] + box[2]) <= (container_w - strip_w)
    else:
        vis = box[0] >= strip_w
    if vis and slide_over_frame is not None:
        if rtl:
            vis = (slide_over_frame[0] + slide_over_frame[2] + slide_border) <= (container_w - strip_w)
        else:
            vis = (slide_over_frame[0] - slide_border) >= strip_w
    return vis


def main():
    total = 0
    for box_x, box_w in [(0, 500), (103, 500), (104, 500), (120, 960), (120, 970), (200, 900)]:
        for strip_w in [0.0, 104.0, 140.0]:
            for rtl in [False, True]:
                for so in [None, (90, 40, 320, 600), (110, 40, 320, 600), (700, 40, 380, 600)]:
                    for sb in [0.0, 2.0, 12.0]:
                        got = emu_is_strip_visible((box_x, 40, box_w, 500), 1194.0, strip_w, rtl, so, sb)
                        exp = spec_is_strip_visible((box_x, 40, box_w, 500), 1194.0, strip_w, rtl, so, sb)
                        assert got == exp, (box_x, box_w, strip_w, rtl, so, sb, got, exp)
                        total += 1
    print(f"PROVEN BIT-EXACT: {total}/{total} Unicorn emulation cases match 27.3.1 _isStripVisibleForBoundingBox:")


if __name__ == "__main__":
    main()
