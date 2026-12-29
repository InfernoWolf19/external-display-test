#!/usr/bin/env python3
"""emu_lib27.py - Dyld Shared Cache reader, Slide v5 pointer resolver, symbol/selector/CFString
annotator, and Unicorn equivalence helper for iPadOS 16.0, 16.2, and 27.3.1.

Supports:
  - 16.0 (20A8372) & 16.2 (20C65) standard arm64e DSCs.
  - 27.3.1 (24C101) NewFormatTLVs / Slide v5 (81 subcaches) chained-fixup pointers:
    base = 0x180000000, rebase targets stored in low 32-36 bits with `next` stride in bits 51..62.

All raw page reads and symbol lookups are cached under <BP27_ANALYSIS_DIR>/a2c_cache/.
"""
import json
import os
import re
import struct
import subprocess

ANALYSIS = os.environ.get("BP27_ANALYSIS_DIR", "/Users/infernowolf19/Downloads/stage-manager/analysis")
IPSW = os.path.join(ANALYSIS, "tools", "ipsw")
DSC = {
    "160": os.path.join(ANALYSIS, "dsc160/com.apple.dyld/dyld_shared_cache_arm64e"),
    "162": os.path.join(ANALYSIS, "dsc162/20C65__iPad14,3_4_5_6/dyld_shared_cache_arm64e"),
    "2731": os.path.join(ANALYSIS, "dsc2731/24C101__iPad14,3_4_5_6/dyld_shared_cache_arm64e"),
}
DSC_BASE = {
    "160": 0x180000000,
    "162": 0x180000000,
    "2731": 0x180000000,
}
CACHE_DIR = os.path.join(ANALYSIS, "a2c_cache")
MEMO_PATH = os.path.join(CACHE_DIR, "a2c27_memo.json")
os.makedirs(CACHE_DIR, exist_ok=True)

_MEMO = None


def _load_memo() -> dict:
    global _MEMO
    if _MEMO is None:
        if os.path.exists(MEMO_PATH):
            try:
                _MEMO = json.load(open(MEMO_PATH))
            except Exception:
                _MEMO = {}
        else:
            _MEMO = {}
    return _MEMO


def save_memo() -> None:
    if os.environ.get("BP27_NO_SAVE_MEMO") == "1":
        return
    if _MEMO is not None:
        tmp = f"{MEMO_PATH}.{os.getpid()}.tmp"
        with open(tmp, "w") as f:
            json.dump(_MEMO, f)
        os.replace(tmp, MEMO_PATH)


def strip_ptr(val: int) -> int:
    """Strip arm64e PAC / dyld chained-fixup high bits to yield raw low 36 bits."""
    return val & 0x0000000FFFFFFFFF


def resolve_dsc_ptr(ver: str, val: int) -> int:
    """Resolve an encoded DSC pointer (PAC / chained-fixup v5) to an unslid VM address.

    In 27.3.1 Slide v5:
      - Unauthenticated rebase: 0x00NN_0000_XXXXXXXX  -> DSC_BASE + (val & 0xffffffff)
      - Authenticated rebase:   0x80NN_XXXX_XXXXXXXX  -> DSC_BASE + (val & 0xffffffff)
        (when low36 already sits inside [0x180000000, 0x380000000), return it directly).
    """
    if val == 0:
        return 0
    low36 = val & 0x0000000FFFFFFFFF
    if 0x180000000 <= low36 < 0x380000000:
        return low36
    base = DSC_BASE.get(ver, 0x180000000)
    if ver == "2731":
        # Chained fixup target offset relative to cache base (0x180000000).
        if (val >> 32) != 0 and (val & 0xFFFFFFFF) != 0:
            cand = base + (val & 0xFFFFFFFF)
            if 0x180000000 <= cand < 0x380000000:
                return cand
    return low36


def dump_bytes(ver: str, addr: int, size: int) -> bytes:
    """Read `size` bytes starting at unslid virtual address `addr` from DSC `ver`."""
    addr = resolve_dsc_ptr(ver, addr)
    fn = os.path.join(CACHE_DIR, "%s_%x_%x.bin" % (ver, addr, size))
    if os.path.exists(fn):
        return open(fn, "rb").read()
    out = subprocess.run(
        [IPSW, "dsc", "dump", DSC[ver], hex(addr), "--size", str(size)],
        capture_output=True, text=True, check=True,
    ).stdout
    data = bytearray()
    for ln in out.splitlines():
        m = re.match(r"^[0-9a-f]{16}:\s+([0-9a-f ]+?)\s*\|", ln)
        if m:
            data += bytes.fromhex(m.group(1).replace(" ", ""))
    if len(data) != size:
        raise RuntimeError("short read %s@0x%x+%d: got %d" % (ver, addr, size, len(data)))
    open(fn, "wb").write(bytes(data))
    return bytes(data)


