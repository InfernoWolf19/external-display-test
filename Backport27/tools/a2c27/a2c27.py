#!/usr/bin/env python3
"""a2c27.py - Production ARM64(e) -> portable C static recompiler for iPadOS 27.3.1 / 16.2 / 16.0 DSCs.

Modeled on Backport162's proven a2c.py architecture (1 machine instruction = 1 C statement, explicit
X[32] / VR[32][2] / NZCV flags / byte-addressed stack frame, automatic preflight() table), upgraded for:
  - 27.3.1 Slide v5 / NewFormatTLVs chained-fixup pointers & direct C-string objc_msgSend$ stub islands
  - Full integer, load/store, bitfield, FP, and NEON 2d/4s (CGRect/CGPoint/CGSize) vector instructions
  - Automatic return-kind inference via selmap27.py + post-call register use
  - Symbolic selector (SEL), class (CLS), ivar offset (IVOFF), CFString (CFSTR_), and symbol (GSYM) tables
  - Clean host-test output (liftest27.h) for bit-exact Unicorn equivalence proofs

Usage:
  python3 a2c27.py <160|162|2731> <start-hex> <end-hex> <cname> <sig> [--ret KIND] [--kinds sel=k,...] [--host]
  sig: comma-separated ABI arg kinds (x = integer reg, d = double reg).
  ret: v | x | d | point | size | rect | insets
"""
import argparse
import os
import re
import struct
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import capstone
from capstone import arm64 as A

from emu_lib27 import (
    a2s_info,
    dump_bytes,
    read_bytes_safe,
    read_cfstr,
    read_cstr,
    read_u64,
    resolve_call_target,
    resolve_dsc_ptr,
    save_memo,
)
from selmap27 import build_selmap

ARC_MAP = {
    "_objc_retain": ("RT_RETAIN", "((void *)X[0])", True),
    "_objc_release": ("RT_RELEASE", "((void *)X[0])", False),
    "_objc_claimAutoreleasedReturnValue": ("RT_CLAIM", "((void *)X[0])", True),
    "_objc_retainAutoreleasedReturnValue": ("RT_CLAIM", "((void *)X[0])", True),
    "_objc_unsafeClaimAutoreleasedReturnValue": ("RT_UNSAFECLAIM", "((void *)X[0])", True),
    "_objc_autorelease": ("RT_AUTORELEASE", "((void *)X[0])", True),
    "_objc_retainAutorelease": ("RT_RETAINAUTORELEASE", "((void *)X[0])", True),
    "_objc_autoreleaseReturnValue": ("RT_AUTORELEASERV", "((void *)X[0])", True),
    "_objc_retainAutoreleaseReturnValue": ("RT_RETAINAUTORELEASERV", "((void *)X[0])", True),
}


def resolve_arc_call(tn: str):
    """Map standard and ARM64e register-specialized ARC helpers (_objc_retain_x19, _objc_release_x22, etc.)."""
    if tn in ARC_MAP:
        return ARC_MAP[tn]
    m = re.match(r"^_objc_(retain|release|autorelease|retainAutorelease)_x(\d+)$", tn)
    if m:
        kind, r = m.group(1), int(m.group(2))
        if kind == "release":
            return ("RT_RELEASE", f"((void *)X[{r}])", False)
        mac = {"retain": "RT_RETAIN", "autorelease": "RT_AUTORELEASE", "retainAutorelease": "RT_RETAINAUTORELEASE"}[kind]
        return (mac, f"((void *)X[{r}])", True)
    return None

CC_EXPR = {
    "eq": "Z",
    "ne": "!Z",
    "cs": "C",
    "hs": "C",
    "cc": "!C",
    "lo": "!C",
    "mi": "N",
    "pl": "!N",
    "vs": "V",
    "vc": "!V",
    "hi": "(C && !Z)",
    "ls": "(!C || Z)",
    "ge": "(N == V)",
    "lt": "(N != V)",
    "gt": "(!Z && (N == V))",
    "le": "(Z || (N != V))",
    "al": "1",
    "nv": "1",
}

MD = capstone.Cs(capstone.CS_ARCH_ARM64, capstone.CS_MODE_ARM)
MD.detail = True


def c_esc(s: str) -> str:
    return (
        s.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", "\\n")
        .replace("\r", "\\r")
        .replace("\t", "\\t")
    )


def reg_is_w(name: str) -> bool:
    return bool(re.match(r"^w\d+$|^wzr$|^wsp$", name))


def reg_idx(name: str):
    if name in ("xzr", "wzr"):
        return None
    if name in ("sp", "wsp"):
        return 31
    if name == "fp":
        return 29
    if name == "lr":
        return 30
    m = re.match(r"^[xw](\d+)$", name)
    return int(m.group(1)) if m else None


def vreg_idx(name: str):
    m = re.match(r"^[bhsdqv](\d+)", name)
    return int(m.group(1)) if m else None


def rx(name: str, w_mask: bool = False) -> str:
    i = reg_idx(name)
    if i is None:
        return "0ULL"
    if w_mask or reg_is_w(name):
        return f"((uint64_t)(uint32_t)X[{i}])"
    return f"X[{i}]"


def wx(name: str, expr: str) -> str:
    i = reg_idx(name)
    if i is None:
        return f"(void)({expr});"
    if reg_is_w(name):
        return f"X[{i}] = (uint64_t)(uint32_t)({expr});"
    return f"X[{i}] = (uint64_t)({expr});"


def rd_f64(name: str) -> str:
    return f"FD(VR[{vreg_idx(name)}][0])"


def rd_f32(name: str) -> str:
    return f"FS(VR[{vreg_idx(name)}][0])"


def wd_f64(name: str, expr: str) -> str:
    i = vreg_idx(name)
    return f"VR[{i}][0] = DB((double)({expr})); VR[{i}][1] = 0ULL;"


def wd_f32(name: str, expr: str) -> str:
    i = vreg_idx(name)
    return f"VR[{i}][0] = SB((float)({expr})); VR[{i}][1] = 0ULL;"


def is_f32(name: str) -> bool:
    return name.startswith("s") and name[1:].isdigit()


def apply_shift(val: str, stype: int, amt: int, is32: bool) -> str:
    if stype == A.ARM64_SFT_INVALID or amt == 0:
        return val
    mask = "32" if is32 else "64"
    if stype == A.ARM64_SFT_LSL:
        return f"(({val}) << {amt})"
    if stype == A.ARM64_SFT_LSR:
        return f"((uint{mask}_t)({val}) >> {amt})"
    if stype == A.ARM64_SFT_ASR:
        return f"((uint{mask}_t)((int{mask}_t)({val}) >> {amt}))"
    if stype == A.ARM64_SFT_ROR:
        return f"lift27_ror{mask}(({val}), {amt})"
    return val


def apply_extend(val: str, ext: int, shift: int, is32: bool) -> str:
    if ext == A.ARM64_EXT_INVALID:
        if shift:
            e = f"((uint64_t)({val}) << {shift})"
            return f"((uint32_t){e})" if is32 else e
        return val
    cast = {
        A.ARM64_EXT_UXTB: "(uint64_t)(uint8_t)",
        A.ARM64_EXT_UXTH: "(uint64_t)(uint16_t)",
        A.ARM64_EXT_UXTW: "(uint64_t)(uint32_t)",
        A.ARM64_EXT_UXTX: "(uint64_t)",
        A.ARM64_EXT_SXTB: "(uint64_t)(int64_t)(int8_t)",
        A.ARM64_EXT_SXTH: "(uint64_t)(int64_t)(int16_t)",
        A.ARM64_EXT_SXTW: "(uint64_t)(int64_t)(int32_t)",
        A.ARM64_EXT_SXTX: "(uint64_t)(int64_t)",
    }.get(ext, "(uint64_t)")
    e = f"({cast}({val}))"
    if shift:
        e = f"({e} << {shift})"
    return f"((uint32_t){e})" if is32 else e


def decode_adrp_val(ins) -> int:
    return int(ins.operands[1].imm)


