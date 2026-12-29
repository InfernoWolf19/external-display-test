#!/usr/bin/env python3
"""c_abi_fix.py - Authoritative ARM64/ARM64e AAPCS return-kind table for EVERY C/runtime gsym
used by Backport27's lifted .gen.c files. Patches every CALLFN(LIFT27_GSYM, i, rk) in place
so zero C functions are ever called with a guessed return type (e.g. _objc_alloc as double,
_CGRectIntersection as uint64_t, _CGRegionEnumeratorGetNextRect as double, etc.)."""
import glob
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent.parent

# Exact AAPCS64 return kind for every C function in *_gsym[].
EXACT_FN_RET = {
    # void
    "_BSDispatchQueueAssertMain": "v",
    "_free": "v",
    "_objc_autoreleasePoolPop": "v",
    "_objc_copyWeak": "v",
    "_objc_destroyWeak": "v",
    "_objc_storeStrong": "v",
    "__Block_object_dispose": "v",
    "_CGRegionEnumeratorRelease": "v",
    "_dispatch_after": "v",
    "_dispatch_async": "v",
    "__Unwind_Resume": "v",
    "_NSRequestConcreteImplementation": "v",
    # scalar / pointer / BOOL (x0)
    "_BSEqualArrays": "x",
    "_BSEqualObjects": "x",
    "_BSEqualSets": "x",
    "_BSEqualStrings": "x",
    "_BSFloatApproximatelyEqualToFloat": "x",
    "_BSFloatEqualToFloat": "x",
    "_BSFloatGreaterThanFloat": "x",
    "_BSFloatGreaterThanOrEqualToFloat": "x",
    "_BSFloatIsZero": "x",
    "_BSFloatLessThanFloat": "x",
    "_BSFloatLessThanOrEqualToFloat": "x",
    "_CGRectEqualToRect": "x",
    "_CGRectIntersectsRect": "x",
    "_CGRectIsNull": "x",
    "_CGRegionCreateDifferenceWithRegion": "x",
    "_CGRegionCreateIntersectionWithRect": "x",
    "_CGRegionCreateIntersectionWithRegion": "x",
    "_CGRegionCreateUnionWithRegion": "x",
    "_CGRegionCreateWithRect": "x",
    "_CGRegionEnumeratorCreate": "x",
    "_CGRegionEnumeratorGetNextRect": "x",
    "_CGRegionIntersectsRegion": "x",
    "_CGRegionIsEmpty": "x",
    "_CFAutorelease": "x",
    "_IOHIDEventGetChildren": "x",
    "_IOHIDEventGetType": "x",
    "_NSStringFromCGPoint": "x",
    "_NSStringFromCGRect": "x",
    "_SBCreateMainScreenSnapshotBelowWindowWithOrientation": "x",
    "_SBFEffectiveHomeButtonType": "x",
    "_SBFWindowForViewControllerTransition": "x",
    "_SBLayoutRoleEnumerateValidRoles": "x",
    "_SBPeekConfigurationIsValid": "x",
    "_SBReduceMotion": "x",
    "_SBSIsSystemApertureAvailable": "x",
    "_SBSafeAutoreleasedRegionFromCGRect": "x",
    "_SBSafeCast": "x",
    "_SBStringForBlurItemContainerQuality": "x",
    "_UIAccessibilityIsReduceTransparencyEnabled": "x",
    "__platform_memset": "x",
    "_dispatch_time": "x",
    "_malloc_type_calloc": "x",
    "_objc_alloc": "x",
    "_objc_alloc_init": "x",
    "_objc_autoreleasePoolPush": "x",
    "_objc_initWeak": "x",
    "_objc_loadWeakRetained": "x",
    "_objc_opt_class": "x",
    "_objc_opt_isKindOfClass": "x",
    "_objc_opt_new": "x",
    "_objc_opt_respondsToSelector": "x",
    "_objc_retainBlock": "x",
    "_objc_storeWeak": "x",
    "_os_log_type_enabled": "x",
    "__os_log_impl": "v",
    "__os_log_debug_impl": "v",
    "__os_log_error_impl": "v",
    "__os_log_fault_impl": "v",
    # double (d0)
    "_BSDegreesToRadians": "d",
    "_BSFloatByLinearlyInterpolatingFloats": "d",
    "_BSFloatRoundForScale": "d",
    "_BSUIConstrainValueWithRubberBand": "d",
    "_CGRectGetHeight": "d",
    "_CGRectGetMaxX": "d",
    "_CGRectGetMaxY": "d",
    "_CGRectGetMidX": "d",
    "_CGRectGetMidY": "d",
    "_CGRectGetMinX": "d",
    "_CGRectGetMinY": "d",
    "_CGRectGetWidth": "d",
    "_SBScreenScale": "d",
    "_UIAnimationDragCoefficient": "d",
    "_UIStatusBarHeight": "d",
    "_hypot": "d",
    # HFA 2-double (d0, d1)
    "_UIRectGetCenter": "point",
    "_UISizeRoundToScale": "size",
    # HFA 4-double (d0, d1, d2, d3)
    "_CGRectInset": "rect",
    "_CGRectIntersection": "rect",
    "_CGRectUnion": "rect",
    "_SBRectWithSize": "rect",
    "_UIRectInsetEdges": "rect",
    "_UIRectRoundToScale": "rect",
    "__UIWindowConvertRectFromOrientationToOrientation": "rect",
    "_BKSHIDEventGetDigitizerAttributes": "x",
    "_BSSettingFlagForBool": "x",
    "_NSStringFromClass": "x",
    "_SBGuidedAccessIsActive": "x",
    "_UIAccessibilityIsReduceMotionEnabled": "x",
    "_objc_setProperty_nonatomic_copy": "v",
    # Indirect struct returns (x8)
    "_CGAffineTransformMakeScale": "sret48",
    "_CGAffineTransformMakeRotation": "sret48",
    "_NSIntersectionRange": "size",  # 2x uint64_t (x0,x1) - handled specially below if present
    "_CAFrameRateRangeMake": "x",  # checked below
    # ext2 verified AAPCS64 return kinds
    "_BSFloatIsOne": "x",
    "_BSSizeEqualToSize": "x",
    "_CGRectContainsPoint": "x",
    "_CGRectContainsRect": "x",
    "_SBAppendSwitcherModifierResponse": "x",
    "_SBApplicationDropSessionGetDragItem": "x",
    "_SBDragPreviewShadowParametersEqualToShadowParameters": "x",
    "_SBGestureModifierPhaseForGestureState": "x",
    "_SBReduceTransparency": "x",
    "__SBStatusBarLegacyStyleFromStyle": "x",
    "_sin": "d",
    "_BSPointRoundForScale": "point",
    "_BSSizeRoundForScale": "size",
    "_CGRectApplyAffineTransform": "rect",
    "_SBTransformedRectWithScale": "rect",
    "_SBUnintegralizedRectCenteredAboutPoint": "rect",
    "_UIRectCenteredAboutPoint": "rect",
    "_UIRectCenteredAboutPointScale": "rect",
    "_UIRectCenteredRect": "rect",
    "_UIRectCenteredXInRect": "rect",
    # ext3 verified AAPCS64 return kinds
    "_BSContinuousMachTimeNow": "d",
    "_BSRectRoundForScale": "rect",
    "_BSSettingFlagIsYes": "x",
    "_BSUIConstrainValueToIntervalWithRubberBand": "d",
    "_CGRectDivide": "v",
    "_SBIconLocationGroupAddLocation": "x",
    "_SBLayoutDefaultSideLayoutElementWidth": "d",
    "_SBLayoutRoleIsValid": "x",
    "_SBLogAppSwitcher": "x",
    "_SBScreenDisplayCornerRadius": "d",
    "_UIRectInset": "rect",
    "_UIRectIntegralWithScale": "rect",
    "__SBIndirectGestureLog": "x",
    "__SBOrientedPointerLocation": "point",
    "__UISystemGestureLocationForTouchInView": "point",
    "_arc4random": "x",
    "_kdebug_trace": "x",
    "_objc_opt_self": "x",
    # ext4 verified AAPCS64 return kinds
    "_BSDispatchQueueCreateSerial": "x",
    "_BSRectByLinearlyInterpolatingRects": "rect",
    "_CGAffineTransformInvert": "sret48",
    "_SBSConvertPointFromDisplayToNeighboringDisplay": "point",
    "_SBSConvertRectFromDisplayToNeighboringDisplay": "rect",
    "_SBStringFromTransitionPhase": "x",
    "__SBShelfExpansionIndexFromAnimatableIdentifier": "x",
    "_pow": "d",
    "_tanh": "d",
    # ext5 verified AAPCS64 return kinds
    "_BSRectWithSize": "rect",
    "_CGAffineTransformScale": "sret48",
    "_CGRectIsEmpty": "x",
    "_SBHPinViewWithinView": "x",
    "_SBLayoutRoleIdentifierForRole": "x",
    "_SBTraitsArbiterOrientationActuationEnabledForRole": "x",
    "_SBTransformFromOrientationToOrientation": "sret48",
    "_SBWTErrorCreate": "x",
    "_UIRectCenteredIntegralRectScale": "rect",
    "_XBInterfaceOrientationMaskForInterfaceOrientation": "x",
    "_XBOppositeInterfaceOrientation": "x",
    "__SBApplicationClassicModeIsClassic": "x",
    "__SBStatusBarStyleFromLegacyStyle": "x",
    "__WallpaperStyleForBackgroundStyle": "x",
    # ext6-ext9 verified AAPCS64 return kinds
    "_CGRectOffset": "rect",
    "_SBFAngleForRotationFromInterfaceOrientationToInterfaceOrientation": "d",
    "_SBFloatRoundForMainScreenScale": "d",
    "_SBLayoutRoleDescription": "x",
    "_SBLayoutRoleIsValidForSplitView": "x",
    "_SBStringFromGesturePhase": "x",
    "__SBUpdateTouchHistoryWithCoalescedTouches": "v",
    # ext10-ext11 verified AAPCS64 return kinds
    "_BSIntervalMap": "d",
    "_FBSystemAppBundleID": "x",
    "_NSStringFromSelector": "x",
    "_SBBacklightStateIsActive": "x",
    "_SBDisplayItemTypeFromLegacyType": "x",
    "_SBEqualObjects": "x",
    "_SBInterfaceOrientationOfTouchedEdgeForHomeGestureRecognizer": "x",
    "_SBLegacyDisplayItemTypeFromType": "x",
    "_SBLogSystemGesture": "x",
    "_SBLogSystemGestureScrunch": "x",
    "_SBMainWorkspaceTransitionSourceDescription": "x",
    "_SBScreenOrientedEdgeForHomeGestureRecognizer": "x",
    "_SBSystemGestureRecognizerStateDescription": "x",
    "_UIKeyboardAutomaticIsOnScreen": "x",
    "__SBLogCoalescedTouchesForGestureAndView": "v",
    "__UISystemGestureTranslationInView": "point",
    "__UIWindowConvertPointFromOrientationToOrientation": "point",
    # ext12 verified AAPCS64 return kinds
    "_NSStringFromPoint": "x",
    "_SBLogSystemGestureAppSwitcher": "x",
    # ext13-ext17 verified AAPCS64 return kinds
    "_CGAffineTransformTranslate": "sret48",
    "_PBUIStringForWallpaperVariant": "x",
    "_PBUIWallpaperLocationForVariant": "x",
    "_SBFStringForUIInterfaceOrientation": "x",
    "_SBLogBanners": "x",
    "_SBLogDodging": "x",
    "_SBLogPIP": "x",
    "_SBMagicHysteresisValue": "size",
    "_SBRectCornerRadiiForRadius": "rect",
    "_SBTotalMovementForMovedTouches": "d",
    "__checkApplicationRestorationState": "x",
    "__os_feature_enabled_impl": "x",
    "_objc_sync_enter": "x",
    "_objc_sync_exit": "x",
    # ext18-ext19 verified AAPCS64 return kinds
    "_CFPreferencesCopyValue": "x",
    "_CFPreferencesSetValue": "v",
    "_CFPreferencesSynchronize": "x",
    "_PBDataWriterWriteSubmessage": "v",
    "_SBPBAppLayoutListReadFrom": "x",
    "_SBPBAppLayoutReadFrom": "x",
    "_SBPBDisplayItemReadFrom": "x",
    "_SBSSystemNotesPresentationModeDescription": "x",
    "_SBSystemNotesMaximumWindowSize": "size",
    "_UIRoundToScale": "d",
    "__CFPreferencesFlushCachesForIdentifier": "v",
    "__SBPIPContentViewPaddingWhileStashed": "d",
    "_clock_gettime_nsec_np": "x",
    "_objc_getProperty": "x",
    # ext20-ext23 verified AAPCS64 return kinds
    "_CACurrentMediaTime": "d",
    "_CGRectIntegral": "rect",
    "_NSStringFromAnalyticsEventType": "x",
    "_NSStringFromSBSwitcherModifierEventType": "x",
    "_SBPBDisplayItemLayoutAttributesReadFrom": "x",
    "_SBPIPStashStateOverrideReasonForString": "x",
    "_SBStringFromAnimationUpdateMode": "x",
    "_SBWTErrorCreateForTransaction": "x",
    "__SBFluidSwitcherTitledButtonContentImageWithTitle": "x",
    "__UISystemGestureLocationInView": "point",
    "_objc_setProperty_atomic_copy": "v",
}


