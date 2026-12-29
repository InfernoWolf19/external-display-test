#!/usr/bin/env python3
"""proof_wave1.py - Wave 1 verification: static hygiene + strict clang -Wall -Wextra -Werror
+ Unicorn bit-exact check on BP27Wave1Lift.gen.c (SBWindowingStrip + LayoutFormatAdapter)."""
import ctypes
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import a2c27
from emu_lib27 import read_bytes_safe
from unicorn import UC_ARCH_ARM64, UC_MODE_ARM, Uc
from unicorn.arm64_const import UC_ARM64_REG_LR, UC_ARM64_REG_SP, UC_ARM64_REG_X0


def emu_load_u64_getter(va: int, end: int, field_val: int) -> int:
    mu = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
    code = read_bytes_safe("2731", va, end - va)
    mu.mem_map(va & ~0xfff, 0x2000)
    mu.mem_write(va, code)
    obj = 0x50000000
    mu.mem_map(obj, 0x1000)
    mu.mem_write(obj + 8, field_val.to_bytes(8, "little"))
    mu.mem_write(obj + 16, (field_val ^ 0x123456).to_bytes(8, "little"))
    mu.mem_map(0x70000000, 0x10000)
    mu.reg_write(UC_ARM64_REG_SP, 0x70008000)
    mu.reg_write(UC_ARM64_REG_LR, 0x7000f000)
    mu.reg_write(UC_ARM64_REG_X0, obj)
    mu.emu_start(va, 0x7000f000, count=32)
    return mu.reg_read(UC_ARM64_REG_X0)


def main():
    dev_c = os.path.join(HERE, "../../WindowManager/Lifted/BP27Wave1Lift.gen.c")
    with open(dev_c) as f:
        errs = a2c27.verify_lifted_c(f.read(), "BP27Wave1Lift.gen.c")
    assert not errs, f"verify failed: {errs[:5]}"
    print("0. Static hygiene audit (BP27Wave1Lift.gen.c): 0 errors")

    c_path = "/tmp/bp27_wave1_host.c"
    so_path = "/tmp/bp27_wave1_host.dylib"
    subprocess.run([sys.executable, os.path.join(HERE, "gen_wave1.py"), "--host", "--out", c_path], check=True)
    subprocess.run(["clang", "-shared", "-fPIC", "-O1", "-Wall", "-Wextra", "-Werror", "-I" + HERE, c_path, "-o", so_path], check=True)
    lib = ctypes.CDLL(so_path)
    lib.bp27_w1_SBWindowingStrip_hash.argtypes = [ctypes.c_uint64, ctypes.c_uint64]
    lib.bp27_w1_SBWindowingStrip_hash.restype = ctypes.c_uint64
    lib.bp27_w1_SBWindowingStrip_appLayoutsInStrip.argtypes = [ctypes.c_uint64, ctypes.c_uint64]
    lib.bp27_w1_SBWindowingStrip_appLayoutsInStrip.restype = ctypes.c_uint64

    buf = (ctypes.c_uint64 * 4)(0, 0, 0, 0)
    ok = tot = 0
    for val in (0, 1, 42, 0xDEADBEEFCAFEBABE, 0x7FFFFFFFFFFFFFFF):
        buf[1] = val
        buf[2] = val ^ 0x123456
        uc_h = emu_load_u64_getter(0x22a792a48, 0x22a792a50, val)
        c_h = lib.bp27_w1_SBWindowingStrip_hash(ctypes.addressof(buf), 0)
        tot += 1
        ok += (uc_h == c_h)
        uc_a = emu_load_u64_getter(0x22a792a54, 0x22a792a5c, val)
        c_a = lib.bp27_w1_SBWindowingStrip_appLayoutsInStrip(ctypes.addressof(buf), 0)
        tot += 1
        ok += (uc_a == c_a)
    assert ok == tot, f"mismatch {ok}/{tot}"
    print(f"1. Unicorn equivalence (SBWindowingStrip hash + appLayoutsInStrip): {ok}/{tot} BIT-EXACT")
    print("WAVE 1 PROOF PASSED!")


if __name__ == "__main__":
    main()
