#!/usr/bin/env python3
"""scrub_unsafe_lifted.py - Quarantines any lifted function across BP27*.gen.c that contains:
  1. ANY raw 27.3.1 const_addr pointer (caused SIGSEGV in Wave4 on iPadOS 16.0 e467516!), OR
  2. ANY gsym proven absent on iPadOS 16.0 (20A8372) from live Backport27.log preflight output.
Also updates each matching specs/LIFTS/*_manifest.json and removes orphaned block closures."""
import json
import os
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent.parent
LIFTED = ROOT / "WindowManager" / "Lifted"
LIFTS = ROOT / "specs" / "LIFTS"

MISSING_160_GSYMS = {
    "_SBWindowingItemFrameMake",
    "_SBDisplayItemDescendingZOrderComparator",
    "__SBWindowControlsAnalyticsLogAction",
    "_SBFloatingConfigurationIsStashed",
    "_SBLaunchAngelFallbackLeafIcon",
    "_SBReachabilityGestureShouldActivateFromEdge",
    "_STUIBackgroundActivityIdentifiersForStyleOverrides",
    "_CAFrameRateRangeMake",
    "_NSIntersectionRange",
    "_OUTLINED_FUNCTION_0",
    "_OUTLINED_FUNCTION_2",
    "_SBSwitcherShelfPresentationAttributesMake",
    "_NSRequestConcreteImplementation",
    "__SBPIPContentViewPaddingWhileStashed",
}

FORCE_QUARANTINE = {
    # Left dangling adrp page 0x26bba9000ULL in X[2] due to old got_cls matching __objc_doubleobj.
    "bp27_blkwrap_SBFluidSwitcherViewController__blurItemContainer_blurParameters_withAnimationUpdateMode",
    # Nested-struct ABI mismatch (old substring check matched inner CGRect/CGSize/CGPoint).
    "bp27_w2_SBFullScreenToHomeIconZoomSwitcherModifier_presentationAttributesForShelf",
    "bp27_full_SBFluidSwitcherItemContainer_initialDiffuseShadowParameters",
    "bp27_full_SBFluidSwitcherItemContainer_initialRimShadowParameters",
    "bp27_wave5_SBTopAffordanceViewController_updateWindowControlsLayout",
    "bp27_ext2_SBAppPlatterDragPreview_diffuseShadowParameters",
    "bp27_ext2_SBAppPlatterDragPreview_rimShadowParameters",
    "bp27_ext2_SBAppPlatterDragPreview_setDiffuseShadowParameters",
    "bp27_ext2_SBAppPlatterDragPreview_setRimShadowParameters",
    "bp27_ext2_SBDefaultImplementationsSwitcherModifier_presentationAttributesForShelf",
    # Pointer-to-struct args previously mis-parsed as by-value HFA structs.
    "bp27_full_SBFluidSwitcherItemContainer_scrollViewWillEndDragging_withVelocity_targetContentOffset",
    "bp27_ext_SBTransientOverlayScenePresenter__getContentScale_translation_fromRect_entity",
    # Passes 32-bit float (s0) to CALayer.setShadowOpacity: (liftdev27.h passes double d0).
    "bp27_ext2_SBAppPlatterDragPreview__updateShadowView",
    # Returns raw 27.3.1 struct-field pointer self+472 (caught by Unicorn proof on ext10).
    "bp27_ext10_SBStatusBarStateAggregator__statusBarData",
    # Raw 27.3.1 weak-ivar offset after [super init] / inside block wrapper.
    "bp27_blkwrap_SBFluidSwitcherViewController_beginHidingAppLayout_forReason",
    "bp27_ext10_SBTraitsSceneParticipantDelegate_initWithSceneHandle",
    # 16.0 returns 32-bit float (s0), while lifted wrapper returns double (d0).
    "bp27_ext14_SBDisplayBrightnessController_brightnessLevel",
    "bp27_ext15_SBKeyboardBrightnessController_brightnessLevel",
    # Class-specific missing 16.0 selectors (caught by live Backport27.log + per-class 16.0 hierarchy audit).
    "bp27_full_SBFluidSwitcherViewController_loadView",
    "bp27_ext11_SBTraitsEmbeddedDisplayPipelineManager__isBacklightOn",
    "bp27_ext21_SBRevealContinuousExposeStripOverflowRootSwitcherModifier_transitionChildModifierForMainTransitionEvent_activeGestureModifier",
}