def read_bytes_safe(ver: str, addr: int, size: int) -> bytes:
    """Read `size` bytes even when spanning page boundaries."""
    addr = resolve_dsc_ptr(ver, addr)
    out = bytearray()
    while len(out) < size:
        cur = addr + len(out)
        pg = cur & ~0xfff
        off = cur - pg
        take = min(0x1000 - off, size - len(out))
        buf = dump_bytes(ver, pg, 0x1000)
        out += buf[off:off + take]
    return bytes(out)


def read_u64(ver: str, addr: int) -> int:
    return struct.unpack("<Q", read_bytes_safe(ver, addr, 8))[0]


def read_u32(ver: str, addr: int) -> int:
    return struct.unpack("<I", read_bytes_safe(ver, addr, 4))[0]


def read_f64(ver: str, addr: int) -> float:
    return struct.unpack("<d", read_bytes_safe(ver, addr, 8))[0]


def read_cstr(ver: str, addr: int, max_len: int = 512) -> str:
    addr = resolve_dsc_ptr(ver, addr)
    if addr == 0:
        return ""
    out = bytearray()
    while len(out) < max_len:
        cur = addr + len(out)
        pg = cur & ~0xfff
        off = cur - pg
        buf = dump_bytes(ver, pg, 0x1000)
        end = buf.find(b"\x00", off)
        if end >= 0:
            out += buf[off:min(end, off + (max_len - len(out)))]
            break
        out += buf[off:]
    return out.decode("utf-8", "replace")


def read_sel(ver: str, selref_addr: int) -> str:
    raw = read_u64(ver, selref_addr)
    return read_cstr(ver, resolve_dsc_ptr(ver, raw))


def read_cfstr(ver: str, cfstr_addr: int) -> str:
    """Decode __NSCFConstantString in 16.0, 16.2, and 27.3.1 (handles Slide v5 chained fixups)."""
    cfstr_addr = resolve_dsc_ptr(ver, cfstr_addr)
    raw = read_bytes_safe(ver, cfstr_addr, 32)
    _, flags, ptr, length = struct.unpack("<QQQQ", raw)
    ptr = resolve_dsc_ptr(ver, ptr)
    if ptr == 0 or length == 0 or length > 4096:
        return ""
    if flags & 0x10:  # UTF-16
        return read_bytes_safe(ver, ptr, length * 2).decode("utf-16-le", "replace")
    return read_bytes_safe(ver, ptr, length).decode("utf-8", "replace")


def a2s_info(ver: str, addr: int) -> tuple:
    """Return (symbol, section) for `addr`, memoized in a2c27_memo.json."""
    addr = resolve_dsc_ptr(ver, addr)
    memo = _load_memo()
    k = "a2sx:%s:%x" % (ver, addr)
    if k in memo:
        return tuple(memo[k])
    proc = subprocess.run([IPSW, "dsc", "a2s", DSC[ver], hex(addr)], capture_output=True, text=True)
    txt = proc.stdout + proc.stderr
    m = re.search(r"0x[0-9a-f]+:\s+([-+]\[[^\]]*\]|\S+)", txt)
    sym = m.group(1) if m else ""
    m2 = re.search(r"section=(\S+)", txt)
    sec = m2.group(1) if m2 else ""
    if sec.endswith("__bss") and sym in ("", "?") and (addr & 0xfff) > 0:
        for back in range(8, min(0x100, addr & 0xfff) + 1, 8):
            s2, sc2 = a2s_info(ver, addr - back)
            if s2 and s2 != "?" and sc2.endswith("__bss"):
                sym = s2
                break
    memo[k] = [sym, sec]
    return (sym, sec)


def a2s(ver: str, addr: int) -> str:
    return a2s_info(ver, addr)[0]


def disass_func(ver: str, vaddr: int) -> str:
    vaddr = resolve_dsc_ptr(ver, vaddr)
    proc = subprocess.run(
        [IPSW, "dsc", "disass", DSC[ver], "--vaddr", hex(vaddr), "--quiet"],
        capture_output=True, text=True, check=True,
    )
    return proc.stdout


def find_func_range(ver: str, vaddr: int) -> tuple:
    """Return (start_va, end_va_exclusive) for the function containing `vaddr` via `ipsw dsc disass`."""
    import capstone
    vaddr = resolve_dsc_ptr(ver, vaddr)
    txt = disass_func(ver, vaddr)
    addrs = []
    for ln in txt.splitlines():
        m = re.match(r"^\s*(0x[0-9a-f]+):", ln)
        if m:
            addrs.append(int(m.group(1), 16))
    if not addrs:
        raise RuntimeError(f"no disassembly for {ver}@0x{vaddr:x}")
    return (min(addrs), max(addrs) + 4)


