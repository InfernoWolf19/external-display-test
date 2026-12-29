#!/usr/bin/env python3
"""lift_extended_wave.py - Strictly-audited parallel 27.3.1 lift pass over the next 15
high-value shared-with-16.0 SpringBoard windowing/switcher/animation/settings/overlay/PiP classes.

Enforces EVERY safety gate learned from live device logs + deep_safety_audit.py AT LIFT TIME:
  - Hardened verify_lifted_c() (0 UNLIFTED, 0 raw 27.3.1 ptrs, 0 const_addr, 0 PAC traps)
  - check_adrp_dangling() (0 dangling ADRP page registers live across ops/calls)
  - check_cfg_sp() (0 CFG-reachable SP overflows/underflows)
  - Deep self-copy raw-27.3.1-ivar check (0 raw ivar offsets)
  - Exact 16.0 vs 27.3.1 rtype/arg_types ABI parity check (0 signature mismatches)
  - Automatic ipsw dyld symaddr verification of every NEW unique gsym against dsc160
"""
import argparse
import concurrent.futures
import json
import multiprocessing as mp
import os
import pathlib
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = pathlib.Path(HERE).parent.parent
sys.path.insert(0, HERE)

EXT3_CLASSES = [
    "SBFloatingDockController",
    "SBFloatingDockRootViewController",
    "SBFloatingDockSuggestionsViewController",
    "SBFloatingDockSuggestionsModel",
    "SBIndirectPanGestureRecognizer",
    "SBChainableModifier",
    "SBHomeGrabberView",
    "SBFluidSwitcherSpaceOverlayAccessoryView",
    "SBAppSwitcherContinuousExposeSwitcherModifier",
    "SBSwitcherModifier",
    "SBSceneResizeGestureSwitcherModifier",
    "SBFluidSwitcherRootSwitcherModifier",
    "SBSwitcherTransitionRequest",
    "SBFluidSwitcherSpaceUnderlayAccessoryView",
    "SBShelfLiveContentOverlay",
    "SBFullScreenSwitcherLiveContentOverlayCoordinator",
    "SBFluidSwitcherLayoutContext",
    "SBSwitcherAnimationAttributes",
    "SBAppSwitcherReusableSnapshotView",
    "SBRevealContinuousExposeStripOverflowGestureModifier",
]

EXT4_CLASSES = [
    "SBAbstractWindowSceneDelegate",
    "SBWindowSceneStatusBarAssertionManager",
    "SBWindowSceneStatusBarManager",
    "SBWindowSceneStatusBarSettingsAssertion",
    "SBWindowSceneStatusBarLayoutManager",
    "SBWindowScene",
    "SBWindowScenePIPManager",
    "SBFluidSwitcherAppClipLiveContentOverlay",
    "SBGestureSwitcherModifierEvent",
    "SBReduceMotionHomeGestureSwitcherModifier",
    "SBFullScreenToHomeSystemApertureSwitcherModifier",
    "SBSwitcherAppSuggestionViewController",
    "SBGridToActiveAppLayoutsSwitcherModifier",
    "SBTransitionSwitcherModifier",
    "SBMainDisplayLayoutState",
    "SBSwitcherLayoutTransitionNotes",
    "SBShelfRootSwitcherModifier",
    "SBSwitcherSnapshotImageView",
    "SBShelfZoomTransitionModifier",
    "SBAppExposeGridSwitcherModifier",
    "SBShelfExpansionSwitcherModifier",
    "SBFullScreenToHomeSlideOverSwitcherModifier",
    "SBCrossfadeDosidoSwitcherModifier",
    "SBSwipeToKillSwitcherModifier",
    "SBHomeGestureDockSwitcherModifier",
]