PAIRS = [
    ("BP27Wave2Lift.gen.c", "wave2_manifest.json"),
    ("BP27Wave3Lift.gen.c", "wave3_manifest.json"),
    ("BP27Wave4Lift.gen.c", "wave4_manifest.json"),
    ("BP27Wave5Lift.gen.c", "wave5_manifest.json"),
    ("BP27Wave7Lift.gen.c", "wave7_manifest.json"),
    ("BP27Wave8Lift.gen.c", "wave8_manifest.json"),
    ("BP27FullLift.gen.c",  "full_manifest.json"),
    ("BP27BigLift.gen.c",   "big_manifest.json"),
    ("BP27BlockLift.gen.c", "blocks_manifest.json"),
    ("BP27ExtLift.gen.c",   "ext_manifest.json"),
    ("BP27Ext2Lift.gen.c",  "ext2_manifest.json"),
    ("BP27Ext3Lift.gen.c",  "ext3_manifest.json"),
    ("BP27Ext4Lift.gen.c",  "ext4_manifest.json"),
    ("BP27Ext5Lift.gen.c",  "ext5_manifest.json"),
    ("BP27Ext6Lift.gen.c",  "ext6_manifest.json"),
    ("BP27Ext7Lift.gen.c",  "ext7_manifest.json"),
    ("BP27Ext8Lift.gen.c",  "ext8_manifest.json"),
    ("BP27Ext9Lift.gen.c",  "ext9_manifest.json"),
    ("BP27Ext10Lift.gen.c", "ext10_manifest.json"),
    ("BP27Ext11Lift.gen.c", "ext11_manifest.json"),
    ("BP27Ext12Lift.gen.c", "ext12_manifest.json"),
    ("BP27Ext13Lift.gen.c", "ext13_manifest.json"),
    ("BP27Ext14Lift.gen.c", "ext14_manifest.json"),
    ("BP27Ext15Lift.gen.c", "ext15_manifest.json"),
    ("BP27Ext16Lift.gen.c", "ext16_manifest.json"),
    ("BP27Ext17Lift.gen.c", "ext17_manifest.json"),
    ("BP27Ext18Lift.gen.c", "ext18_manifest.json"),
    ("BP27Ext19Lift.gen.c", "ext19_manifest.json"),
    ("BP27Ext20Lift.gen.c", "ext20_manifest.json"),
    ("BP27Ext21Lift.gen.c", "ext21_manifest.json"),
    ("BP27Ext22Lift.gen.c", "ext22_manifest.json"),
    ("BP27Ext23Lift.gen.c", "ext23_manifest.json"),
]


sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import deep_safety_audit as dsa


def _extract_bad_cnames(src: str) -> set:
    bad = set()
    bodies = {}
    for m in re.finditer(r"^(?:uint64_t|void|double|Lift27\w+) (bp27_\w+)\(.*?\n\}", src, re.M | re.S):
        fn, body = m.group(1), m.group(0)
        bodies[fn] = body
        if fn in FORCE_QUARANTINE or "/* const_addr" in body:
            bad.add(fn)
            continue
        # Reject raw 27.3.1 ivar offsets (incl. post-CALLSUPER, post-CALLMSG obj, and block closures) + CFG-escaped ADRP.
        if not fn.startswith("bp27_blk_") and (dsa.find_raw_self_offset(fn, body) or dsa.check_adrp_dangling(fn, body)):
            bad.add(fn)
    missing_sels = dsa.get_missing_160_sels()
    for m in re.finditer(r"^static const char \*const (bp27_\w+)_sels\[\] = \{ (.*?) \};", src, re.M):
        fn, items = m.group(1), m.group(2)
        for sn in re.findall(r'"([^"]+)"', items):
            if sn in missing_sels:
                bad.add(fn)
    # Propagate bad block closures (bp27_b2_*) to any parent wrapper referencing them!
    bad_blks = {fn for fn in bad if fn.startswith("bp27_b2_")}
    if bad_blks:
        for fn, body in bodies.items():
            if any(f"LIFT27_FNADDR({b})" in body for b in bad_blks):
                bad.add(fn)
    for m in re.finditer(r"^static const char \*const (bp27_\w+)_gsym\[\] = \{ (.*?) \};", src, re.M):
        fn, items = m.group(1), m.group(2)
        for gn in re.findall(r'"([^"]+)"', items):
            if gn in MISSING_160_GSYMS:
                bad.add(fn)
    return bad