def emit_func(ver: str, start: int, end: int, cname: str, sig: list, ret_kind: str = "v",
              kind_overrides: dict = None, host_mode: bool = False,
              block_map: dict = None, desc_map: dict = None) -> str:
    kind_overrides = kind_overrides or {}
    block_map = block_map or {}
    desc_map = desc_map or {}
    code = read_bytes_safe(ver, start, end - start)
    insns = list(MD.disasm(code, start))
    if not insns:
        raise RuntimeError(f"failed to disassemble {ver}@0x{start:x}..0x{end:x}")

    sels, clss, ivs, gsyms, cfstrs = [], [], [], [], []
    sel_i, cls_i, iv_i, gsym_i, cfs_i = {}, {}, {}, {}, {}

    def idx(lst, mp, val):
        if val not in mp:
            mp[val] = len(lst)
            lst.append(val)
        return mp[val]

    smap = build_selmap(ver)

    def infer_call_kind(pos: int, target_name: str) -> str:
        bare = target_name[8:] if target_name.startswith("msgSend:") else target_name
        if bare in kind_overrides:
            return kind_overrides[bare]
        if not target_name.startswith("msgSend:"):
            try:
                import c_abi_fix
                exact = c_abi_fix.EXACT_FN_RET.get(target_name) or c_abi_fix.EXACT_FN_RET.get("_" + bare)
                if exact:
                    return exact
            except Exception:
                pass
        if target_name.startswith("msgSend:"):
            ks = smap.get(bare, [])
            if len(ks) == 1 and ks[0] in ("v", "x", "d", "point", "size", "rect", "insets"):
                return ks[0]
        # Look ahead for first register read before clobber
        for j in range(pos + 1, min(len(insns), pos + 6)):
            ni = insns[j]
            mn = ni.mnemonic
            if mn in ("bl", "blr", "ret", "retab", "retaa", "b"):
                break
            ops = ni.op_str
            if mn.startswith("f") or mn in ("str", "stp") and re.search(r"\b[dsqv][0-3]\b", ops):
                if re.search(r"\bd3\b", ops):
                    return "rect"
                if re.search(r"\bd1\b", ops):
                    return "size"
                if re.search(r"\b[ds]0\b", ops):
                    return "d"
            if re.search(r"\b[xw]0\b", ops) and not ops.startswith(("x0,", "w0,")):
                return "x"
        if target_name.startswith("msgSend:"):
            ks = smap.get(bare, [])
            if ks and ks[0] in ("v", "x", "d", "point", "size", "rect", "insets"):
                return ks[0]
        return "x"

    # Track per-register ADRP base for constant folding of page+off symbols/CFStrings/doubles.
    adrp_base = {}
    labels = set()
    for i, ins in enumerate(insns):
        m = ins.mnemonic
        if m in ("b", "cbz", "cbnz", "tbz", "tbnz") or m.startswith("b."):
            for op in ins.operands:
                if op.type == A.ARM64_OP_IMM and start <= op.imm < end:
                    labels.add(op.imm)

    # Track registers carrying a resolved constant pointer (CFString/CLS/SEL/IVOFF/GSYM)
    # Only invalidated on write to dst register.
    const_addr = {}
    got_cls = {}
    body = []
    warnings = []

    def mem_addr(ins, op) -> str:
        base = op.mem.base
        base_name = ins.reg_name(base)
        bexpr = rx(base_name)
        if op.mem.index != 0:
            iname = ins.reg_name(op.mem.index)
            iv = apply_extend(rx(iname), op.ext, op.shift.value if op.shift.type == A.ARM64_SFT_LSL else 0, False)
            return f"({bexpr} + {iv})"
        disp = op.mem.disp
        if disp == 0:
            return bexpr
        return f"({bexpr} + ({disp}LL))"

    def emit_writeback(ins, op):
        if ins.writeback:
            base_name = ins.reg_name(op.mem.base)
            if op.mem.disp != 0:
                body.append(f"    {wx(base_name, rx(base_name) + f' + ({op.mem.disp}LL)')}")

    def handle_post_index(ins, mem_op_idx: int):
        # Capstone encodes post-index immediate as the trailing IMM operand.
        if ins.writeback and len(ins.operands) > mem_op_idx + 1 and ins.operands[-1].type == A.ARM64_OP_IMM:
            base_name = ins.reg_name(ins.operands[mem_op_idx].mem.base)
            imm = ins.operands[-1].imm
            body.append(f"    {wx(base_name, rx(base_name) + f' + ({imm}LL)')}")

    def op_val(ins, op, is32: bool) -> str:
        if op.type == A.ARM64_OP_IMM:
            return f"{op.imm & 0xffffffff}U" if is32 else f"({op.imm}LL)"
        rn = ins.reg_name(op.reg)
        v = rx(rn, is32)
        if op.ext != A.ARM64_EXT_INVALID:
            return apply_extend(v, op.ext, op.shift.value if op.shift.type == A.ARM64_SFT_LSL else 0, is32)
        if op.shift.type != A.ARM64_SFT_INVALID:
            return apply_shift(v, op.shift.type, op.shift.value, is32)
        return v

    for pos, ins in enumerate(insns):
        if ins.address in labels:
            body.append(f"L_{ins.address:x}:")
        m = ins.mnemonic
        ops = ins.operands
        op_s = ins.op_str

        # PAC / NOP / hint
        if m in ("pacibsp", "paciasp", "autibsp", "autiasp", "nop", "hint", "bti", "yield", "dmb", "dsb", "isb"):
            continue
        if m in ("xpaci", "xpacd"):
            rn = ins.reg_name(ops[0].reg)
            body.append(f"    {wx(rn, f'LIFT27_STRIP({rx(rn)})')}")
            continue
        if m in ("paciza", "pacizb", "autiza", "autizb"):
            rn = ins.reg_name(ops[0].reg)
            fn = "LIFT27_PAC" if m.startswith("pac") else "LIFT27_AUT"
            key = 0 if m.endswith("a") else 1
            body.append(f"    {wx(rn, f'{fn}({key}, {rx(rn)}, 0ULL)')}")
            continue
        if m in ("pacia", "pacib", "pacda", "pacdb", "autia", "autib", "autda", "autdb"):
            rd = ins.reg_name(ops[0].reg)
            rm = ins.reg_name(ops[1].reg)
            fn = "LIFT27_PAC" if m.startswith("pac") else "LIFT27_AUT"
            key = {"ia": 0, "ib": 1, "da": 2, "db": 3}[m[-2:]]
            body.append(f"    {wx(rd, f'{fn}({key}, {rx(rd)}, {rx(rm)})')}")
            continue

        # Return
        if m in ("ret", "retab", "retaa"):
            if ret_kind == "v":
                body.append("    return;")
            elif ret_kind == "d":
                body.append("    return FD(VR[0][0]);")
            elif ret_kind == "point":
                body.append("    return (Lift27Point){ FD(VR[0][0]), FD(VR[1][0]) };")
            elif ret_kind == "size":
                body.append("    return (Lift27Size){ FD(VR[0][0]), FD(VR[1][0]) };")
            elif ret_kind == "rect":
                body.append("    return (Lift27Rect){ FD(VR[0][0]), FD(VR[1][0]), FD(VR[2][0]), FD(VR[3][0]) };")
            elif ret_kind == "insets":
                body.append("    return (Lift27Insets){ FD(VR[0][0]), FD(VR[1][0]), FD(VR[2][0]), FD(VR[3][0]) };")
            elif ret_kind.startswith("sret"):
                body.append(f"    return *(Lift27SRet{ret_kind[4:]} *)(uintptr_t)X[8];")
            else:
                body.append("    return X[0];")
            continue

        # ADRP / ADR
        if m == "adrp":
            rd = ins.reg_name(ops[0].reg)
            pg = decode_adrp_val(ins)
            adrp_base[rd] = pg
            body.append(f"    {wx(rd, f'0x{pg:x}ULL')} /* adrp {rd} */")
            continue
        if m == "adr":
            rd = ins.reg_name(ops[0].reg)
            tgt = ops[1].imm
            sym, sec = a2s_info(ver, tgt)
            if sym and sym != "?":
                if sym.startswith("OBJC_CLASS_$_"):
                    body.append(f"    {wx(rd, f'(uint64_t)CLS(LIFT27_CLS, {idx(clss, cls_i, sym[13:])})')}")
                elif sym == "___stack_chk_guard":
                    body.append(f"    {wx(rd, '(uint64_t)&lift27_guard_cell')}")
                else:
                    body.append(f"    {wx(rd, f'(uint64_t)GSYM(LIFT27_GSYM, {idx(gsyms, gsym_i, sym)})')}")
            else:
                body.append(f"    {wx(rd, f'0x{tgt:x}ULL')}")
            adrp_base.pop(rd, None)
            continue

        # ADD / SUB / ADDS / SUBS (with constant-folded CFString / symbol resolution after adrp)
        if m in ("add", "sub", "adds", "subs"):
            rd = ins.reg_name(ops[0].reg)
            rn = ins.reg_name(ops[1].reg)
            is32 = reg_is_w(rd)
            # Fold adrp+add -> CFString / C string / class / global symbol / lifted block or descriptor
            if m == "add" and len(ops) == 3 and ops[2].type == A.ARM64_OP_IMM and rn in adrp_base:
                addr = adrp_base[rn] + ops[2].imm
                if addr in block_map:
                    body.append(f"    {wx(rd, f'LIFT27_FNADDR({block_map[addr]})')} /* block invoke */")
                    adrp_base.pop(rd, None)
                    continue
                if addr in desc_map:
                    body.append(f"    {wx(rd, f'(uint64_t)(uintptr_t)&{desc_map[addr]}')} /* block desc */")
                    adrp_base.pop(rd, None)
                    continue
                sym, sec = a2s_info(ver, addr)
                if "cfstring" in sec:
                    s = read_cfstr(ver, addr)
                    body.append(f"    {wx(rd, f'(uint64_t)CFSTR_(LIFT27_CFS, {idx(cfstrs, cfs_i, s)})')} /* cfstr */")
                    adrp_base.pop(rd, None)
                    continue
                if "cstring" in sec or "oslogstring" in sec:
                    s = read_cstr(ver, addr)
                    cstr_e = c_esc(s)
                    body.append(f'    {wx(rd, "(uint64_t)LIFT27_CSTR(" + chr(34) + cstr_e + chr(34) + ")")}')
                    adrp_base.pop(rd, None)
                    continue
                if ops[2].imm == 0 and (addr & 0xfff) == 0 and 0x180000000 <= addr < 0x380000000:
                    if struct.unpack("<I", read_bytes_safe(ver, addr, 4))[0] == 0xfeedfacf:
                        body.append(f"    {wx(rd, 'LIFT27_DSO_HANDLE')} /* dso_handle */")
                        adrp_base.pop(rd, None)
                        continue
                if "methname" in sec or (ver == "2731" and not sec and 0x1f0000000 <= addr < 0x1fc000000):
                    s = read_cstr(ver, addr)
                    if s and all(32 <= ord(ch) < 127 for ch in s):
                        if rd == "x1":
                            body.append(f"    {wx(rd, f'(uint64_t)SEL(LIFT27_SELS, {idx(sels, sel_i, s)})')} /* methname */")
                        else:
                            cstr_e = c_esc(s)
                            body.append(f'    {wx(rd, "(uint64_t)LIFT27_CSTR(" + chr(34) + cstr_e + chr(34) + ")")} /* rostr */')
                        adrp_base.pop(rd, None)
                        const_addr.pop(rd, None)
                        continue
                if "const" in sec or "literal" in sec:
                    const_addr[rd] = addr
                    adrp_base.pop(rd, None)
                    body.append(f"    {wx(rd, f'0x{addr:x}ULL')} /* const_addr {rd} */")
                    continue
                if sym and sym != "?":
                    if sym.startswith("OBJC_CLASS_$_"):
                        body.append(f"    {wx(rd, f'(uint64_t)CLS(LIFT27_CLS, {idx(clss, cls_i, sym[13:])})')}")
                        adrp_base.pop(rd, None)
                        got_cls.pop(rd, None)
                        continue
                    if sym.startswith("_ptr._OBJC_CLASS_$_") and "__got" in sec:
                        got_cls[rd] = f"(uint64_t)CLS(LIFT27_CLS, {idx(clss, cls_i, sym[19:])})"
                        body.append(f"    /* got_cls {rd} = {sym[19:]} */")
                        adrp_base.pop(rd, None)
                        continue
                    if sym == "___stack_chk_guard":
                        body.append(f"    {wx(rd, '(uint64_t)&lift27_guard_cell')}")
                        adrp_base.pop(rd, None)
                        got_cls.pop(rd, None)
                        continue
            a = rx(rn, is32)
            b = op_val(ins, ops[2], is32)
            opch = "+" if m.startswith("add") else "-"
            if m in ("adds", "subs"):
                fn = f"lift27_set_nzcv_{'add' if opch == '+' else 'sub'}{'32' if is32 else '64'}"
                body.append(f"    {{ uint{'32' if is32 else '64'}_t a_ = {a}, b_ = {b}, r_ = a_ {opch} b_; {fn}(a_, b_, r_, &N, &Z, &C, &V); {wx(rd, 'r_')} }}")
            else:
                body.append(f"    {wx(rd, f'{a} {opch} {b}')}")
            adrp_base.pop(rd, None)
            continue

        # CMP / CMN / TST
        if m in ("cmp", "cmn", "tst"):
            rn = ins.reg_name(ops[0].reg)
            is32 = reg_is_w(rn)
            a = rx(rn, is32)
            b = op_val(ins, ops[1], is32)
            sz = "32" if is32 else "64"
            if m == "cmp":
                body.append(f"    {{ uint{sz}_t a_ = {a}, b_ = {b}, r_ = a_ - b_; lift27_set_nzcv_sub{sz}(a_, b_, r_, &N, &Z, &C, &V); }}")
            elif m == "cmn":
                body.append(f"    {{ uint{sz}_t a_ = {a}, b_ = {b}, r_ = a_ + b_; lift27_set_nzcv_add{sz}(a_, b_, r_, &N, &Z, &C, &V); }}")
            else:
                body.append(f"    {{ uint{sz}_t r_ = ({a}) & ({b}); lift27_set_nzcv_log{sz}(r_, &N, &Z, &C, &V); }}")
            continue

        # MOV / MOVZ / MOVK / MOVN / NEG / NEGS
        if m == "mov":
            if ops[0].type == A.ARM64_OP_REG and ops[1].type == A.ARM64_OP_REG and vreg_idx(ins.reg_name(ops[0].reg)) is not None:
                d_i = vreg_idx(ins.reg_name(ops[0].reg))
                s_i = vreg_idx(ins.reg_name(ops[1].reg))
                body.append(f"    VR[{d_i}][0] = VR[{s_i}][0]; VR[{d_i}][1] = VR[{s_i}][1];")
            else:
                rd = ins.reg_name(ops[0].reg)
                is32 = reg_is_w(rd)
                if ops[1].type == A.ARM64_OP_IMM:
                    body.append(f"    {wx(rd, f'0x{ops[1].imm & (0xffffffff if is32 else 0xffffffffffffffff):x}ULL')}")
                else:
                    body.append(f"    {wx(rd, op_val(ins, ops[1], is32))}")
                adrp_base.pop(rd, None)
            continue
        if m in ("movz", "movn"):
            rd = ins.reg_name(ops[0].reg)
            is32 = reg_is_w(rd)
            val = (ops[1].imm << (ops[1].shift.value if ops[1].shift.type == A.ARM64_SFT_LSL else 0))
            if m == "movn":
                val = ~val
            mask = 0xffffffff if is32 else 0xffffffffffffffff
            body.append(f"    {wx(rd, f'0x{val & mask:x}ULL')}")
            adrp_base.pop(rd, None)
            continue
        if m == "movk":
            rd = ins.reg_name(ops[0].reg)
            sh = ops[1].shift.value if ops[1].shift.type == A.ARM64_SFT_LSL else 0
            mask = ~(0xffff << sh) & 0xffffffffffffffff
            val = (ops[1].imm & 0xffff) << sh
            body.append(f"    {wx(rd, f'({rx(rd)} & 0x{mask:x}ULL) | 0x{val:x}ULL')}")
            adrp_base.pop(rd, None)
            continue
        if m in ("neg", "negs"):
            rd = ins.reg_name(ops[0].reg)
            is32 = reg_is_w(rd)
            b = op_val(ins, ops[1], is32)
            if m == "negs":
                sz = "32" if is32 else "64"
                body.append(f"    {{ uint{sz}_t b_ = {b}, r_ = 0 - b_; lift27_set_nzcv_sub{sz}(0, b_, r_, &N, &Z, &C, &V); {wx(rd, 'r_')} }}")
            else:
                body.append(f"    {wx(rd, f'0ULL - ({b})')}")
            adrp_base.pop(rd, None)
            continue

        # Logical / shifts / bitfield / extend / mul / div
        if m in ("and", "ands", "orr", "orn", "eor", "eon", "bic", "bics"):
            rd = ins.reg_name(ops[0].reg)
            is32 = reg_is_w(rd)
            a = rx(ins.reg_name(ops[1].reg), is32)
            b = op_val(ins, ops[2], is32)
            expr = {
                "and": f"({a}) & ({b})", "ands": f"({a}) & ({b})",
                "orr": f"({a}) | ({b})", "orn": f"({a}) | ~({b})",
                "eor": f"({a}) ^ ({b})", "eon": f"({a}) ^ ~({b})",
                "bic": f"({a}) & ~({b})", "bics": f"({a}) & ~({b})",
            }[m]
            if m in ("ands", "bics"):
                sz = "32" if is32 else "64"
                body.append(f"    {{ uint{sz}_t r_ = ({expr}); lift27_set_nzcv_log{sz}(r_, &N, &Z, &C, &V); {wx(rd, 'r_')} }}")
            else:
                body.append(f"    {wx(rd, expr)}")
            adrp_base.pop(rd, None)
            continue
        if m == "mvn":
            rd = ins.reg_name(ops[0].reg)
            is32 = reg_is_w(rd)
            body.append(f"    {wx(rd, f'~({op_val(ins, ops[1], is32)})')}")
            adrp_base.pop(rd, None)
            continue
        if m in ("lsl", "lsr", "asr", "ror"):
            rd = ins.reg_name(ops[0].reg)
            is32 = reg_is_w(rd)
            a = rx(ins.reg_name(ops[1].reg), is32)
            sh = op_val(ins, ops[2], is32)
            sz = "32" if is32 else "64"
            sm = "31" if is32 else "63"
            expr = {
                "lsl": f"((uint{sz}_t)({a}) << (({sh}) & {sm}))",
                "lsr": f"((uint{sz}_t)({a}) >> (({sh}) & {sm}))",
                "asr": f"((uint{sz}_t)((int{sz}_t)({a}) >> (({sh}) & {sm})))",
                "ror": f"lift27_ror{sz}({a}, (unsigned)({sh}))",
            }[m]
            body.append(f"    {wx(rd, expr)}")
            adrp_base.pop(rd, None)
            continue
        if m in ("sxtb", "sxth", "sxtw", "uxtb", "uxth"):
            rd = ins.reg_name(ops[0].reg)
            cast = {"sxtb": "(int64_t)(int8_t)", "sxth": "(int64_t)(int16_t)", "sxtw": "(int64_t)(int32_t)",
                    "uxtb": "(uint64_t)(uint8_t)", "uxth": "(uint64_t)(uint16_t)"}[m]
            body.append(f"    {wx(rd, f'{cast}({rx(ins.reg_name(ops[1].reg))})')}")
            adrp_base.pop(rd, None)
            continue
        if m in ("ubfx", "sbfx"):
            rd = ins.reg_name(ops[0].reg)
            is32 = reg_is_w(rd)
            a = rx(ins.reg_name(ops[1].reg), is32)
            lsb, width = ops[2].imm, ops[3].imm
            mask = (1 << width) - 1
            if m == "ubfx":
                body.append(f"    {wx(rd, f'(({a}) >> {lsb}) & 0x{mask:x}ULL')}")
            else:
                sh = 64 - width
                body.append(f"    {wx(rd, f'((int64_t)(({a}) << {64 - lsb - width}) >> {sh})')}")
            adrp_base.pop(rd, None)
            continue
        if m in ("ubfiz", "sbfiz"):
            rd = ins.reg_name(ops[0].reg)
            a = rx(ins.reg_name(ops[1].reg))
            lsb, width = ops[2].imm, ops[3].imm
            mask = (1 << width) - 1
            if m == "ubfiz":
                body.append(f"    {wx(rd, f'(({a}) & 0x{mask:x}ULL) << {lsb}')}")
            else:
                sh = 64 - width
                body.append(f"    {wx(rd, f'(((int64_t)(({a}) << {sh}) >> {sh}) << {lsb})')}")
            adrp_base.pop(rd, None)
            continue
        if m == "bfi":
            rd = ins.reg_name(ops[0].reg)
            a = rx(ins.reg_name(ops[1].reg))
            lsb, width = ops[2].imm, ops[3].imm
            mask = ((1 << width) - 1)
            body.append(f"    {wx(rd, f'({rx(rd)} & ~0x{mask << lsb:x}ULL) | ((({a}) & 0x{mask:x}ULL) << {lsb})')}")
            adrp_base.pop(rd, None)
            continue
        if m == "bfxil":
            rd = ins.reg_name(ops[0].reg)
            a = rx(ins.reg_name(ops[1].reg))
            lsb, width = ops[2].imm, ops[3].imm
            mask = ((1 << width) - 1)
            body.append(f"    {wx(rd, f'({rx(rd)} & ~0x{mask:x}ULL) | ((({a}) >> {lsb}) & 0x{mask:x}ULL)')}")
            adrp_base.pop(rd, None)
            continue
        if m in ("rev", "rev64"):
            rd = ins.reg_name(ops[0].reg)
            a = rx(ins.reg_name(ops[1].reg))
            body.append(f"    {wx(rd, f'__builtin_bswap32((uint32_t){a})' if reg_is_w(rd) else f'__builtin_bswap64({a})')}")
            adrp_base.pop(rd, None)
            continue
        if m == "rev32":
            rd = ins.reg_name(ops[0].reg)
            a = rx(ins.reg_name(ops[1].reg))
            body.append(f"    {wx(rd, f'((uint64_t)__builtin_bswap32((uint32_t)({a} >> 32)) << 32) | __builtin_bswap32((uint32_t){a})')}")
            adrp_base.pop(rd, None)
            continue
        if m == "rev16":
            rd = ins.reg_name(ops[0].reg)
            a = rx(ins.reg_name(ops[1].reg))
            body.append(f"    {wx(rd, f'((({a}) & 0xff00ff00ff00ff00ULL) >> 8) | ((({a}) & 0x00ff00ff00ff00ffULL) << 8)')}")
            adrp_base.pop(rd, None)
            continue
        if m in ("umulh", "smulh"):
            rd = ins.reg_name(ops[0].reg)
            a = rx(ins.reg_name(ops[1].reg))
            b = rx(ins.reg_name(ops[2].reg))
            if m == "umulh":
                body.append(f"    {wx(rd, f'(uint64_t)(((__uint128_t){a} * (__uint128_t){b}) >> 64)')}")
            else:
                body.append(f"    {wx(rd, f'(uint64_t)(((__int128_t)(int64_t){a} * (__int128_t)(int64_t){b}) >> 64)')}")
            adrp_base.pop(rd, None)
            continue
        if m in ("mul", "madd", "msub", "mneg", "umull", "smull", "udiv", "sdiv"):
            rd = ins.reg_name(ops[0].reg)
            is32 = reg_is_w(rd)
            sz = "32" if is32 else "64"
            a = rx(ins.reg_name(ops[1].reg), is32)
            b = rx(ins.reg_name(ops[2].reg), is32)
            if m == "mul":
                body.append(f"    {wx(rd, f'({a}) * ({b})')}")
            elif m == "mneg":
                body.append(f"    {wx(rd, f'0ULL - (({a}) * ({b}))')}")
            elif m == "madd":
                c = rx(ins.reg_name(ops[3].reg), is32)
                body.append(f"    {wx(rd, f'({c}) + (({a}) * ({b}))')}")
            elif m == "msub":
                c = rx(ins.reg_name(ops[3].reg), is32)
                body.append(f"    {wx(rd, f'({c}) - (({a}) * ({b}))')}")
            elif m == "umull":
                body.append(f"    {wx(rd, f'(uint64_t)(uint32_t)({a}) * (uint64_t)(uint32_t)({b})')}")
            elif m == "smull":
                body.append(f"    {wx(rd, f'(uint64_t)((int64_t)(int32_t)({a}) * (int64_t)(int32_t)({b}))')}")
            elif m == "udiv":
                body.append(f"    {wx(rd, f'UDIV{sz}({a}, {b})')}")
            elif m == "sdiv":
                body.append(f"    {wx(rd, f'SDIV{sz}({a}, {b})')}")
            adrp_base.pop(rd, None)
            continue
        if m == "clz":
            rd = ins.reg_name(ops[0].reg)
            rm = ins.reg_name(ops[1].reg)
            if reg_is_w(rd):
                body.append(f"    {wx(rd, f'({rx(rm, True)} ? __builtin_clz((uint32_t){rx(rm, True)}) : 32)')}")
            else:
                body.append(f"    {wx(rd, f'({rx(rm)} ? __builtin_clzll({rx(rm)}) : 64)')}")
            continue
        if m == "rbit":
            rd = ins.reg_name(ops[0].reg)
            body.append(f"    {wx(rd, f'lift27_rbit64({rx(ins.reg_name(ops[1].reg))})')}")
            continue

        # Conditional selects & compares
        if m in ("csel", "csinc", "csinv", "csneg"):
            rd = ins.reg_name(ops[0].reg)
            is32 = reg_is_w(rd)
            a = rx(ins.reg_name(ops[1].reg), is32)
            b = rx(ins.reg_name(ops[2].reg), is32)
            rn_c = ins.reg_name(ops[1].reg)
            rm_c = ins.reg_name(ops[2].reg)
            cc = op_s.split(",")[-1].strip()
            cond = CC_EXPR.get(cc, "0")
            if m == "csel" and rn_c in got_cls and rm_c in got_cls:
                got_cls[rd] = f"(({cond}) ? ({got_cls[rn_c]}) : ({got_cls[rm_c]}))"
                body.append(f"    /* got_cls_sel {rd} */")
                adrp_base.pop(rd, None)
                continue
            alt = {"csel": b, "csinc": f"(({b}) + 1)", "csinv": f"(~({b}))", "csneg": f"(0ULL - ({b}))"}[m]
            body.append(f"    {wx(rd, f'({cond}) ? ({a}) : ({alt})')}")
            got_cls.pop(rd, None)
            adrp_base.pop(rd, None)
            continue
        if m in ("cset", "csetm"):
            rd = ins.reg_name(ops[0].reg)
            cc = op_s.split(",")[-1].strip()
            cond = CC_EXPR.get(cc, "0")
            tv = "~0ULL" if m == "csetm" else "1ULL"
            body.append(f"    {wx(rd, f'({cond}) ? {tv} : 0ULL')}")
            adrp_base.pop(rd, None)
            continue
        if m in ("cinc", "cinv", "cneg"):
            rd = ins.reg_name(ops[0].reg)
            is32 = reg_is_w(rd)
            a = rx(ins.reg_name(ops[1].reg), is32)
            cc = op_s.split(",")[-1].strip()
            cond = CC_EXPR.get(cc, "0")
            alt = {"cinc": f"(({a}) + 1)", "cinv": f"(~({a}))", "cneg": f"(0ULL - ({a}))"}[m]
            body.append(f"    {wx(rd, f'({cond}) ? ({alt}) : ({a})')}")
            adrp_base.pop(rd, None)
            continue
        if m in ("ccmp", "ccmn"):
            rn = ins.reg_name(ops[0].reg)
            is32 = reg_is_w(rn)
            sz = "32" if is32 else "64"
            a = rx(rn, is32)
            b = op_val(ins, ops[1], is32)
            nzcv = ops[2].imm
            cc = op_s.split(",")[-1].strip()
            cond = CC_EXPR.get(cc, "0")
            opch = "-" if m == "ccmp" else "+"
            fn = "lift27_set_nzcv_sub" if m == "ccmp" else "lift27_set_nzcv_add"
            body.append(
                f"    if ({cond}) {{ uint{sz}_t a_={a}, b_={b}, r_=a_{opch}b_; {fn}{sz}(a_,b_,r_,&N,&Z,&C,&V); }} "
                f"else {{ N={(nzcv>>3)&1}; Z={(nzcv>>2)&1}; C={(nzcv>>1)&1}; V={nzcv&1}; }}"
            )
            continue

        # Loads / Stores (GP + FP/Vector)
        if m in ("ldr", "ldur", "ldar", "ldarb", "ldrb", "ldrh", "ldrsb", "ldrsh", "ldrsw"):
            rd = ins.reg_name(ops[0].reg)
            mem = ops[1]
            # Symbolic fold for got_cls (adrp+add GOT class ptr, optionally csel'd)
            if m == "ldr" and mem.type == A.ARM64_OP_MEM and mem.mem.index == 0 and mem.mem.disp == 0 and ins.reg_name(mem.mem.base) in got_cls:
                cexpr = got_cls.pop(ins.reg_name(mem.mem.base))
                body.append(f"    {wx(rd, cexpr)} /* got_cls_ldr */")
                adrp_base.pop(rd, None)
                continue
            # Symbolic fold for adrp+ldr/ldrsw OR adrp+add+ldr const float/double
            if m in ("ldr", "ldrsw") and mem.type == A.ARM64_OP_MEM and mem.mem.index == 0 and mem.mem.disp == 0 and ins.reg_name(mem.mem.base) in const_addr:
                vi = vreg_idx(rd)
                caddr = const_addr[ins.reg_name(mem.mem.base)]
                if vi is not None:
                    raw = read_bytes_safe(ver, caddr, 16 if rd.startswith("q") else (8 if rd.startswith("d") else 4))
                    if rd.startswith("q"):
                        lo, hi = struct.unpack("<QQ", raw)
                        body.append(f"    VR[{vi}][0] = 0x{lo:x}ULL; VR[{vi}][1] = 0x{hi:x}ULL;")
                    elif rd.startswith("d"):
                        lo = struct.unpack("<Q", raw[:8])[0]
                        body.append(f"    VR[{vi}][0] = 0x{lo:x}ULL; VR[{vi}][1] = 0ULL; /* {struct.unpack('<d', raw[:8])[0]!r} */")
                    else:
                        lo = struct.unpack("<I", raw[:4])[0]
                        body.append(f"    VR[{vi}][0] = 0x{lo:x}ULL; VR[{vi}][1] = 0ULL;")
                    continue
            if m in ("ldr", "ldrsw") and mem.type == A.ARM64_OP_MEM and mem.mem.index == 0 and ins.reg_name(mem.mem.base) in adrp_base:
                addr = adrp_base[ins.reg_name(mem.mem.base)] + mem.mem.disp
                sym, sec = a2s_info(ver, addr)
                vi = vreg_idx(rd)
                if vi is not None and ("const" in sec or "literal" in sec):
                    raw = read_bytes_safe(ver, addr, 16 if rd.startswith("q") else (8 if rd.startswith("d") else 4))
                    if rd.startswith("q"):
                        lo, hi = struct.unpack("<QQ", raw)
                        body.append(f"    VR[{vi}][0] = 0x{lo:x}ULL; VR[{vi}][1] = 0x{hi:x}ULL;")
                    elif rd.startswith("d"):
                        lo = struct.unpack("<Q", raw[:8])[0]
                        body.append(f"    VR[{vi}][0] = 0x{lo:x}ULL; VR[{vi}][1] = 0ULL; /* {struct.unpack('<d', raw[:8])[0]!r} */")
                    else:
                        lo = struct.unpack("<I", raw[:4])[0]
                        body.append(f"    VR[{vi}][0] = 0x{lo:x}ULL; VR[{vi}][1] = 0ULL;")
                    continue
                if vi is None and sym and sym != "?":
                    orig_sym = sym
                    if sym.startswith("_ptr."):
                        sym = sym[5:]
                    if sym.startswith("OBJC_CLASS_$_") or sym.startswith("_OBJC_CLASS_$_"):
                        cn = sym.split("OBJC_CLASS_$_", 1)[1]
                        body.append(f"    {wx(rd, f'(uint64_t)CLS(LIFT27_CLS, {idx(clss, cls_i, cn)})')}")
                        adrp_base.pop(rd, None)
                        continue
                    if sym.startswith("OBJC_IVAR_$_") or sym.startswith("_OBJC_IVAR_$_"):
                        ivn = sym.split("OBJC_IVAR_$_", 1)[1]
                        body.append(f"    {wx(rd, f'(uint64_t)IVOFF(LIFT27_IVS, {idx(ivs, iv_i, ivn)})')}")
                        adrp_base.pop(rd, None)
                        continue
                    if sym in ("___stack_chk_guard", "__stack_chk_guard"):
                        body.append(f"    {wx(rd, '(uint64_t)&lift27_guard_cell')}")
                        adrp_base.pop(rd, None)
                        continue
                    if "selrefs" in sec:
                        sel = read_cstr(ver, read_u64(ver, addr))
                        body.append(f"    {wx(rd, f'(uint64_t)SEL(LIFT27_SELS, {idx(sels, sel_i, sel)})')}")
                        adrp_base.pop(rd, None)
                        continue
                    if "got" in sec or "nl_symbol_ptr" in sec or orig_sym.startswith("_ptr."):
                        body.append(f"    {wx(rd, f'(uint64_t)GSYM(LIFT27_GSYM, {idx(gsyms, gsym_i, sym)})')}")
                        adrp_base.pop(rd, None)
                        continue
            # Regular load (avoid double-applying pre-index disp after writeback!)
            if ins.writeback and mem.mem.disp != 0:
                emit_writeback(ins, mem)
                ea = rx(ins.reg_name(mem.mem.base))
            else:
                ea = mem_addr(ins, mem)
            vi = vreg_idx(rd)
            if vi is not None:
                if rd.startswith("q"):
                    body.append(f"    {{ uint64_t a_ = {ea}; VR[{vi}][0] = LD64(a_); VR[{vi}][1] = LD64(a_ + 8); }}")
                elif rd.startswith("d"):
                    body.append(f"    VR[{vi}][0] = LD64({ea}); VR[{vi}][1] = 0ULL;")
                elif rd.startswith("s"):
                    body.append(f"    VR[{vi}][0] = LD32({ea}); VR[{vi}][1] = 0ULL;")
                else:
                    body.append(f"    VR[{vi}][0] = LD64({ea}); VR[{vi}][1] = 0ULL;")
            else:
                if m in ("ldrb", "ldarb"):
                    body.append(f"    {wx(rd, f'LD8({ea})')}")
                elif m == "ldrsb":
                    body.append(f"    {wx(rd, f'(int64_t)(int8_t)LD8({ea})')}")
                elif m == "ldrh":
                    body.append(f"    {wx(rd, f'LD16({ea})')}")
                elif m == "ldrsh":
                    body.append(f"    {wx(rd, f'(int64_t)(int16_t)LD16({ea})')}")
                elif m == "ldrsw":
                    body.append(f"    {wx(rd, f'(int64_t)(int32_t)LD32({ea})')}")
                elif reg_is_w(rd):
                    body.append(f"    {wx(rd, f'LD32({ea})')}")
                else:
                    body.append(f"    {wx(rd, f'LD64({ea})')}")
                adrp_base.pop(rd, None)
            handle_post_index(ins, 1)
            continue

        if m in ("str", "stur", "stlr", "strb", "strh"):
            rd = ins.reg_name(ops[0].reg)
            mem = ops[1]
            if ins.writeback and mem.mem.disp != 0:
                emit_writeback(ins, mem)
                ea = rx(ins.reg_name(mem.mem.base))
            else:
                ea = mem_addr(ins, mem)
            vi = vreg_idx(rd)
            if vi is not None:
                if rd.startswith("q"):
                    body.append(f"    {{ uint64_t a_ = {ea}; ST64(a_, VR[{vi}][0]); ST64(a_ + 8, VR[{vi}][1]); }}")
                elif rd.startswith("d"):
                    body.append(f"    ST64({ea}, VR[{vi}][0]);")
                elif rd.startswith("s"):
                    body.append(f"    ST32({ea}, VR[{vi}][0]);")
                else:
                    body.append(f"    ST64({ea}, VR[{vi}][0]);")
            else:
                if m == "strb":
                    body.append(f"    ST8({ea}, {rx(rd)});")
                elif m == "strh":
                    body.append(f"    ST16({ea}, {rx(rd)});")
                elif reg_is_w(rd):
                    body.append(f"    ST32({ea}, {rx(rd)});")
                else:
                    body.append(f"    ST64({ea}, {rx(rd)});")
            handle_post_index(ins, 1)
            continue

        if m in ("ldp", "stp"):
            r1, r2 = ins.reg_name(ops[0].reg), ins.reg_name(ops[1].reg)
            mem = ops[2]
            if ins.writeback and mem.mem.disp != 0:
                emit_writeback(ins, mem)
                ea = rx(ins.reg_name(mem.mem.base))
            else:
                ea = mem_addr(ins, mem)
            v1 = vreg_idx(r1)
            if v1 is not None:
                v2 = vreg_idx(r2)
                if r1.startswith("q"):
                    if m == "ldp":
                        body.append(f"    {{ uint64_t a_ = {ea}; VR[{v1}][0] = LD64(a_); VR[{v1}][1] = LD64(a_+8); VR[{v2}][0] = LD64(a_+16); VR[{v2}][1] = LD64(a_+24); }}")
                    else:
                        body.append(f"    {{ uint64_t a_ = {ea}; ST64(a_, VR[{v1}][0]); ST64(a_+8, VR[{v1}][1]); ST64(a_+16, VR[{v2}][0]); ST64(a_+24, VR[{v2}][1]); }}")
                elif r1.startswith("s"):
                    if m == "ldp":
                        body.append(f"    {{ uint64_t a_ = {ea}; VR[{v1}][0] = LD32(a_); VR[{v1}][1] = 0; VR[{v2}][0] = LD32(a_+4); VR[{v2}][1] = 0; }}")
                    else:
                        body.append(f"    {{ uint64_t a_ = {ea}; ST32(a_, VR[{v1}][0]); ST32(a_+4, VR[{v2}][0]); }}")
                else:
                    if m == "ldp":
                        body.append(f"    {{ uint64_t a_ = {ea}; VR[{v1}][0] = LD64(a_); VR[{v1}][1] = 0; VR[{v2}][0] = LD64(a_+8); VR[{v2}][1] = 0; }}")
                    else:
                        body.append(f"    {{ uint64_t a_ = {ea}; ST64(a_, VR[{v1}][0]); ST64(a_+8, VR[{v2}][0]); }}")
            else:
                sz = 4 if reg_is_w(r1) else 8
                fn = "LD" if m == "ldp" else "ST"
                if m == "ldp":
                    body.append(f"    {{ uint64_t a_ = {ea}; {wx(r1, f'{fn}{sz*8}(a_)')} {wx(r2, f'{fn}{sz*8}(a_ + {sz})')} }}")
                    adrp_base.pop(r1, None)
                    adrp_base.pop(r2, None)
                else:
                    body.append(f"    {{ uint64_t a_ = {ea}; {fn}{sz*8}(a_, {rx(r1)}); {fn}{sz*8}(a_ + {sz}, {rx(r2)}); }}")
            handle_post_index(ins, 2)
            continue

        # Floating point scalar & basic NEON 2d
        if m == "fmov":
            r0 = ins.reg_name(ops[0].reg)
            v0 = vreg_idx(r0)
            if ops[1].type == A.ARM64_OP_FP:
                val = ops[1].fp
                body.append(f"    {wd_f32(r0, repr(val)) if is_f32(r0) else wd_f64(r0, repr(val))}")
            elif v0 is not None:
                r1 = ins.reg_name(ops[1].reg)
                v1 = vreg_idx(r1)
                if v1 is not None:
                    body.append(f"    VR[{v0}][0] = VR[{v1}][0]; VR[{v0}][1] = 0ULL;")
                else:
                    body.append(f"    VR[{v0}][0] = {rx(r1, is_f32(r0))}; VR[{v0}][1] = 0ULL;")
            else:
                r1 = ins.reg_name(ops[1].reg)
                body.append(f"    {wx(r0, f'VR[{vreg_idx(r1)}][0]')}")
                adrp_base.pop(r0, None)
            continue

        if m in ("fadd", "fsub", "fmul", "fdiv", "fmin", "fmax", "fminnm", "fmaxnm", "fabd"):
            r0, r1, r2 = ins.reg_name(ops[0].reg), ins.reg_name(ops[1].reg), ins.reg_name(ops[2].reg)
            is_2d = ".2d" in op_s
            if is_2d:
                v0, v1, v2 = vreg_idx(r0), vreg_idx(r1), vreg_idx(r2)
                for lane in (0, 1):
                    a, b = f"FD(VR[{v1}][{lane}])", f"FD(VR[{v2}][{lane}])"
                    expr = {
                        "fadd": f"{a} + {b}", "fsub": f"{a} - {b}", "fmul": f"{a} * {b}", "fdiv": f"{a} / {b}",
                        "fmin": f"FMIN_({a}, {b})", "fmax": f"FMAX_({a}, {b})",
                        "fminnm": f"FMINNM_({a}, {b})", "fmaxnm": f"FMAXNM_({a}, {b})",
                        "fabd": f"fabs({a} - {b})",
                    }[m]
                    body.append(f"    VR[{v0}][{lane}] = DB({expr});")
                continue
            s = is_f32(r0)
            a = rd_f32(r1) if s else rd_f64(r1)
            b = rd_f32(r2) if s else rd_f64(r2)
            expr = {
                "fadd": f"{a} + {b}", "fsub": f"{a} - {b}", "fmul": f"{a} * {b}", "fdiv": f"{a} / {b}",
                "fmin": f"FMIN_({a}, {b})", "fmax": f"FMAX_({a}, {b})",
                "fminnm": f"FMINNM_({a}, {b})", "fmaxnm": f"FMAXNM_({a}, {b})",
                "fabd": f"fabs({a} - {b})",
            }[m]
            body.append(f"    {wd_f32(r0, expr) if s else wd_f64(r0, expr)}")
            continue

        if m in ("fmadd", "fmsub", "fnmsub"):
            r0, r1, r2, r3 = [ins.reg_name(ops[k].reg) for k in range(4)]
            a, b, c = rd_f64(r1), rd_f64(r2), rd_f64(r3)
            expr = {"fmadd": f"FMA_({a}, {b}, {c})", "fmsub": f"FMA_(-({a}), {b}, {c})", "fnmsub": f"FMA_({a}, {b}, -({c}))"}[m]
            body.append(f"    {wd_f64(r0, expr)}")
            continue

        if m in ("fabs", "fneg", "fsqrt", "frinta", "frintm", "frintp", "frintz", "frintn"):
            r0, r1 = ins.reg_name(ops[0].reg), ins.reg_name(ops[1].reg)
            s = is_f32(r0)
            a = rd_f32(r1) if s else rd_f64(r1)
            expr = {
                "fabs": f"fabs({a})", "fneg": f"-({a})", "fsqrt": f"sqrt({a})",
                "frinta": f"round({a})", "frintm": f"floor({a})", "frintp": f"ceil({a})",
                "frintz": f"trunc({a})", "frintn": f"rint({a})",
            }[m]
            body.append(f"    {wd_f32(r0, expr) if s else wd_f64(r0, expr)}")
            continue

        if m in ("fcvt", "fcvtzs", "fcvtzu", "scvtf", "ucvtf"):
            r0, r1 = ins.reg_name(ops[0].reg), ins.reg_name(ops[1].reg)
            if m == "fcvt":
                body.append(f"    {wd_f32(r0, rd_f64(r1)) if is_f32(r0) else wd_f64(r0, rd_f32(r1))}")
            elif m == "fcvtzs":
                src = rd_f32(r1) if is_f32(r1) else rd_f64(r1)
                body.append(f"    {wx(r0, f'CVTS32({src})' if reg_is_w(r0) else f'CVTS64({src})')}")
            elif m == "fcvtzu":
                src = rd_f32(r1) if is_f32(r1) else rd_f64(r1)
                body.append(f"    {wx(r0, f'CVTU64({src})')}")
            elif m == "scvtf":
                val = f"(double)(int32_t){rx(r1, True)}" if reg_is_w(r1) else f"(double)(int64_t){rx(r1)}"
                body.append(f"    {wd_f32(r0, val) if is_f32(r0) else wd_f64(r0, val)}")
            else:
                val = f"(double)(uint32_t){rx(r1, True)}" if reg_is_w(r1) else f"(double){rx(r1)}"
                body.append(f"    {wd_f32(r0, val) if is_f32(r0) else wd_f64(r0, val)}")
            continue

        if m in ("fcmp", "fcmpe"):
            r0 = ins.reg_name(ops[0].reg)
            a = rd_f32(r0) if is_f32(r0) else rd_f64(r0)
            if ops[1].type == A.ARM64_OP_FP:
                b = repr(float(ops[1].fp))
            elif ops[1].type == A.ARM64_OP_IMM:
                b = "0.0"
            else:
                r1 = ins.reg_name(ops[1].reg)
                b = rd_f32(r1) if is_f32(r1) else rd_f64(r1)
            body.append(f"    FCMP({a}, {b});")
            continue

        if m in ("fccmp", "fccmpe"):
            r0 = ins.reg_name(ops[0].reg)
            a = rd_f32(r0) if is_f32(r0) else rd_f64(r0)
            r1 = ins.reg_name(ops[1].reg)
            b = rd_f32(r1) if is_f32(r1) else rd_f64(r1)
            nzcv = ops[2].imm
            cc = op_s.split(",")[-1].strip()
            cond = CC_EXPR.get(cc, "0")
            body.append(
                f"    if ({cond}) {{ FCMP({a}, {b}); }} "
                f"else {{ N={(nzcv>>3)&1}; Z={(nzcv>>2)&1}; C={(nzcv>>1)&1}; V={nzcv&1}; }}"
            )
            continue

        if m == "brk":
            body.append(f"    /* brk {op_s} */ __builtin_trap();")
            continue

        if m == "fcsel":
            r0, r1, r2 = ins.reg_name(ops[0].reg), ins.reg_name(ops[1].reg), ins.reg_name(ops[2].reg)
            cc = op_s.split(",")[-1].strip()
            cond = CC_EXPR.get(cc, "0")
            body.append(f"    VR[{vreg_idx(r0)}][0] = ({cond}) ? VR[{vreg_idx(r1)}][0] : VR[{vreg_idx(r2)}][0]; VR[{vreg_idx(r0)}][1] = 0ULL;")
            continue

        if m == "movi":
            v0 = vreg_idx(ins.reg_name(ops[0].reg))
            imm = ops[1].imm if len(ops) > 1 and ops[1].type == A.ARM64_OP_IMM else 0
            body.append(f"    VR[{v0}][0] = 0x{imm:x}ULL; VR[{v0}][1] = 0x{imm:x}ULL;")
            continue

        if m == "dup":
            v0 = vreg_idx(ins.reg_name(ops[0].reg))
            v1 = vreg_idx(ins.reg_name(ops[1].reg))
            if v1 is not None:
                body.append(f"    VR[{v0}][0] = VR[{v1}][0]; VR[{v0}][1] = VR[{v1}][0];")
            else:
                val = rx(ins.reg_name(ops[1].reg))
                body.append(f"    VR[{v0}][0] = {val}; VR[{v0}][1] = {val};")
            continue

        # Branches
        if m == "b" and len(ops) == 1 and ops[0].type == A.ARM64_OP_IMM:
            t = ops[0].imm
            if start <= t < end:
                body.append(f"    goto L_{t:x};")
            else:
                tn = resolve_call_target(ver, t)
                arc = resolve_arc_call(tn)
                if tn.startswith("msgSend:"):
                    sel = tn[8:]
                    k = infer_call_kind(pos, tn)
                    body.append(f"    X[1] = (uint64_t)SEL(LIFT27_SELS, {idx(sels, sel_i, sel)}); CALLMSG({k});")
                elif tn == "_objc_msgSendSuper2":
                    k = infer_call_kind(pos, "msgSendSuper2")
                    body.append(f"    CALLSUPER({k});")
                elif arc:
                    mac, arg, has_ret = arc
                    body.append(f"    {'X[0] = (uint64_t)' if has_ret else ''}{mac}({arg});")
                elif tn:
                    k = infer_call_kind(pos, tn)
                    body.append(f"    CALLFN(LIFT27_GSYM, {idx(gsyms, gsym_i, tn)}, {k});")
                else:
                    body.append(f"    /* tail-call 0x{t:x} */")
                if ret_kind == "v":
                    body.append("    return;")
                elif ret_kind == "d":
                    body.append("    return FD(VR[0][0]);")
                elif ret_kind == "rect":
                    body.append("    return (Lift27Rect){ FD(VR[0][0]), FD(VR[1][0]), FD(VR[2][0]), FD(VR[3][0]) };")
                elif ret_kind == "size":
                    body.append("    return (Lift27Size){ FD(VR[0][0]), FD(VR[1][0]) };")
                elif ret_kind == "point":
                    body.append("    return (Lift27Point){ FD(VR[0][0]), FD(VR[1][0]) };")
                elif ret_kind == "insets":
                    body.append("    return (Lift27Insets){ FD(VR[0][0]), FD(VR[1][0]), FD(VR[2][0]), FD(VR[3][0]) };")
                elif ret_kind.startswith("sret"):
                    body.append(f"    return *(Lift27SRet{ret_kind[4:]} *)(uintptr_t)X[8];")
                else:
                    body.append("    return X[0];")
            continue

        if m.startswith("b."):
            cc = m[2:]
            t = ops[0].imm
            if start <= t < end:
                body.append(f"    if ({CC_EXPR.get(cc, '0')}) goto L_{t:x};")
            else:
                warnings.append(f"out-of-range {m} 0x{t:x}")
                body.append(f"    /* WARNING: out-of-range {m} 0x{t:x} */")
            continue

        if m in ("cbz", "cbnz"):
            rn = ins.reg_name(ops[0].reg)
            t = ops[1].imm
            opch = "==" if m == "cbz" else "!="
            body.append(f"    if ({rx(rn)} {opch} 0ULL) goto L_{t:x};")
            continue

        if m in ("tbz", "tbnz"):
            rn = ins.reg_name(ops[0].reg)
            bit = ops[1].imm
            t = ops[2].imm
            opch = "==" if m == "tbz" else "!="
            body.append(f"    if ((({rx(rn)} >> {bit}) & 1ULL) {opch} 0ULL) goto L_{t:x};")
            continue

        # Calls
        if m == "bl" and ops[0].type == A.ARM64_OP_IMM:
            t = ops[0].imm
            tn = resolve_call_target(ver, t)
            arc = resolve_arc_call(tn)
            if arc:
                mac, arg, has_ret = arc
                body.append(f"    {'X[0] = (uint64_t)' if has_ret else ''}{mac}({arg});")
            elif tn == "_objc_storeStrong":
                body.append("    RT_STORESTRONG((void **)(uintptr_t)X[0], (void *)(uintptr_t)X[1]);")
            elif tn == "_objc_enumerationMutation":
                body.append("    RT_ENUMMUT((void *)(uintptr_t)X[0]);")
            elif tn == "___stack_chk_fail":
                body.append("    STACKFAIL();")
            elif tn == "_objc_msgSendSuper2":
                k = infer_call_kind(pos, "msgSendSuper2")
                body.append(f"    CALLSUPER({k});")
            elif tn.startswith("msgSend:"):
                sel = tn[8:]
                k = infer_call_kind(pos, tn)
                body.append(f"    X[1] = (uint64_t)SEL(LIFT27_SELS, {idx(sels, sel_i, sel)}); CALLMSG({k});")
            elif tn:
                k = infer_call_kind(pos, tn)
                body.append(f"    CALLFN(LIFT27_GSYM, {idx(gsyms, gsym_i, tn)}, {k});")
            else:
                k = infer_call_kind(pos, f"sub_{t:x}")
                body.append(f"    CALLFN(LIFT27_GSYM, {idx(gsyms, gsym_i, f'_sub_{t:x}')}, {k}); /* 0x{t:x} */")
            # Clear ONLY caller-saved registers (x0..x18, x30); preserve callee-saved x19..x28 across bl!
            for r in list(adrp_base):
                if r in ("x30", "lr") or (r.startswith("x") and int(r[1:]) < 19):
                    adrp_base.pop(r, None)
            for r in list(const_addr):
                if r in ("x30", "lr") or (r.startswith("x") and int(r[1:]) < 19):
                    const_addr.pop(r, None)
            continue

        if m == "blr":
            rn = ins.reg_name(ops[0].reg)
            k = infer_call_kind(pos, "indirect")
            body.append(f"    CALLPTR(LIFT27_CALLRAW({rx(rn)}), {k});")
            for r in list(adrp_base):
                if r in ("x30", "lr") or (r.startswith("x") and int(r[1:]) < 19):
                    adrp_base.pop(r, None)
            continue

        if m in ("blraa", "blrab"):
            rn = ins.reg_name(ops[0].reg)
            rm = ins.reg_name(ops[1].reg)
            k = infer_call_kind(pos, "indirect")
            mac = "LIFT27_CALLPTR_IA" if m == "blraa" else "LIFT27_CALLPTR_IB"
            body.append(f"    CALLPTR({mac}({rx(rn)}, {rx(rm)}), {k});")
            for r in list(adrp_base):
                if r in ("x30", "lr") or (r.startswith("x") and int(r[1:]) < 19):
                    adrp_base.pop(r, None)
            continue

        if m in ("blraaz", "blrabz"):
            rn = ins.reg_name(ops[0].reg)
            k = infer_call_kind(pos, "indirect")
            mac = "LIFT27_CALLPTR_IA" if m == "blraaz" else "LIFT27_CALLPTR_IB"
            body.append(f"    CALLPTR({mac}({rx(rn)}, 0ULL), {k});")
            for r in list(adrp_base):
                if r in ("x30", "lr") or (r.startswith("x") and int(r[1:]) < 19):
                    adrp_base.pop(r, None)
            continue

        if m in ("br", "braa", "brab", "braaz", "brabz"):
            # Indirect switch jump table emitted as a direct C switch over resolved target labels.
            rn = ins.reg_name(ops[0].reg)
            jt_targets = []
            for back in range(1, min(pos + 1, 10)):
                pi = insns[pos - back]
                if pi.mnemonic in ("adr", "adrp") and len(pi.operands) == 2:
                    tbase = int(pi.operands[1].imm)
                    # Scan up to 64 consecutive jump entries pointing within [start, end)
                    for k in range(64):
                        raw = read_bytes_safe(ver, tbase + k * 4, 4)
                        if not raw or len(raw) < 4:
                            break
                        off = struct.unpack("<i", raw)[0]
                        cand = (tbase + off) & 0xffffffffffffffff
                        if start <= cand < end:
                            jt_targets.append((cand, k))
                        else:
                            break
                    break
            if jt_targets:
                body.append(f"    switch ({rx(rn)}) {{")
                for cand, _ in jt_targets:
                    labels.add(cand)
                    body.append(f"    case 0x{cand:x}ULL: goto L_{cand:x};")
                body.append("    default: break; }")
                continue
            warnings.append(f"0x{ins.address:x}: {m} {op_s} (unresolved jump table)")
            body.append(f"    /* UNLIFTED 0x{ins.address:x}: {m} {op_s} */")
            continue

        warnings.append(f"0x{ins.address:x}: {m} {op_s}")
        body.append(f"    /* UNLIFTED 0x{ins.address:x}: {m} {op_s} */")

    # Function signature
    c_ret = {
        "v": "void", "x": "uint64_t", "d": "double",
        "point": "Lift27Point", "size": "Lift27Size", "rect": "Lift27Rect", "insets": "Lift27Insets",
        "sret24": "Lift27SRet24", "sret32": "Lift27SRet32", "sret48": "Lift27SRet48",
        "sret64": "Lift27SRet64", "sret80": "Lift27SRet80",
    }[ret_kind]
    c_params = []
    xi = di = 0
    inits = []
    for k in sig:
        if k == "x":
            c_params.append(f"uint64_t a{xi}")
            inits.append(f"X[{xi}] = a{xi};")
            xi += 1
        elif k == "d":
            c_params.append(f"double f{di}")
            inits.append(f"VR[{di}][0] = DB(f{di}); VR[{di}][1] = 0ULL;")
            di += 1

    def c_arr(name, items):
        if not items:
            return f"static const char *const {name}[1] = {{ 0 }};"
        vals = ", ".join(f'"{c_esc(x)}"' for x in items)
        return f"static const char *const {name}[] = {{ {vals} }};"

    header = "liftest27.h" if host_mode else "liftdev27.h"
    out = [
        f"// Auto-generated by a2c27.py from iPadOS {ver} @ 0x{start:x}..0x{end:x} ({len(insns)} insns, {len(warnings)} unlifted)",
        f'#include "{header}"',
        "",
        c_arr(f"{cname}_sels", sels),
        c_arr(f"{cname}_cls", clss),
        c_arr(f"{cname}_ivs", ivs),
        c_arr(f"{cname}_gsym", gsyms),
        c_arr(f"{cname}_cfs", cfstrs),
        "#define LIFT27_SELS " + f"{cname}_sels",
        "#define LIFT27_CLS " + f"{cname}_cls",
        "#define LIFT27_IVS " + f"{cname}_ivs",
        "#define LIFT27_GSYM " + f"{cname}_gsym",
        "#define LIFT27_CFS " + f"{cname}_cfs",
        "",
        f"const char *{cname}_preflight(void) {{ return LIFT27_PREFLIGHT({cname}_gsym, {cname}_cls, {cname}_ivs); }}",
        "",
        f"{c_ret} {cname}({', '.join(c_params) if c_params else 'void'}) {{",
        "    uint64_t X[32] = {0}; uint64_t VR[32][2] = {{0}};",
        "    int N = 0, Z = 0, C = 0, V = 0;",
        "    uint8_t stk_[16384]; LIFT27_STKINIT(stk_);",
        "    X[31] = (uint64_t)(uintptr_t)(stk_ + sizeof(stk_) - 256);",
        "    LIFT27_ENTRY();",
        "    " + " ".join(inits),
    ]
    out.extend(body)
    if ret_kind == "v":
        out.append("    return;")
    elif ret_kind == "d":
        out.append("    return FD(VR[0][0]);")
    elif ret_kind == "point":
        out.append("    return (Lift27Point){ FD(VR[0][0]), FD(VR[1][0]) };")
    elif ret_kind == "size":
        out.append("    return (Lift27Size){ FD(VR[0][0]), FD(VR[1][0]) };")
    elif ret_kind == "rect":
        out.append("    return (Lift27Rect){ FD(VR[0][0]), FD(VR[1][0]), FD(VR[2][0]), FD(VR[3][0]) };")
    elif ret_kind == "insets":
        out.append("    return (Lift27Insets){ FD(VR[0][0]), FD(VR[1][0]), FD(VR[2][0]), FD(VR[3][0]) };")
    elif ret_kind.startswith("sret"):
        out.append(f"    return *(Lift27SRet{ret_kind[4:]} *)(uintptr_t)X[8];")
    else:
        out.append("    return X[0];")
    out.extend([
        "}",
        "#undef LIFT27_SELS",
        "#undef LIFT27_CLS",
        "#undef LIFT27_IVS",
        "#undef LIFT27_GSYM",
        "#undef LIFT27_CFS",
    ])
    save_memo()
    return "\n".join(out)