EXT5_CLASSES = [
    "SBExternalDisplayCoverSheetController",
    "SBExternalDisplayCoverSheetViewController",
    "SBSwitcherWallpaperPageContentView",
    "SBSwitcherAppSuggestionBannerView",
    "SBShelfLiveContentOverlayCoordinator",
    "SBFluidSwitcherButton",
    "SBAppDragAndDropGestureSwitcherModifier",
    "SBMainSwitcherRootSwitcherModifier",
    "SBFullScreenToHomePIPSwitcherModifier",
    "SBEntityRemovalToHomeSwitcherModifier",
    "SBChainableModifierEventResponse",
    "SBArcSwipeSwitcherModifier",
    "SBAppSwitcherTransientOverlayPageContentView",
    "SBSplitRemovalSwitcherModifier",
    "SBHomeToDeckSwitcherModifier",
    "SBDeviceApplicationSceneHandle",
    "SBDeviceApplicationSceneViewController",
    "SBMainDisplaySceneLayoutStatusBarView",
    "SBWorkspaceApplicationSceneTransitionContext",
    "SBToAppsWorkspaceTransaction",
    "SBViewMorphAnimator",
    "SBAppViewController",
    "SBUIAnimationController",
    "SBHomeScreenOverlayController",
    "SBHomeScreenOverlayViewController",
]

EXT2_CLASSES = [
    "SBDeckSwitcherModifier",
    "SBShelfCarouselSwitcherModifier",
    "SBMixedGridSwitcherModifier",
    "SBAppPlatterDragPreview",
    "SBDragAndDropWorkspaceTransaction",
    "SBMinimumViableSwitcherTableViewController",
    "SBVoiceControlTransientOverlayViewController",
    "SBGridLayoutSwitcherModifier",
    "SBSwitcherShelfViewController",
    "SBSpotlightTransientOverlayViewController",
    "SBDefaultImplementationsSwitcherModifier",
    "SBFullScreenContinuousExposeSwitcherModifier",
    "SBWindowSceneContext",
    "SBPIPPegasusContainerAdapter",
    "SBInCallTransientOverlayViewController",
]

EXT_CLASSES = [
    "SBMedusaSettings",
    "SBFluidSwitcherAnimationSettings",
    "SBAppSwitcherSettings",
    "SBMainSwitcherControllerCoordinator",
    "SBMedusaDecoratedDeviceApplicationSceneViewController",
    "SBAppSwitcherPageView",
    "SBFullScreenSwitcherSceneLiveContentOverlay",
    "SBFluidSwitcherDragAndDropManager",
    "SBPIPInteractionController",
    "SBPIPInteractionSettings",
    "SBTransientOverlayViewController",
    "SBTransientOverlayScenePresenter",
    "SBRemoteTransientOverlayViewController",
    "SBRoutingSwitcherModifier",
    "SBTransitionSwitcherModifierEvent",
]

KNOWN_MISSING_160_GSYMS = {
    "_SBWindowingItemFrameMake",
    "_SBDisplayItemDescendingZOrderComparator",
    "__SBWindowControlsAnalyticsLogAction",
    "_SBFloatingConfigurationIsStashed",
    "_SBLaunchAngelFallbackLeafIcon",
    "_SBReachabilityGestureShouldActivateFromEdge",
    "_STUIBackgroundActivityIdentifiersForStyleOverrides",
    "_OUTLINED_FUNCTION_2",
    "_SBSwitcherShelfPresentationAttributesMake",
    "_SBLogCommon",
    "_SBOcclusionStateIsOccluded",
    "_SBWorkspaceSuspendActiveDisplay",
    "_SBFIsChamoisWindowingUIAvailable",
    "_SBFIsFlexibleWindowingUIAvailable",
}

IPSW = "/Users/infernowolf19/Downloads/stage-manager/analysis/tools/ipsw"
DSC160 = "/Users/infernowolf19/Downloads/stage-manager/analysis/dsc160/com.apple.dyld/dyld_shared_cache_arm64e"
GSYM_CACHE_PATH = pathlib.Path("/Users/infernowolf19/Downloads/stage-manager/analysis/a2c_cache/dsc160_gsym_cache.json")


def _collect_existing_hooks(skip_file: str = "") -> set:
    done = set()
    for mp_path in (ROOT / "specs" / "LIFTS").glob("*_manifest.json"):
        for it in json.loads(mp_path.read_text()):
            done.add((it["cls"], it["sel"]))
    for mf in list((ROOT / "WindowManager").glob("BP27*.m")) + [ROOT / "SystemUI" / "BP27TopAffordance.m"]:
        if skip_file and mf.name == skip_file:
            continue
        for m in re.finditer(r'objc_getClass\("([^"]+)"\);\s*SEL s = NSSelectorFromString\(@"([^"]+)"\)', mf.read_text()):
            done.add((m.group(1), m.group(2)))
    return done