def _remove_funcs(src: str, bad: set) -> str:
    if not bad:
        return src
    lines = src.splitlines()
    out = []
    skip_until_undef = None
    for ln in lines:
        if skip_until_undef is not None:
            if ln.strip() == "#undef LIFT27_CFS":
                skip_until_undef = None
            continue
        m_arr = re.match(r"^(?:static const char \*const |const char \*)(bp27_\w+?)_(?:sels|cls|ivs|gsym|cfs|preflight)\b", ln)
        if m_arr and m_arr.group(1) in bad:
            if "_gsym" in ln or "_cfs" in ln or "_sels" in ln or "_cls" in ln or "_ivs" in ln:
                # Only enter full-block skip on _sels/_cls/_ivs/_gsym/_cfs; end at #undef LIFT27_CFS
                skip_until_undef = m_arr.group(1)
            while out and out[-1].startswith("// 0x"):
                out.pop()
            continue
        if any(f"{fn}_preflight()" in ln for fn in bad):
            continue
        out.append(ln)
    return "\n".join(out) + "\n"


def _prune_orphan_blocks(src: str) -> tuple:
    """In BP27BlockLift.gen.c, remove any bp27_b2_* closure no longer referenced by any surviving parent."""
    refs = set(re.findall(r"LIFT27_FNADDR\((bp27_b2_[0-9a-f]+)\)", src))
    defs = set(re.findall(r"^(?:uint64_t|void|double|Lift27\w+) (bp27_b2_[0-9a-f]+)\(", src, re.M))
    orphans = defs - refs
    if orphans:
        src = _remove_funcs(src, orphans)
    # Also drop unused static BP27BlockDesc declarations
    drefs = set(re.findall(r"&(bp27_d2_[0-9a-f]+)\b", src))
    lines = []
    dropped_d = 0
    for ln in src.splitlines():
        md = re.match(r"^static const BP27BlockDesc (bp27_d2_[0-9a-f]+)\b", ln)
        if md and md.group(1) not in drefs:
            dropped_d += 1
            continue
        lines.append(ln)
    return "\n".join(lines) + "\n", len(orphans), dropped_d


def main():
    total_removed = 0
    for gen_name, man_name in PAIRS:
        gp = LIFTED / gen_name
        mp = LIFTS / man_name
        src = gp.read_text()
        bad = _extract_bad_cnames(src)
        if not bad:
            print(f"  {gen_name:30s}: clean (0 removed)")
            continue
        # If a block closure itself was bad, also remove any parent referencing it.
        bad_blks = {fn for fn in bad if fn.startswith("bp27_b2_")}
        if bad_blks:
            for m in re.finditer(r"^(?:uint64_t|void|double|Lift27\w+) (bp27_\w+)\(.*?\n\}", src, re.M | re.S):
                fn, body = m.group(1), m.group(0)
                if any(f"LIFT27_FNADDR({b})" in body for b in bad_blks):
                    bad.add(fn)
        cleaned = _remove_funcs(src, bad)
        nb = nd = 0
        if gen_name == "BP27BlockLift.gen.c":
            cleaned, nb, nd = _prune_orphan_blocks(cleaned)
        gp.write_text(cleaned)
        if mp.exists():
            items = json.loads(mp.read_text())
            kept = [it for it in items if it["cname"] not in bad]
            mp.write_text(json.dumps(kept, indent=2) + "\n")
            total_removed += len(items) - len(kept)
            print(f"  {gen_name:30s}: removed {len(bad)} fn(s) (manifest {len(items)}->{len(kept)}, orphan_blk={nb}, orphan_desc={nd})")
        else:
            print(f"  {gen_name:30s}: removed {len(bad)} fn(s)")
    print(f"TOTAL manifest entries quarantined: {total_removed}")


if __name__ == "__main__":
    main()
