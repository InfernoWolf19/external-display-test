#!/usr/bin/env python3
"""lifter27.py - Portable ARM64(e) -> C static lifter scaffold for iPadOS 27.3.1 (and 16.0/16.2) DSCs.

Uses emu_lib27.py + stub_resolver.py (supports 27.3.1 NewFormatTLVs / Slide v5 / direct C-string stub islands).
Lifts a DSC virtual-address range [start, end) into standalone C code with explicit registers,
byte-addressed stack frame, and unresolved call hooks for tracecmp / Unicorn equivalence testing.

Usage:
  python3 lifter27.py <160|162|2731> <start-hex> <end-hex> <func_name>
"""
import re, struct, sys
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from emu_lib27 import dump_bytes, read_cstr, read_sel, strip_ptr
import capstone

MD = capstone.Cs(capstone.CS_ARCH_ARM64, capstone.CS_MODE_ARM)


def fast_stub(ver: str, target: int) -> str:
    target = strip_ptr(target)
    try:
        page = dump_bytes(ver, target & ~0xfff, 0x1000)
        off = target & 0xfff
        ins = list(MD.disasm(page[off:off + 20], target))
    except Exception:
        return f"fn_{target:x}"
    if len(ins) >= 2 and ins[0].mnemonic == "adrp" and ins[0].op_str.startswith("x1,"):
        pg = int(ins[0].op_str.split("#")[1], 16)
        if ins[1].mnemonic == "add" and ins[1].op_str.startswith("x1,"):
            o = int(ins[1].op_str.split("#")[-1], 0)
            s = read_cstr(ver, pg + o, 128)
            if s:
                return f"msgSend:{s}"
        elif ins[1].mnemonic == "ldr" and ins[1].op_str.startswith("x1,"):
            m = re.search(r"#(0x[0-9a-f]+|\d+)\]", ins[1].op_str)
            ref = pg + (int(m.group(1), 0) if m else 0)
            try:
                s = read_sel(ver, ref)
                if s:
                    return f"msgSend:{s}"
            except Exception:
                pass
    return f"fn_{target:x}"


def reg_c(op: str) -> str:
    op = op.strip()
    if op in ("xzr", "wzr"):
        return "0ULL"
    if op == "sp":
        return "sp"
    if op == "fp":
        return "x[29]"
    if op == "lr":
        return "x[30]"
    if op.startswith("x"):
        return f"x[{int(op[1:])}]"
    if op.startswith("w"):
        return f"(uint32_t)x[{int(op[1:])}]"
    if op.startswith("d"):
        return f"d[{int(op[1:])}]"
    if op.startswith("v") and "." in op:
        return f"d[{int(op[1:].split('.')[0])}]"
    return op