def verify_lifted_c(src: str, name: str = "") -> list:
    """Static hygiene gate run by generators: rejects UNLIFTED, raw 27.3.1 pointers,
    unfolded adrp+add/ldr dereferences, legacy LIFT27_CALLPTR(x, 0, 0) bugs, and double-offset pre-index writes."""
    errs = []
    adrp_regs = set()
    for ln_no, ln in enumerate(src.splitlines(), 1):
        if "UNLIFTED" in ln:
            errs.append(f"{name}:{ln_no}: {ln.strip()}")
        m_raw = re.search(r'\b0x([12][0-9a-f]{8})ULL\b', ln)
        if m_raw and int(m_raw.group(1), 16) >= 0x180000000 and "/* adrp" not in ln:
            errs.append(f"{name}:{ln_no}: raw 27.3.1 pointer: {ln.strip()}")
        m_adrp = re.search(r'/\* adrp ([xw]\d+) \*/', ln)
        if m_adrp:
            adrp_regs.add(m_adrp.group(1).replace("w", "x"))
            continue
        # Detect unfolded adrp+add or adrp+ldr consuming an adrp register
        if adrp_regs:
            for r in list(adrp_regs):
                ri = r[1:]
                if re.search(rf'\bX\[{ri}\]\s*=\s*\(uint64_t\)\(X\[{ri}\]\s*\+\s*\(\d+LL\)\)', ln):
                    errs.append(f"{name}:{ln_no}: unfolded adrp+add on {r}: {ln.strip()}")
                    adrp_regs.discard(r)
                elif re.search(rf'(?:LD|ST)\d+\(\(?X\[{ri}\]', ln):
                    errs.append(f"{name}:{ln_no}: unfolded adrp+mem on {r}: {ln.strip()}")
                    adrp_regs.discard(r)
                elif re.search(rf'\bX\[{ri}\]\s*=', ln):
                    adrp_regs.discard(r)
        if ln.strip() == "}":
            adrp_regs.clear()
        if "LIFT27_CALLPTR(" in ln:
            errs.append(f"{name}:{ln_no}: legacy LIFT27_CALLPTR(p,0,0) PAC bug: {ln.strip()}")
        if re.search(r'X\[31\]\s*=\s*.*-\s*\(\d+LL\).*ST\d+\(\(X\[31\]\s*\+\s*\(-\d+LL\)', ln):
            errs.append(f"{name}:{ln_no}: pre-index double offset: {ln.strip()}")
    return errs


