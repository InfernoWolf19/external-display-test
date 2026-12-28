#!/usr/bin/env python3
"""stub_resolver.py - Fast selector/symbol annotator for iPadOS 27.3.1 (and 16.0) dyld shared caches.

Decodes 27.3.1 stub islands directly:
  - adrp x1, #pg ; add x1, x1, #off ; b _objc_msgSend   -> msgSend:<cstr>
  - adrp x1, #pg ; ldr x1, [x1, #off] ; ...             -> msgSend:<selref>
  - adrp x16, #pg ; add x16, x16, #off ; br x16         -> runtime:<a2s>
"""
import re, sys
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from emu_lib27 import dump_bytes, read_cstr, read_sel, a2s, disass_func, strip_ptr
import capstone

MD = capstone.Cs(capstone.CS_ARCH_ARM64, capstone.CS_MODE_ARM)


def resolve_stub(ver: str, target: int) -> str:
    target = strip_ptr(target)
    try:
        code = dump_bytes(ver, target & ~0xfff, 0x1000)
        off = target & 0xfff
        ins = list(MD.disasm(code[off:off + 24], target))
    except Exception:
        return a2s(ver, target) or ("sub_%x" % target)

    if len(ins) >= 2 and ins[0].mnemonic == "adrp" and ins[0].op_str.startswith("x1,"):
        pg = int(ins[0].op_str.split("#")[1], 16)
        if ins[1].mnemonic == "add" and ins[1].op_str.startswith("x1,"):
            o = int(ins[1].op_str.split("#")[-1], 0)
            sel = read_cstr(ver, pg + o)
            if sel:
                return "msgSend:" + sel
        elif ins[1].mnemonic == "ldr" and ins[1].op_str.startswith("x1,"):
            m = re.search(r"#(0x[0-9a-f]+|\d+)\]", ins[1].op_str)
            ref = pg + (int(m.group(1), 0) if m else 0)
            sel = read_sel(ver, ref)
            if sel:
                return "msgSend:" + sel

    if len(ins) >= 3 and ins[0].mnemonic == "adrp" and ins[0].op_str.startswith("x16,") and ins[1].mnemonic == "add" and ins[2].mnemonic == "br":
        pg = int(ins[0].op_str.split("#")[1], 16)
        o = int(ins[1].op_str.split("#")[-1], 0)
        sym = a2s(ver, pg + o)
        if sym and sym != "?":
            return sym

    sym = a2s(ver, target)
    if sym and sym != "?":
        return sym
    return "sub_%x" % target


def annotate_func(ver: str, vaddr: int) -> str:
    text = disass_func(ver, vaddr)
    out = []
    cache = {}
    for ln in text.splitlines():
        m = re.search(r"\bbl\s+(0x[0-9a-f]+)", ln)
        if m:
            t = int(m.group(1), 16)
            if t not in cache:
                cache[t] = resolve_stub(ver, t)
            ln = f"{ln}   ; {cache[t]}"
        out.append(ln)
    return "\n".join(out)


if __name__ == "__main__":
    ver = sys.argv[1]
    addr = int(sys.argv[2], 16)
    print(annotate_func(ver, addr))