def lift_func(ver: str, start: int, end: int, cname: str) -> str:
    code = dump_bytes(ver, start, end - start)
    insns = list(MD.disasm(code, start))
    stub_cache = {}
    labels = set()
    for ins in insns:
        if ins.mnemonic in ("b", "cbz", "cbnz", "tbz", "tbnz") or ins.mnemonic.startswith("b."):
            m = re.search(r"#(0x[0-9a-f]+)", ins.op_str)
            if m:
                t = int(m.group(1), 16)
                if start <= t < end:
                    labels.add(t)

    lines = [
        f"// Auto-lifted by lifter27.py from {ver} @ 0x{start:x}..0x{end:x}",
        f"#include <stdint.h>",
        f"#include <string.h>",
        f"#include <math.h>",
        f"uint64_t {cname}(uint64_t arg0, uint64_t arg1, uint64_t arg2, uint64_t arg3, double fa0, double fa1, double fa2, double fa3, double fa4) {{",
        "    uint64_t x[32] = {0}; double d[32] = {0}; uint8_t stk[4096] = {0};",
        "    uint64_t sp = 3840; int cmp_lt = 0, cmp_eq = 0, cmp_gt = 0;",
        "    x[0]=arg0; x[1]=arg1; x[2]=arg2; x[3]=arg3;",
        "    d[0]=fa0; d[1]=fa1; d[2]=fa2; d[3]=fa3; d[4]=fa4;",
        "    (void)stk; (void)sp; (void)cmp_lt; (void)cmp_eq; (void)cmp_gt;",
    ]

    for ins in insns:
        if ins.address in labels:
            lines.append(f"L_{ins.address:x}:")
        m, ops = ins.mnemonic, ins.op_str
        if m in ("pacibsp", "paciasp", "autibsp", "autiasp", "nop"):
            lines.append(f"    /* 0x{ins.address:x}: {m} */")
        elif m in ("ret", "retab", "retaa"):
            lines.append("    return x[0];")
        elif m == "mov":
            p = [s.strip() for s in ops.split(",")]
            if p[1].startswith("#"):
                val = p[1][1:]
                lines.append(f"    {reg_c(p[0])} = {val};")
            else:
                lines.append(f"    {reg_c(p[0])} = {reg_c(p[1])};")
        elif m == "fmov":
            p = [s.strip() for s in ops.split(",")]
            lines.append(f"    {reg_c(p[0])} = {p[1][1:] if p[1].startswith('#') else reg_c(p[1])};")
        elif m == "fsub":
            p = [s.strip() for s in ops.split(",")]
            lines.append(f"    {reg_c(p[0])} = {reg_c(p[1])} - {reg_c(p[2])};")
        elif m == "fadd":
            p = [s.strip() for s in ops.split(",")]
            lines.append(f"    {reg_c(p[0])} = {reg_c(p[1])} + {reg_c(p[2])};")
        elif m == "fmul":
            p = [s.strip() for s in ops.split(",")]
            lines.append(f"    {reg_c(p[0])} = {reg_c(p[1])} * {reg_c(p[2])};")
        elif m == "fcmp":
            p = [s.strip() for s in ops.split(",")]
            rhs = p[1][1:] if p[1].startswith("#") else reg_c(p[1])
            lines.append(f"    cmp_lt = ({reg_c(p[0])} < {rhs}); cmp_eq = ({reg_c(p[0])} == {rhs}); cmp_gt = ({reg_c(p[0])} > {rhs});")
        elif m == "fcsel":
            p = [s.strip() for s in ops.split(",")]
            cond = {"ne": "!cmp_eq", "eq": "cmp_eq", "lt": "cmp_lt", "mi": "cmp_lt", "ge": "!cmp_lt", "gt": "cmp_gt", "le": "!cmp_gt"}.get(p[3], "0")
            lines.append(f"    {reg_c(p[0])} = ({cond}) ? {reg_c(p[1])} : {reg_c(p[2])};")
        elif m == "cmp":
            p = [s.strip() for s in ops.split(",")]
            rhs = p[1][1:] if p[1].startswith("#") else reg_c(p[1])
            lines.append(f"    cmp_lt = ({reg_c(p[0])} < {rhs}); cmp_eq = ({reg_c(p[0])} == {rhs}); cmp_gt = ({reg_c(p[0])} > {rhs});")
        elif m == "cbz":
            p = [s.strip() for s in ops.split(",")]
            t = int(p[1][1:], 16)
            lines.append(f"    if ({reg_c(p[0])} == 0) goto L_{t:x};")
        elif m == "cbnz":
            p = [s.strip() for s in ops.split(",")]
            t = int(p[1][1:], 16)
            lines.append(f"    if ({reg_c(p[0])} != 0) goto L_{t:x};")
        elif m == "b" and ops.startswith("#"):
            t = int(ops[1:], 16)
            if start <= t < end:
                lines.append(f"    goto L_{t:x};")
            else:
                nm = stub_cache.setdefault(t, fast_stub(ver, t))
                lines.append(f"    /* tail-call {nm} (0x{t:x}) */ return x[0];")
        elif m.startswith("b.") and ops.startswith("#"):
            cc = m[2:]
            t = int(ops[1:], 16)
            cond = {"ne": "!cmp_eq", "eq": "cmp_eq", "lt": "cmp_lt", "mi": "cmp_lt", "ge": "!cmp_lt", "gt": "cmp_gt", "le": "!cmp_gt"}.get(cc, f"/*{cc}*/ 0")
            lines.append(f"    if ({cond}) goto L_{t:x};")
        elif m == "bl" and ops.startswith("#"):
            t = int(ops[1:], 16)
            nm = stub_cache.setdefault(t, fast_stub(ver, t))
            lines.append(f"    /* 0x{ins.address:x}: call {nm} (0x{t:x}) */ BP27_CALL(\"{nm}\", x, d);")
        else:
            lines.append(f"    /* 0x{ins.address:x}: {m} {ops} */")
    lines.append("    return x[0];")
    lines.append("}")
    return "\n".join(lines)


if __name__ == "__main__":
    if len(sys.argv) != 5:
        print(__doc__)
        sys.exit(2)
    print(lift_func(sys.argv[1], int(sys.argv[2], 16), int(sys.argv[3], 16), sys.argv[4]))
