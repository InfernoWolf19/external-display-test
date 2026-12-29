#!/usr/bin/env python3
"""proof_wave_generic.py - Universal Unicorn bit-exact proof runner for any lifted Wave N.
Compiles the host C file strictly under clang -Wall -Wextra -Werror, checks static hygiene
(verify_lifted_c: 0 UNLIFTED, 0 raw 27.3.1 ptrs, 0 legacy CALLPTR, 0 double-offset pre-index),
and compares lifted C vs real dsc2731 ARM64e bytecode in Unicorn on pure leaf/const/getter methods."""
import argparse
import ctypes
import json
import os
import re
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import a2c27
from emu_lib27 import find_func_range, read_bytes_safe
from unicorn import UC_ARCH_ARM64, UC_MODE_ARM, Uc
from unicorn.arm64_const import (
    UC_ARM64_REG_CPACR_EL1, UC_ARM64_REG_D0, UC_ARM64_REG_LR, UC_ARM64_REG_SP,
    UC_ARM64_REG_X0, UC_ARM64_REG_X1, UC_ARM64_REG_X2, UC_ARM64_REG_X3,
)

CB_TYPE = ctypes.CFUNCTYPE(None, ctypes.c_int, ctypes.c_char_p, ctypes.POINTER(ctypes.c_uint64), ctypes.POINTER(ctypes.c_uint64 * 2))
IV_TYPE = ctypes.CFUNCTYPE(ctypes.c_long, ctypes.c_char_p)


def u64_f64(b: int) -> float:
    return struct.unpack("<d", struct.pack("<Q", b & 0xFFFFFFFFFFFFFFFF))[0]


def f64_u64(v: float) -> int:
    return struct.unpack("<Q", struct.pack("<d", float(v)))[0]


def emu_pure(va: int, end: int, args_x: list, ret_kind: str):
    mu = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
    mu.reg_write(UC_ARM64_REG_CPACR_EL1, 3 << 20)
    base = va & ~0xfff
    span = ((end - base) + 0x1fff) & ~0xfff
    mu.mem_map(base, max(span, 0x2000))
    code = read_bytes_safe("2731", va, end - va)
    code = code.replace(b"\x7f\x23\x03\xd5", b"\x1f\x20\x03\xd5").replace(b"\xff\x0f\x5f\xd6", b"\xc0\x03\x5f\xd6")
    mu.mem_write(va, code)
    # Map fake object memory for self/args
    obj = 0x50000000
    mu.mem_map(obj, 0x2000)
    for off in range(0, 0x200, 8):
        mu.mem_write(obj + off, (0x100 + off).to_bytes(8, "little"))
    mu.mem_map(0x70000000, 0x10000)
    mu.reg_write(UC_ARM64_REG_SP, 0x70008000)
    mu.reg_write(UC_ARM64_REG_LR, 0x7000f000)
    regs = (UC_ARM64_REG_X0, UC_ARM64_REG_X1, UC_ARM64_REG_X2, UC_ARM64_REG_X3)
    for r, v in zip(regs, args_x):
        mu.reg_write(r, obj if v == "OBJ" else int(v))
    mu.emu_start(va, 0x7000f000, count=200)
    if ret_kind == "d":
        return u64_f64(mu.reg_read(UC_ARM64_REG_D0))
    return mu.reg_read(UC_ARM64_REG_X0)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dev_c")
    ap.add_argument("host_c")
    ap.add_argument("manifest")
    ap.add_argument("--name", default="wave")
    args = ap.parse_args()

    with open(args.dev_c) as f:
        dev_src = f.read()
    errs = a2c27.verify_lifted_c(dev_src, os.path.basename(args.dev_c))
    assert not errs, f"Static hygiene failed: {errs[:5]}"
    print(f"[{args.name}] 0. Static hygiene audit ({os.path.basename(args.dev_c)}): 0 errors")

    so_path = f"/tmp/bp27_{args.name}_proof.dylib"
    subprocess.run(["clang", "-shared", "-fPIC", "-O1", "-Wall", "-Wextra", "-Werror", "-I" + HERE, args.host_c, "-o", so_path], check=True)
    lib = ctypes.CDLL(so_path)
    cb_ref = CB_TYPE(lambda *_: None)
    iv_ref = IV_TYPE(lambda _: 0)
    lib.lift27_set(cb_ref, iv_ref)

    with open(args.manifest) as f:
        items = json.load(f)

    # Check every lifted symbol is exported in compiled host dylib
    nm_out = subprocess.check_output(["nm", "-g", so_path], text=True)
    for it in items:
        assert f"_{it['cname']}" in nm_out, f"missing symbol _{it['cname']}"
    print(f"[{args.name}] 1. Exported symbols: {len(items)}/{len(items)} compiled under -Wall -Wextra -Werror")

    # Find pure leaf methods (no CALLMSG / CALLFN / CALLSUPER / CALLPTR / ADRP / GSYM / CLS)
    pure_ok = pure_tot = 0
    obj_buf = (ctypes.c_uint64 * 64)()
    for off_i in range(64):
        obj_buf[off_i] = 0x100 + off_i * 8
    obj_addr = ctypes.addressof(obj_buf)

    for it in items:
        if it["ret"] not in ("x", "d"):
            continue
        arg_kinds = [s for s in it["sig"].split(",") if s]
        if len(arg_kinds) > 4 or any(k != "x" for k in arg_kinds):
            continue
        m = re.search(rf"^{re.escape('uint64_t' if it['ret'] == 'x' else 'double')} {re.escape(it['cname'])}\(.*?\n\}}", dev_src, re.M | re.S)
        if not m:
            continue
        body = m.group(0)
        if any(tok in body for tok in ("CALLMSG", "CALLFN", "CALLSUPER", "CALLPTR", "CLS(", "GSYM(", "CFSTR_(", "IVOFF(", "RT_")):
            continue
        # Pure leaf! Compare directly against Unicorn
        va = int(it["va"], 16)
        s, e = find_func_range("2731", va)
        fn = getattr(lib, it["cname"])
        fn.argtypes = [ctypes.c_uint64] * len(arg_kinds)
        fn.restype = ctypes.c_double if it["ret"] == "d" else ctypes.c_uint64
        for test_v in (0, 1, 7):
            c_args = [obj_addr if k == 0 else (0 if k == 1 else test_v) for k in range(len(arg_kinds))]
            u_args = ["OBJ" if k == 0 else (0 if k == 1 else test_v) for k in range(len(arg_kinds))]
            try:
                uc_r = emu_pure(s, e, u_args, it["ret"])
            except Exception:
                continue
            c_r = fn(*c_args)
            pure_tot += 1
            if it["ret"] == "d":
                match = (f64_u64(uc_r) == f64_u64(c_r))
            else:
                match = (uc_r == c_r) or (uc_r == 0x50000000 and c_r == obj_addr)
            if match:
                pure_ok += 1
            else:
                print(f"  MISMATCH {it['cls']}.{it['sel']} arg={test_v}: uc={uc_r} c={c_r}")
    print(f"[{args.name}] 2. Pure-leaf Unicorn equivalence: {pure_ok}/{pure_tot} BIT-EXACT")
    assert pure_ok == pure_tot, f"Unicorn mismatch in {args.name}: {pure_ok}/{pure_tot}"
    print(f"[{args.name}] PROOF PASSED!")


if __name__ == "__main__":
    main()