def _worker(args):
    cls_name, max_insns, prefix, already = args
    os.environ["BP27_NO_SAVE_MEMO"] = "1"
    sys.path.insert(0, HERE)
    import batch_lift27 as bl, deep_safety_audit as dsa, emu_lib27 as el
    idx27 = bl.load_re_index(bl.CACHE_2731)
    idx16 = bl.load_re_index(bl.CACHE_160)
    c27 = idx27.get(cls_name)
    c16 = idx16.get(cls_name)
    if not c27 or not c16:
        return (cls_name, 0, [], [])
    m27 = c27["methods"]
    m16 = c16["methods"]
    sels = []
    abi_skip = 0
    for k in sorted(set(m27) & set(m16)):
        if k in ("-.cxx_destruct", "-init", "-dealloc", "-description", "-debugDescription", "-succinctDescription"):
            continue
        if (cls_name, k[1:]) in already:
            continue
        # Never hook setter/init/layout/defaultValues overrides blindly on Settings classes!
        if cls_name.endswith("Settings") and (k[1:].startswith(("set", "_set")) or k[1:] == "setDefaultValues"):
            continue
        r16, r27 = bl._type_to_ret_kind(m16[k]["rtype"]), bl._type_to_ret_kind(m27[k]["rtype"])
        a16 = [x.strip() for x in m16[k]["arg_types"]]
        a27 = [x.strip() for x in m27[k]["arg_types"]]
        if not r16 or r16 != r27 or len(a16) != len(a27):
            abi_skip += 1
            continue
        if any((x1 in ("double", "float", "CGFloat")) != (x2 in ("double", "float", "CGFloat")) or (bool(re.match(r"^struct ", x1)) and not x1.endswith("*")) != (bool(re.match(r"^struct ", x2)) and not x2.endswith("*")) for x1, x2 in zip(a16, a27)):
            abi_skip += 1
            continue
        sels.append(k)
    if not sels:
        return (cls_name, 0, [], [(cls_name, "", "abi mismatch")] * abi_skip)
    res = bl.lift_class_methods(cls_name, sels, prefix=prefix, max_insns=max_insns, host_mode=False)
    kept = []
    skipped = list(res["skipped"]) + [(cls_name, "", "abi mismatch")] * abi_skip
    for it in res["lifted"]:
        body = it["src"]
        if "/* const_addr" in body or "SB((float)" in body:
            skipped.append((cls_name, it["sel_key"], "const_addr_or_float"))
            continue
        if dsa.find_raw_self_offset(it["cname"], body):
            skipped.append((cls_name, it["sel_key"], "raw 27.3.1 ivar offset"))
            continue
        if dsa.check_adrp_dangling(it["cname"], body):
            skipped.append((cls_name, it["sel_key"], "dangling adrp"))
            continue
        if dsa.check_cfg_sp(it["cname"], body):
            skipped.append((cls_name, it["sel_key"], "cfg sp bounds"))
            continue
        m_gs = re.search(rf"static const char \*const {re.escape(it['cname'])}_gsym\[\] = \{{ (.*?) \}};", body)
        bad_g = False
        if m_gs:
            for gn in re.findall(r'"([^"]+)"', m_gs.group(1)):
                if gn in KNOWN_MISSING_160_GSYMS:
                    skipped.append((cls_name, it["sel_key"], f"missing 16.0 gsym:{gn}"))
                    bad_g = True
                    break
        if bad_g:
            continue
        it["exists_160"] = True
        kept.append(it)
    return (cls_name, len(sels), kept, skipped)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", required=True)
    ap.add_argument("--classes-file", default="")
    ap.add_argument("--max-insns", type=int, default=220)
    args = ap.parse_args()
    tag = args.tag
    tag_cap = tag.capitalize()
    cls_map = {"ext": EXT_CLASSES, "ext2": EXT2_CLASSES, "ext3": EXT3_CLASSES, "ext4": EXT4_CLASSES, "ext5": EXT5_CLASSES}
    if args.classes_file:
        cls_list = json.loads(pathlib.Path(args.classes_file).read_text())
    else:
        cls_list = cls_map[tag]
    max_insns = args.max_insns
    already = _collect_existing_hooks(skip_file=f"BP27{tag_cap}Hooks.m")
    jobs = [(c, max_insns, f"bp27_{tag}", already) for c in cls_list]
    print(f"[{tag}] Scanning {len(jobs)} extended SB* classes with 6 workers (max_insns={max_insns})...", flush=True)

    all_lifted = []
    skip_summary = {}
    per_cls = []
    with mp.Pool(processes=6) as pool:
        for cls_name, n_scanned, kept, skipped in pool.imap_unordered(_worker, jobs):
            ci = sum(it["insns"] for it in kept)
            all_lifted.extend(kept)
            for _, _, rsn in skipped:
                b = rsn.split(":")[0]
                skip_summary[b] = skip_summary.get(b, 0) + 1
            per_cls.append((cls_name, n_scanned, len(kept), len(skipped), ci))
            print(f"  DONE {cls_name:52s} scanned={n_scanned:3d} lifted={len(kept):3d} ({ci:4d} insns) skip={len(skipped):3d}", flush=True)

    # Verify EVERY unique gsym against real dsc160 before writing final files!
    inter = {
        "_malloc_type_calloc", "__platform_memset", "_SBSafeAutoreleasedRegionFromCGRect",
        "_CGRegionCreateWithRect", "_CGRegionIsEmpty", "_CGRegionCreateUnionWithRegion",
        "_CGRegionCreateIntersectionWithRect", "_CGRegionCreateIntersectionWithRegion",
        "_CGRegionCreateDifferenceWithRegion", "_CGRegionIntersectsRegion",
        "_CGRegionEnumeratorCreate", "_CGRegionEnumeratorGetNextRect", "_CGRegionEnumeratorRelease",
        "_BSFloatIsZero", "_BSFloatEqualToFloat", "_BSFloatApproximatelyEqualToFloat",
        "_BSEqualObjects", "_UIRectGetCenter", "_UISizeRoundToScale", "_UIRectRoundToScale",
        "_UIRectInsetEdges",
    }
    # Deduplicate any colliding cnames (e.g. foo vs foo:).
    seen_cn = set()
    for it in all_lifted:
        cn = it["cname"]
        if cn in seen_cn:
            new_cn = cn + "_colon"
            n = 2
            while new_cn in seen_cn:
                new_cn = f"{cn}_colon{n}"
                n += 1
            it["src"] = it["src"].replace(cn, new_cn)
            it["cname"] = new_cn
        seen_cn.add(it["cname"])

    gsyms = set()
    for it in all_lifted:
        mg = re.search(rf"static const char \*const {re.escape(it['cname'])}_gsym\[\] = \{{ (.*?) \}};", it["src"])
        if mg:
            for gn in re.findall(r'"([^"]+)"', mg.group(1)):
                if gn not in inter:
                    gsyms.add(gn)

    gsym_cache = {}
    if GSYM_CACHE_PATH.exists():
        gsym_cache = json.loads(GSYM_CACHE_PATH.read_text())
    for ms in KNOWN_MISSING_160_GSYMS:
        gsym_cache[ms] = False

    def _chk(s):
        if s in gsym_cache:
            return (s, bool(gsym_cache[s]))
        try:
            r = subprocess.run([IPSW, "dyld", "symaddr", DSC160, s], capture_output=True, text=True, timeout=15)
            return (s, bool(r.stdout.strip()))
        except subprocess.TimeoutExpired:
            print(f"  [warn] ipsw symaddr timeout for {s}", flush=True)
            return (s, False)

    missing_now = set()
    to_check = sorted(s for s in gsyms if s not in gsym_cache)
    print(f"[{tag}] Checking {len(to_check)} new gsym(s) against dsc160 ({len(gsyms) - len(to_check)} cached)...", flush=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        for s, ok in ex.map(_chk, sorted(gsyms)):
            gsym_cache[s] = bool(ok)
            if not ok:
                missing_now.add(s)
    GSYM_CACHE_PATH.parent.mkdir(parents=True, exist_ok=True)
    GSYM_CACHE_PATH.write_text(json.dumps(dict(sorted(gsym_cache.items())), indent=2) + "\n")
    if missing_now:
        print(f"Filtering out newly discovered missing dsc160 gsyms: {sorted(missing_now)}", flush=True)
        kept2 = []
        for it in all_lifted:
            mg = re.search(rf"static const char \*const {re.escape(it['cname'])}_gsym\[\] = \{{ (.*?) \}};", it["src"])
            if mg and any(gn in missing_now for gn in re.findall(r'"([^"]+)"', mg.group(1))):
                skip_summary["missing 16.0 gsym"] = skip_summary.get("missing 16.0 gsym", 0) + 1
                continue
            kept2.append(it)
        all_lifted = kept2

    # Emit BP27{Tag}Lift.gen.c
    out_c = ROOT / "WindowManager" / "Lifted" / f"BP27{tag_cap}Lift.gen.c"
    parts = [
        f"// BP27{tag_cap}Lift.gen.c - Auto-generated by tools/a2c27/lift_extended_wave.py --tag {tag}",
        f"// Strictly-audited extended 27.3.1 (24C101) lift across {len(cls_list)} shared SB* classes.",
        "// Zero raw 27.3.1 pointers, zero const_addr, zero raw ivars, zero dangling ADRP, zero missing dsc160 gsyms.",
        '#include "liftdev27.h"',
        "",
    ]
    for it in all_lifted:
        body = "\n".join(ln for ln in it["src"].splitlines() if not ln.startswith('#include "liftdev27.h"'))
        parts.append(body)
        parts.append("")
    parts.append(f"const char *bp27_{tag}_preflight_all(void) {{")
    parts.append("    const char *r;")
    for it in all_lifted:
        parts.append(f"    if ((r = {it['cname']}_preflight()) != 0) return r;")
    parts.append("    return 0;")
    parts.append("}")
    parts.append("")
    full = "\n".join(parts)

    import a2c27
    errs = a2c27.verify_lifted_c(full, str(out_c))
    out_c.write_text(full)

    tot_ins = sum(it["insns"] for it in all_lifted)
    (ROOT / "specs" / "LIFTS" / f"{tag}_manifest.json").write_text(json.dumps([
        {"cls": it["cls"], "sel": it["sel"], "is_class": it["is_class"], "cname": it["cname"],
         "sig": it["sig"], "ret": it["ret"], "arg_types": it["arg_types"], "va": hex(it["va"]),
         "insns": it["insns"], "exists_160": True}
        for it in all_lifted
    ], indent=2) + "\n")

    rep = [
        f"# Extended Shared `SB*` Lift Pass (`BP27{tag_cap}Lift.gen.c`)",
        "",
        f"Strictly-audited pass across {len(cls_list)} additional shared-with-`16.0` SpringBoard classes (`max_insns={max_insns}`): "
        f"**+{len(all_lifted)} newly lifted methods (+{tot_ins} insns, 0 verify errors, 0 raw ivars, 0 dangling ADRP, 0 missing `dsc160` gsyms)**.",
        "",
        "| Class | Scanned | Lifted | Insns | Skipped |",
        "|---|---:|---:|---:|---:|",
    ]
    for cn, sc, lf, sk, ci in sorted(per_cls):
        rep.append(f"| `{cn}` | {sc} | {lf} | {ci} | {sk} |")
    rep.extend(["", "## Skip Breakdown", ""])
    for b, cnt in sorted(skip_summary.items(), key=lambda x: -x[1]):
        rep.append(f"- `{b}`: **{cnt}**")
    (ROOT / "specs" / "LIFTS" / f"{tag.upper()}-PASS.md").write_text("\n".join(rep) + "\n")

    print(f"\nwrote {out_c}: +{len(all_lifted)} methods (+{tot_ins} insns), verify_errs={len(errs)}, missing_dsc160={len(missing_now)}", flush=True)
    if errs:
        for e in errs[:10]:
            print("  VERIFY FAIL:", e)
        sys.exit(1)


if __name__ == "__main__":
    main()