def is_stub_island_msgSend(ver: str, target: int):
    """If `target` is an objc_msgSend$ selector stub island (16.0 selref or 27.3.1 direct cstr), return selector."""
    import capstone
    md = capstone.Cs(capstone.CS_ARCH_ARM64, capstone.CS_MODE_ARM)
    target = resolve_dsc_ptr(ver, target)
    try:
        page = dump_bytes(ver, target & ~0xfff, 0x1000)
        off = target & 0xfff
        ins = list(md.disasm(page[off:off + 20], target))
    except Exception:
        return None
    if len(ins) >= 2 and ins[0].mnemonic == "adrp" and ins[0].op_str.startswith("x1,"):
        pg = int(ins[0].op_str.split("#")[1], 16)
        if ins[1].mnemonic == "add" and ins[1].op_str.startswith("x1,"):
            o = int(ins[1].op_str.split("#")[-1], 0)
            s = read_cstr(ver, pg + o, 256)
            if s:
                return s
        elif ins[1].mnemonic == "ldr" and ins[1].op_str.startswith("x1,"):
            m = re.search(r"#(0x[0-9a-f]+|\d+)\]", ins[1].op_str)
            ref = pg + (int(m.group(1), 0) if m else 0)
            try:
                s = read_sel(ver, ref)
                if s:
                    return s
            except Exception:
                return None
    return None


def resolve_call_target(ver: str, target: int) -> str:
    """Resolve a branch target to 'msgSend:<sel>', runtime symbol, or '' (memoized)."""
    import capstone
    target = resolve_dsc_ptr(ver, target)
    memo = _load_memo()
    k = "stub:%s:%x" % (ver, target)
    if k in memo:
        return memo[k]
    sel = is_stub_island_msgSend(ver, target)
    if sel:
        r = "msgSend:" + sel
        memo[k] = r
        return r
    r = ""
    try:
        md = capstone.Cs(capstone.CS_ARCH_ARM64, capstone.CS_MODE_ARM)
        page = dump_bytes(ver, target & ~0xfff, 0x1000)
        off = target & 0xfff
        ins = list(md.disasm(page[off:off + 20], target))
        if len(ins) >= 3 and ins[0].mnemonic == "adrp" and ins[0].op_str.startswith("x16,") and ins[1].mnemonic == "add" and ins[2].mnemonic == "br":
            pg = int(ins[0].op_str.split("#")[1], 16)
            o = int(ins[1].op_str.split("#")[-1], 0)
            r = a2s(ver, pg + o)
        elif len(ins) >= 4 and ins[0].mnemonic == "adrp" and ins[0].op_str.startswith("x17,") and ins[1].mnemonic == "add" and ins[2].mnemonic == "ldr" and ins[3].mnemonic in ("braa", "brab", "br"):
            pg = int(ins[0].op_str.split("#")[1], 16)
            o = int(ins[1].op_str.split("#")[-1], 0)
            slot = pg + o
            sym = a2s(ver, slot)
            if sym.startswith("_ptr."):
                sym = sym[5:]
            if not sym or sym == "?":
                raw = read_u64(ver, slot)
                sym = a2s(ver, resolve_dsc_ptr(ver, raw))
            r = sym
        elif len(ins) >= 2 and ins[0].mnemonic == "adrp" and ins[0].op_str.startswith("x16,") and ins[1].mnemonic == "ldr":
            m = re.search(r"#(0x[0-9a-f]+|\d+)\]", ins[1].op_str)
            pg = int(ins[0].op_str.split("#")[1], 16)
            slot = pg + (int(m.group(1), 0) if m else 0)
            r = a2s(ver, slot)
    except Exception:
        pass
    if r.startswith("_ptr."):
        r = r[5:]
    if not r or r == "?":
        sym = a2s(ver, target)
        if sym.startswith("_ptr."):
            sym = sym[5:]
        r = "" if sym == "?" else sym
    memo[k] = r
    return r


if __name__ == "__main__":
    import sys
    if len(sys.argv) < 3:
        print("usage: emu_lib27.py <160|162|2731> <hex-addr> [cfstr|sel|cstr|a2s|stub]")
        sys.exit(2)
    ver = sys.argv[1]
    addr = int(sys.argv[2], 16)
    mode = sys.argv[3] if len(sys.argv) > 3 else "a2s"
    if mode == "cfstr":
        print(repr(read_cfstr(ver, addr)))
    elif mode == "sel":
        print(repr(read_sel(ver, addr)))
    elif mode == "cstr":
        print(repr(read_cstr(ver, addr)))
    elif mode == "stub":
        print(repr(resolve_call_target(ver, addr)))
    else:
        print("a2s:", a2s_info(ver, addr))
        print("bytes:", read_bytes_safe(ver, addr, 16).hex())
    save_memo()