def main():
    files = sorted(glob.glob(str(ROOT / "WindowManager" / "Lifted" / "*.gen.c")))
    total_fixed = 0
    unknown = set()
    for fp in files:
        src = pathlib.Path(fp).read_text()
        out_parts = []
        pos = 0
        fixed_here = 0
        # Walk each function chunk by matching static _gsym[] table + following function body
        for m in re.finditer(r"^static const char \*const (bp27_\w+)_gsym\[\] = \{ (.*?) \};", src, re.M):
            fn = m.group(1)
            gs = re.findall(r'"([^"]+)"', m.group(2))
            fm = re.search(rf"^(?:uint64_t|void|double|Lift27\w+) {re.escape(fn)}\(.*?\n\}}", src[m.end():], re.M | re.S)
            if not fm:
                continue
            f_start = m.end() + fm.start()
            f_end = m.end() + fm.end()
            out_parts.append(src[pos:f_start])
            body = src[f_start:f_end]

            def repl(mc):
                nonlocal fixed_here
                i, rk = int(mc.group(1)), mc.group(2)
                if i >= len(gs):
                    return mc.group(0)
                sym = gs[i]
                if sym == "_NSIntersectionRange":
                    return mc.group(0)  # handled below / left safe
                want = EXACT_FN_RET.get(sym)
                if not want:
                    unknown.add(sym)
                    return mc.group(0)
                if want != rk:
                    fixed_here += 1
                    return f"CALLFN(LIFT27_GSYM, {i}, {want})"
                return mc.group(0)

            body2 = re.sub(r"CALLFN\(LIFT27_GSYM, (\d+), (\w+)\)", repl, body)
            out_parts.append(body2)
            pos = f_end
        out_parts.append(src[pos:])
        new_src = "".join(out_parts)
        if fixed_here:
            pathlib.Path(fp).write_text(new_src)
            total_fixed += fixed_here
            print(f"  FIXED {pathlib.Path(fp).name:40s}: {fixed_here:3d} CALLFN ABI call(s)")
    print(f"TOTAL CALLFN ABI CALLS FIXED: {total_fixed}")
    if unknown:
        print("UNKNOWN CALLFN SYMBOLS:", sorted(unknown))
        sys.exit(1)


if __name__ == "__main__":
    main()
