#!/usr/bin/env python3
"""emu_lib27.py - Dyld Shared Cache reader & symbol/selector/CFString resolver for iPadOS 16.0, 16.2, and 27.3.1.

Supports 27.3.1's NewFormatTLVs / Slide v5 (81 subcaches) by delegating address translation to `ipsw dsc`.
All outputs are cached locally under <analysis>/a2c_cache/.
"""
import os, re, struct, subprocess

ANALYSIS = os.environ.get("BP27_ANALYSIS_DIR", "/Users/infernowolf19/Downloads/stage-manager/analysis")
IPSW = os.path.join(ANALYSIS, "tools", "ipsw")
DSC = {
    "160": os.path.join(ANALYSIS, "dsc160/com.apple.dyld/dyld_shared_cache_arm64e"),
    "162": os.path.join(ANALYSIS, "dsc162/20C65__iPad14,3_4_5_6/dyld_shared_cache_arm64e"),
    "2731": os.path.join(ANALYSIS, "dsc2731/24C101__iPad14,3_4_5_6/dyld_shared_cache_arm64e"),
}
CACHE_DIR = os.path.join(ANALYSIS, "a2c_cache")
os.makedirs(CACHE_DIR, exist_ok=True)


def strip_ptr(val: int) -> int:
    """Strip arm64e PAC / dyld chained-fixup high bits to yield a raw DSC virtual address."""
    return val & 0x0000000FFFFFFFFF


def dump_bytes(ver: str, addr: int, size: int) -> bytes:
    """Read `size` bytes starting at unslid virtual address `addr` from DSC `ver`."""
    addr = strip_ptr(addr)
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


def read_u64(ver: str, addr: int) -> int:
    return struct.unpack("<Q", dump_bytes(ver, addr, 8))[0]


def read_cstr(ver: str, addr: int, max_len: int = 256) -> str:
    addr = strip_ptr(addr)
    pg = addr & ~0xfff
    buf = dump_bytes(ver, pg, 0x1000)
    off = addr - pg
    end = buf.find(b"\x00", off)
    if end >= 0:
        return buf[off:min(end, off + max_len)].decode("utf-8", "replace")
    raw = dump_bytes(ver, addr, max_len)
    z = raw.find(b"\x00")
    return (raw[:z] if z >= 0 else raw).decode("utf-8", "replace")


def read_sel(ver: str, selref_addr: int) -> str:
    return read_cstr(ver, read_u64(ver, selref_addr))


def read_cfstr(ver: str, cfstr_addr: int) -> str:
    # __NSCFConstantString layout: isa(8), flags(8), ptr(8), len(8)
    raw = dump_bytes(ver, cfstr_addr, 32)
    _, flags, ptr, length = struct.unpack("<QQQQ", raw)
    ptr = strip_ptr(ptr)
    if length == 0 or length > 4096:
        return ""
    if flags & 0x10:  # UTF-16
        return dump_bytes(ver, ptr, length * 2).decode("utf-16-le", "replace")
    return dump_bytes(ver, ptr, length).decode("utf-8", "replace")


def a2s(ver: str, addr: int) -> str:
    addr = strip_ptr(addr)
    proc = subprocess.run([IPSW, "dsc", "a2s", DSC[ver], hex(addr)], capture_output=True, text=True)
    txt = proc.stdout + proc.stderr
    m = re.search(r"0x[0-9a-f]+:\s+([-+]\[[^\]]*\]|\S+)", txt)
    return m.group(1) if m else ""


def disass_func(ver: str, vaddr: int) -> str:
    vaddr = strip_ptr(vaddr)
    proc = subprocess.run(
        [IPSW, "dsc", "disass", DSC[ver], "--vaddr", hex(vaddr), "--quiet"],
        capture_output=True, text=True, check=True,
    )
    return proc.stdout


if __name__ == "__main__":
    import sys
    ver = sys.argv[1]
    addr = int(sys.argv[2], 16)
    print("a2s:", a2s(ver, addr))
    print("bytes:", dump_bytes(ver, addr, 16).hex())