def discover_blocks(ver: str, start: int, end: int) -> list:
    """Auto-discover __NSConcreteStackBlock invoke target VAs referenced from [start, end)."""
    code = read_bytes_safe(ver, start, end - start)
    insns = list(MD.disasm(code, start))
    adrp_map = {}
    found = []
    for ins in insns:
        m = ins.mnemonic
        if m == "adrp":
            adrp_map[ins.reg_name(ins.operands[0].reg)] = decode_adrp_val(ins)
        elif m == "add" and len(ins.operands) == 3 and ins.operands[2].type == A.ARM64_OP_IMM:
            rn = ins.reg_name(ins.operands[1].reg)
            if rn in adrp_map:
                addr = adrp_map[rn] + ins.operands[2].imm
                if abs(addr - start) < 0x10000 and not (start <= addr < end):
                    sym, sec = a2s_info(ver, addr)
                    if not sec and addr % 4 == 0:
                        if addr not in found:
                            found.append(addr)
                adrp_map.pop(ins.reg_name(ins.operands[0].reg), None)
    return found


def main():
    ap = argparse.ArgumentParser(description="a2c27 ARM64(e) -> C static recompiler")
    ap.add_argument("ver", choices=["160", "162", "2731"])
    ap.add_argument("start", help="start hex VA")
    ap.add_argument("end", help="end hex VA (exclusive)")
    ap.add_argument("cname", help="output C function name")
    ap.add_argument("sig", help="comma-separated arg kinds: x,d")
    ap.add_argument("--ret", default="x", choices=[
        "v", "x", "d", "point", "size", "rect", "insets",
        "sret24", "sret32", "sret48", "sret64", "sret80",
    ])
    ap.add_argument("--kinds", default="", help="override sel=kind,...")
    ap.add_argument("--host", action="store_true", help="emit with liftest27.h for host Unicorn testing")
    args = ap.parse_args()

    ko = {}
    if args.kinds:
        for pair in args.kinds.split(","):
            if "=" in pair:
                k, v = pair.split("=", 1)
                ko[k.strip()] = v.strip()
    sig = [s.strip() for s in args.sig.split(",") if s.strip()]
    print(emit_func(args.ver, int(args.start, 16), int(args.end, 16), args.cname, sig, args.ret, ko, args.host))


if __name__ == "__main__":
    main()
