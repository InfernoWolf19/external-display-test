#!/usr/bin/env python3
"""Expanded ARC lifetime linter for Backport27.

Under -fobjc-arc, a plain C function taking `id self` retains on entry and releases on exit.
When installed as a `dealloc` or `.cxx_destruct` IMP, that release hits a freed object.
This linter scans all .c/.m/.x/.xm files under the given directory and verifies:
  1. Every function named *dealloc* / *cxx_destruct* (case-insensitive) declares its receiver __unsafe_unretained.
  2. Every function passed as an IMP for @selector(dealloc), @selector(.cxx_destruct),
     sel_registerName("dealloc"), or sel_registerName(".cxx_destruct") to class_addMethod,
     class_replaceMethod, BP27_AddMethod, or BP27_ReplaceMethod declares its receiver __unsafe_unretained.
"""
import os, re, sys

FUNC_NAME_RE = re.compile(
    r"^\s*(?:static\s+)?void\s+([A-Za-z0-9_]*(?:[Dd]ealloc|[Cc]xx_?[Dd]estruct)[A-Za-z0-9_]*)\s*\(([^,)]+)",
    re.MULTILINE,
)
IMP_REG_RE = re.compile(
    r"(?:class_addMethod|class_replaceMethod|BP27_AddMethod|BP27_ReplaceMethod)\s*\("
    r"[^,]+,\s*(?:@selector\(\s*(dealloc|\.cxx_destruct)\s*\)|sel_registerName\(\s*\"(dealloc|\.cxx_destruct)\"\s*\))\s*,"
    r"\s*(?:\(\s*IMP\s*\)\s*)?&?([A-Za-z_][A-Za-z0-9_]*)"
)
ANY_FUNC_DEF_RE = re.compile(
    r"^\s*(?:static\s+)?void\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(([^,)]+)",
    re.MULTILINE,
)
OBJ_PARAM_RE = re.compile(r"\b(id|[A-Z][A-Za-z0-9_]*\s*\*)\b")


def is_bad_receiver(param: str) -> bool:
    if "__unsafe_unretained" in param:
        return False
    return bool(OBJ_PARAM_RE.search(param))


def scan(root: str) -> int:
    errors = []
    defs = {}
    reg_targets = []
    for dirpath, _, filenames in os.walk(root):
        if "/.theos" in dirpath or "/packages" in dirpath:
            continue
        for fn in sorted(filenames):
            if not fn.endswith((".m", ".x", ".xm", ".mm")):
                continue
            path = os.path.join(dirpath, fn)
            text = open(path, encoding="utf-8", errors="replace").read()
            for m in ANY_FUNC_DEF_RE.finditer(text):
                line = text.count("\n", 0, m.start()) + 1
                defs.setdefault(m.group(1), []).append((path, line, m.group(2).strip()))
            for m in FUNC_NAME_RE.finditer(text):
                name, param = m.group(1), m.group(2).strip()
                if is_bad_receiver(param):
                    line = text.count("\n", 0, m.start()) + 1
                    errors.append(f"{path}:{line}: {name}({param}, ...) missing __unsafe_unretained")
            for m in IMP_REG_RE.finditer(text):
                sel = m.group(1) or m.group(2)
                imp = m.group(3)
                line = text.count("\n", 0, m.start()) + 1
                reg_targets.append((path, line, sel, imp))

    for path, line, sel, imp in reg_targets:
        for dpath, dline, param in defs.get(imp, []):
            if is_bad_receiver(param):
                errors.append(
                    f"{dpath}:{dline}: {imp}({param}, ...) registered for [{sel}] at {path}:{line} missing __unsafe_unretained"
                )

    SUPER_REC_RE = re.compile(
        r"struct\s+objc_super\s+\w+\s*=\s*\{[^}]*class_getSuperclass\s*\(\s*(?:object_getClass\s*\(\s*self\s*\)|\[\s*self\s+class\s*\])"
    )
    for dirpath, _, filenames in os.walk(root):
        if "/.theos" in dirpath or "/packages" in dirpath:
            continue
        for fn in sorted(filenames):
            if not fn.endswith((".m", ".x", ".xm", ".mm")):
                continue
            path = os.path.join(dirpath, fn)
            text = open(path, encoding="utf-8", errors="replace").read()
            for m in SUPER_REC_RE.finditer(text):
                line = text.count("\n", 0, m.start()) + 1
                errors.append(
                    f"{path}:{line}: objc_super uses dynamic class_getSuperclass(self) (infinite recursion on subclasses); cache class_getSuperclass(installedClass) at hook time"
                )

    if errors:
        for e in sorted(set(errors)):
            print(e)
        print(f"dealloc/cxx_destruct lint: {len(set(errors))} error(s)")
        return 1
    print("dealloc/cxx_destruct lint: ok")
    return 0


if __name__ == "__main__":
    target = sys.argv[1] if len(sys.argv) > 1 else "."
    sys.exit(scan(target))
