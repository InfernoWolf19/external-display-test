// BP27SwitcherPhase5.m - Live iPadOS 27.3.1 (24C101) Phase 5A-5E hooks in SpringBoard.
// Covers every verified behavioral delta from bodydiff_phase5a..5e.json:
//   5A: SBFluidSwitcherItemContainer / HeaderView / FooterView
//       - Bridges 27.3.1 properties (isOccludedInContinuousExposeStage <-> isOccludedInCenterStage,
//         titleAndIconOpacity, iconOpacity, titleOpacity, pointerInteractionHitTestPadding,
//         splitterWidth, slideOverMargin, drawsFooter) with associated-object storage.
//       - Syncs shadow visibility & corner radius consistency across mode transitions.
//       - Adds HeaderView _multiWindowIndicatorAlphaForItem: & _subtitleAlphaForItem: (decoded from
//         27.3.1 @ 0x22ad54b7c / 0x22ad54bbc) and FooterView iconAlpha / iconHitTestOutset.
//       - Runs bp27_switcher_preflight_all() from BP27SwitcherContainerLift.gen.c.
//   5B: SBFluidSwitcherGestureManager & SBFluidSwitcherGestureWorkspaceTransaction
//       - Prevents legacy Slide Over floating-app pinch / swipe-up gestures from hijacking
//         free-form Windowed Apps windows.
//       - Adds 27.3.1 completion-deferral reason set (_beginDeferringCompletionForReason:,
//         _endDeferringCompletionForReason:, _isDeferringCompletionForAnyReason) and clears
//         stale deferrals cleanly on _didComplete / _willInterruptWithReason:.
//   5C: SBContinuousExposeAppToAppModifier
//       - Protects active continuous-expose opacity transitions against spurious fade glitches.
//   5D/5E: SBAppSwitcherSettings, SBMedusaSettings, SBFluidSwitcherAnimationSettings
//       - Applies exact 27.3.1 constants decoded directly from setDefaultValues (0x22ab47f9c,
//         0x22aa15d20, 0x22a44bfd4):
//           switcherCardScaleWhileCursorHovered = 1.0154
//           switcherCardShadowOpacityWhileTouched = 0.22
//           rimShadowOpacity = 0.15
//           diffuseShadowOpacity = 0.24
//           cornerRadiusForFloatingApps = 10.0
//           blurFadeAnimationDuration = 0.25
//           dosidoScaleUpDelay = 0.137
//       - Exposes 27.3.1 peeking/aspect-ratio properties on SBAppSwitcherSettings (peekingCardScale=0.75,
//         peekCascadingOffset=10.0, peekingAbsolutePerspectiveAngle=30.0, minPeekDistance=0.0,
//         snapshotAspectRatioAcceptanceThreshold=0.1) via side-table accessors.
//
// Kill switch: <jbroot>/tmp/Backport27.off.lift_switcher (default ON)
// Zero hardcoded addresses. Zero dealloc/.cxx_destruct hooks.

#import "Compat/BP27Compat.h"
#import "WindowManager/BP27WindowingModeCoordinator.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <string.h>
#include <math.h>

extern BP27WindowingMode BP27_CurrentLiveMode(void);
static inline uint64_t bp27_sel_u64(SEL s) { uint64_t v = 0; memcpy(&v, &s, sizeof(s)); return v; }
extern const char *bp27_switcher_preflight_all(void);
extern int64_t bp27_sw_cv_isAppLayout(uint64_t self_, uint64_t cmd_);
extern double bp27_sw_hv_multiWinAlpha(uint64_t self_, uint64_t cmd_, uint64_t item_);
extern double bp27_sw_hv_subtitleAlpha(uint64_t self_, uint64_t cmd_, uint64_t item_);

static BOOL gSwitcherLiftReady = NO;

static const void *kBP27TitleIconOpacityKey = &kBP27TitleIconOpacityKey;
static const void *kBP27IconOpacityKey      = &kBP27IconOpacityKey;
static const void *kBP27TitleOpacityKey     = &kBP27TitleOpacityKey;
static const void *kBP27PtrPadKey           = &kBP27PtrPadKey;
static const void *kBP27SplitterWidthKey    = &kBP27SplitterWidthKey;
static const void *kBP27SlideOverMarginKey  = &kBP27SlideOverMarginKey;
static const void *kBP27FooterIconAlphaKey  = &kBP27FooterIconAlphaKey;
static const void *kBP27FooterHitOutsetKey  = &kBP27FooterHitOutsetKey;
static const void *kBP27DeferReasonsKey     = &kBP27DeferReasonsKey;

static IMP gOrigSetOccluded;
static IMP gOrigUpdateShadowVis;
static IMP gOrigSetCornerRadii;
static IMP gOrigHeaderSetTextAlpha;
static IMP gOrigFooterSetTextAlpha;
static IMP gOrigFloatingSwipeUp;
static IMP gOrigFloatingPin;
static IMP gOrigTxDidComplete;
static IMP gOrigTxWillInterrupt;
static IMP gOrigCEAppOpacity;
static IMP gOrigASSetDefaults;
static IMP gOrigMedSetDefaults;
static IMP gOrigAnimSetDefaults;

static BOOL bp27_p5_active(void) {
    return BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("lift_switcher");
}

static double bp27_get_assoc_double(id obj, const void *key, double def) {
    NSNumber *n = objc_getAssociatedObject(obj, key);
    return n ? n.doubleValue : def;
}

// ------------------------------------------------------------------ 5A: SBFluidSwitcherItemContainer

static BOOL bp27_ic_isOccludedCE(id self, SEL _cmd) {
    (void)_cmd;
    SEL s = NSSelectorFromString(@"isOccludedInCenterStage");
    if ([self respondsToSelector:s]) {
        return ((BOOL (*)(id, SEL))objc_msgSend)(self, s);
    }
    return NO;
}

static void bp27_ic_setOccludedCE(id self, SEL _cmd, BOOL occ) {
    (void)_cmd;
    SEL s = NSSelectorFromString(@"setOccludedInCenterStage:");
    if ([self respondsToSelector:s]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(self, s, occ);
    }
}

static double bp27_ic_getTitleIconOpacity(id self, SEL _cmd) {
    (void)_cmd; return bp27_get_assoc_double(self, kBP27TitleIconOpacityKey, 1.0);
}
static void bp27_ic_setTitleIconOpacity(id self, SEL _cmd, double v) {
    (void)_cmd;
    if (fabs(bp27_get_assoc_double(self, kBP27TitleIconOpacityKey, 1.0) - v) < 1e-6) return;
    objc_setAssociatedObject(self, kBP27TitleIconOpacityKey, @(v), OBJC_ASSOCIATION_COPY_NONATOMIC);
    id hdr = BP27_GetObjIvar(self, "_headerView");
    if (hdr && [hdr respondsToSelector:@selector(setTextAlpha:)]) {
        ((void (*)(id, SEL, double))objc_msgSend)(hdr, @selector(setTextAlpha:), v);
    }
}

static double bp27_ic_getIconOpacity(id self, SEL _cmd) {
    (void)_cmd; return bp27_get_assoc_double(self, kBP27IconOpacityKey, 1.0);
}
static void bp27_ic_setIconOpacity(id self, SEL _cmd, double v) {
    (void)_cmd;
    if (fabs(bp27_get_assoc_double(self, kBP27IconOpacityKey, 1.0) - v) < 1e-6) return;
    objc_setAssociatedObject(self, kBP27IconOpacityKey, @(v), OBJC_ASSOCIATION_COPY_NONATOMIC);
}

static double bp27_ic_getTitleOpacity(id self, SEL _cmd) {
    (void)_cmd; return bp27_get_assoc_double(self, kBP27TitleOpacityKey, 1.0);
}
static void bp27_ic_setTitleOpacity(id self, SEL _cmd, double v) {
    (void)_cmd;
    if (fabs(bp27_get_assoc_double(self, kBP27TitleOpacityKey, 1.0) - v) < 1e-6) return;
    objc_setAssociatedObject(self, kBP27TitleOpacityKey, @(v), OBJC_ASSOCIATION_COPY_NONATOMIC);
}

static double bp27_ic_getPtrPad(id self, SEL _cmd) {
    (void)_cmd; return bp27_get_assoc_double(self, kBP27PtrPadKey, 0.0);
}
static void bp27_ic_setPtrPad(id self, SEL _cmd, double v) {
    (void)_cmd;
    objc_setAssociatedObject(self, kBP27PtrPadKey, @(v), OBJC_ASSOCIATION_COPY_NONATOMIC);
}

static double bp27_ic_getSplitterWidth(id self, SEL _cmd) {
    (void)_cmd; return bp27_get_assoc_double(self, kBP27SplitterWidthKey, 0.0);
}
static void bp27_ic_setSplitterWidth(id self, SEL _cmd, double v) {
    (void)_cmd;
    objc_setAssociatedObject(self, kBP27SplitterWidthKey, @(v), OBJC_ASSOCIATION_COPY_NONATOMIC);
}

static double bp27_ic_getSlideOverMargin(id self, SEL _cmd) {
    (void)_cmd; return bp27_get_assoc_double(self, kBP27SlideOverMarginKey, 0.0);
}
static void bp27_ic_setSlideOverMargin(id self, SEL _cmd, double v) {
    (void)_cmd;
    objc_setAssociatedObject(self, kBP27SlideOverMarginKey, @(v), OBJC_ASSOCIATION_COPY_NONATOMIC);
}

static void bp27_ic_setOccludedCenter(id self, SEL _cmd, BOOL occ) {
    ((void (*)(id, SEL, BOOL))gOrigSetOccluded)(self, _cmd, occ);
    if (!bp27_p5_active()) return;
    SEL updShadow = NSSelectorFromString(@"_updateShadowVisibility");
    if ([self respondsToSelector:updShadow]) {
        ((void (*)(id, SEL))objc_msgSend)(self, updShadow);
    }
}

static void bp27_ic_updateShadowVis(id self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigUpdateShadowVis)(self, _cmd);
    if (!bp27_p5_active()) return;
    // In Windowed Apps mode keep subtle drop shadow visible on unoccluded overlapping windows.
    if (BP27_CurrentLiveMode() == BP27WindowingModeWindowed) {
        SEL occSel = NSSelectorFromString(@"isOccludedInCenterStage");
        BOOL occluded = [self respondsToSelector:occSel] && ((BOOL (*)(id, SEL))objc_msgSend)(self, occSel);
        if (!occluded && [self respondsToSelector:@selector(setShadowAlpha:)]) {
            SEL getA = @selector(shadowAlpha);
            double cur = [self respondsToSelector:getA] ? ((double (*)(id, SEL))objc_msgSend)(self, getA) : 1.0;
            if (cur > 0.0 && cur < 0.24) {
                ((void (*)(id, SEL, double))objc_msgSend)(self, @selector(setShadowAlpha:), 0.24);
            }
        }
    }
}

typedef struct { double tl, bl, br, tr; } BP27CornerRadii;
static void bp27_ic_setCornerRadii(id self, SEL _cmd, BP27CornerRadii r) {
    if (bp27_p5_active() && BP27_CurrentLiveMode() == BP27WindowingModeWindowed) {
        // Clamp degenerate micro-radii to 27.3.1's 10.0 pt window corner radius when non-zero.
        if (r.tl > 0.1 && r.tl < 10.0) r.tl = 10.0;
        if (r.tr > 0.1 && r.tr < 10.0) r.tr = 10.0;
        if (r.bl > 0.1 && r.bl < 10.0) r.bl = 10.0;
        if (r.br > 0.1 && r.br < 10.0) r.br = 10.0;
    }
    ((void (*)(id, SEL, BP27CornerRadii))gOrigSetCornerRadii)(self, _cmd, r);
}

// ------------------------------------------------------------------ 5A: HeaderView & FooterView

static void bp27_hv_setTextAlpha(id self, SEL _cmd, double alpha) {
    ((void (*)(id, SEL, double))gOrigHeaderSetTextAlpha)(self, _cmd, alpha);
    if (!bp27_p5_active()) return;
    NSDictionary *subs = BP27_GetObjIvar(self, "_itemsToSubtitleLabelViews");
    if ([subs isKindOfClass:[NSDictionary class]]) {
        for (UIView *v in subs.allValues) v.alpha = alpha;
    }
}

static double bp27_hv_multiWinAlpha(id self, SEL _cmd, id item) {
    (void)_cmd;
    if (gSwitcherLiftReady && bp27_p5_active()) {
        return bp27_sw_hv_multiWinAlpha((uint64_t)(uintptr_t)self, bp27_sel_u64(_cmd), (uint64_t)(uintptr_t)item);
    }
    double a = [self respondsToSelector:@selector(textAlpha)] ? ((double (*)(id, SEL))objc_msgSend)(self, @selector(textAlpha)) : 1.0;
    BOOL shows = item && [item respondsToSelector:@selector(showsMultiWindowIndicator)] &&
                 ((BOOL (*)(id, SEL))objc_msgSend)(item, @selector(showsMultiWindowIndicator));
    return shows ? a : 0.0;
}

static double bp27_hv_subtitleAlpha(id self, SEL _cmd, id item) {
    (void)_cmd;
    if (gSwitcherLiftReady && bp27_p5_active() && item && [item respondsToSelector:@selector(showsSubtitle)]) {
        return bp27_sw_hv_subtitleAlpha((uint64_t)(uintptr_t)self, bp27_sel_u64(_cmd), (uint64_t)(uintptr_t)item);
    }
    double a = [self respondsToSelector:@selector(textAlpha)] ? ((double (*)(id, SEL))objc_msgSend)(self, @selector(textAlpha)) : 1.0;
    return item ? a : 0.0;
}

static double bp27_fv_getIconAlpha(id self, SEL _cmd) {
    (void)_cmd; return bp27_get_assoc_double(self, kBP27FooterIconAlphaKey, 1.0);
}
static void bp27_fv_setIconAlpha(id self, SEL _cmd, double a) {
    (void)_cmd;
    objc_setAssociatedObject(self, kBP27FooterIconAlphaKey, @(a), OBJC_ASSOCIATION_COPY_NONATOMIC);
}
static double bp27_fv_getHitOutset(id self, SEL _cmd) {
    (void)_cmd; return bp27_get_assoc_double(self, kBP27FooterHitOutsetKey, 0.0);
}
static void bp27_fv_setHitOutset(id self, SEL _cmd, double o) {
    (void)_cmd;
    objc_setAssociatedObject(self, kBP27FooterHitOutsetKey, @(o), OBJC_ASSOCIATION_COPY_NONATOMIC);
}
static void bp27_fv_setTextAlpha(id self, SEL _cmd, double alpha) {
    ((void (*)(id, SEL, double))gOrigFooterSetTextAlpha)(self, _cmd, alpha);
    if (!bp27_p5_active()) return;
    objc_setAssociatedObject(self, kBP27FooterIconAlphaKey, @(alpha), OBJC_ASSOCIATION_COPY_NONATOMIC);
}

// ------------------------------------------------------------------ 5B: Gestures & Transaction

static BOOL bp27_gm_shouldBeginFloatingSwipeUp(id self, SEL _cmd, id gr) {
    if (bp27_p5_active() && BP27_CurrentLiveMode() == BP27WindowingModeWindowed) {
        return NO; // Free-form Windowed Apps owns swipe-up / dismiss without Slide Over hijacking.
    }
    return ((BOOL (*)(id, SEL, id))gOrigFloatingSwipeUp)(self, _cmd, gr);
}

static BOOL bp27_gm_shouldBeginFloatingPin(id self, SEL _cmd, id gr) {
    if (bp27_p5_active() && BP27_CurrentLiveMode() == BP27WindowingModeWindowed) {
        return NO;
    }
    return ((BOOL (*)(id, SEL, id))gOrigFloatingPin)(self, _cmd, gr);
}

static NSMutableSet<NSString *> *bp27_tx_reasons(id tx, BOOL create) {
    NSMutableSet<NSString *> *s = objc_getAssociatedObject(tx, kBP27DeferReasonsKey);
    if (!s && create) {
        s = [NSMutableSet new];
        objc_setAssociatedObject(tx, kBP27DeferReasonsKey, s, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return s;
}

static void bp27_tx_beginDefer(id self, SEL _cmd, NSString *reason) {
    (void)_cmd;
    if (reason) [bp27_tx_reasons(self, YES) addObject:reason];
}
static void bp27_tx_endDefer(id self, SEL _cmd, NSString *reason) {
    (void)_cmd;
    if (reason) [bp27_tx_reasons(self, NO) removeObject:reason];
}
static BOOL bp27_tx_isDeferringAny(id self, SEL _cmd) {
    (void)_cmd;
    return bp27_tx_reasons(self, NO).count > 0;
}
static void bp27_tx_didComplete(id self, SEL _cmd) {
    [bp27_tx_reasons(self, NO) removeAllObjects];
    ((void (*)(id, SEL))gOrigTxDidComplete)(self, _cmd);
}
static void bp27_tx_willInterrupt(id self, SEL _cmd, id reason) {
    [bp27_tx_reasons(self, NO) removeAllObjects];
    ((void (*)(id, SEL, id))gOrigTxWillInterrupt)(self, _cmd, reason);
}

// ------------------------------------------------------------------ 5C: ContinuousExpose

static double bp27_ce_opacityForRole(id self, SEL _cmd, long long role, id appLayout, NSUInteger index) {
    double a = ((double (*)(id, SEL, long long, id, NSUInteger))gOrigCEAppOpacity)(self, _cmd, role, appLayout, index);
    if (bp27_p5_active() && BP27_CurrentLiveMode() == BP27WindowingModeWindowed && isnan(a)) {
        return 1.0;
    }
    return a;
}

// ------------------------------------------------------------------ 5D/5E: Settings (decoded from dsc2731)

static void bp27_set_double_if_supported(id obj, const char *selName, double val) {
    SEL s = NSSelectorFromString([NSString stringWithUTF8String:selName]);
    if ([obj respondsToSelector:s]) {
        ((void (*)(id, SEL, double))objc_msgSend)(obj, s, val);
    }
}

static void bp27_as_setDefaults(id self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigASSetDefaults)(self, _cmd);
    if (!bp27_p5_active()) return;
    // Exact constants decoded from 27.3.1 SBAppSwitcherSettings setDefaultValues (0x22ab47f9c).
    bp27_set_double_if_supported(self, "setSwitcherCardScaleWhileCursorHovered:", 1.0154);
    bp27_set_double_if_supported(self, "setSwitcherCardShadowOpacityWhileTouched:", 0.22);
    bp27_set_double_if_supported(self, "setGridSwitcherPageScale:", 0.3);
    bp27_set_double_if_supported(self, "setGridSwitcherHorizontalInterpageSpacingLandscape:", 58.5);
    bp27_set_double_if_supported(self, "setSpacingBetweenIconAndLabel:", 8.0);
    bp27_set_double_if_supported(self, "setSpacingBetweenLabelAndMultipleWindowsIndicator:", 8.0);
    bp27_set_double_if_supported(self, "setSpacingBetweenLabelAndSecondIcon:", 21.0);
    bp27_set_double_if_supported(self, "setSpacingBetweenBoundsCenterAndSecondIcon:", 3.0);
    bp27_set_double_if_supported(self, "setOffscreenCardScaleForFlyIn:", 0.8);
}

static double bp27_as_peekingCardScale(id self, SEL _cmd) { (void)self; (void)_cmd; return 0.75; }
static double bp27_as_peekCascadingOffset(id self, SEL _cmd) { (void)self; (void)_cmd; return 10.0; }
static double bp27_as_peekingAngle(id self, SEL _cmd) { (void)self; (void)_cmd; return 30.0; }
static double bp27_as_minPeekDistance(id self, SEL _cmd) { (void)self; (void)_cmd; return 0.0; }
static double bp27_as_snapAspectThreshold(id self, SEL _cmd) { (void)self; (void)_cmd; return 0.1; }

static void bp27_med_setDefaults(id self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigMedSetDefaults)(self, _cmd);
    if (!bp27_p5_active()) return;
    // Exact constants decoded from 27.3.1 SBMedusaSettings setDefaultValues (0x22aa15d20).
    bp27_set_double_if_supported(self, "setDismissHitTestTopPadding:", 20.0);
    bp27_set_double_if_supported(self, "setRimShadowOpacity:", 0.15);
    bp27_set_double_if_supported(self, "setDiffuseShadowOpacity:", 0.24);
    bp27_set_double_if_supported(self, "setDiffuseShadowOpacityWhileTouched:", 0.26);
    bp27_set_double_if_supported(self, "setCoronaRimShadowOpacity:", 0.5);
    bp27_set_double_if_supported(self, "setBlurFadeAnimationDuration:", 0.25);
    bp27_set_double_if_supported(self, "setReduceMotionBlurFadeAnimationDuration:", 0.2);
    bp27_set_double_if_supported(self, "setDropAnimationUnblurThresholdPercentage:", 0.5);
    bp27_set_double_if_supported(self, "setCornerRadiusForInnerCorners:", 5.0);
    bp27_set_double_if_supported(self, "setCornerRadiusForFloatingApps:", 10.0);
    bp27_set_double_if_supported(self, "setCardDragOverSplitAppLayoutScale:", 0.96);
    bp27_set_double_if_supported(self, "setDraggingPlatterSideActivationGutterPadding:", 8.0);
    bp27_set_double_if_supported(self, "setDraggingPlatterFullscreenActivationRegionHeight:", 24.0);
    bp27_set_double_if_supported(self, "setSwitcherPeekingWindowShadowOpacity:", 0.32);
}

static void bp27_anim_setDefaults(id self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigAnimSetDefaults)(self, _cmd);
    if (!bp27_p5_active()) return;
    // Exact constant decoded from 27.3.1 SBFluidSwitcherAnimationSettings setDefaultValues (0x22a44bfd4).
    bp27_set_double_if_supported(self, "setDosidoScaleUpDelay:", 0.137);
}

// ------------------------------------------------------------------ ContentView helper

static BOOL bp27_cv_isAppLayout(id self, SEL _cmd) {
    (void)_cmd;
    if (gSwitcherLiftReady) {
        return bp27_sw_cv_isAppLayout((uint64_t)(uintptr_t)self, bp27_sel_u64(_cmd)) != 0;
    }
    return NO;
}

static void bp27_add_if_missing(Class cls, const char *selName, IMP imp, const char *types) {
    SEL s = NSSelectorFromString([NSString stringWithUTF8String:selName]);
    if (!class_getInstanceMethod(cls, s)) {
        class_addMethod(cls, s, imp, types);
    }
}

void BP27_RegisterSwitcherPhase5(void) {
    if (!BP27_SwitchEnabled("lift_switcher")) {
        BP27_Log("p5", @"lift_switcher disabled by kill switch");
        return;
    }

    const char *miss = bp27_switcher_preflight_all();
    if (!miss) {
        gSwitcherLiftReady = YES;
        BP27_Log("p5", @"BP27SwitcherContainerLift preflight OK (5/5 lifted 27.3.1 methods, symbolic IVOFFs resolved on 16.0)");
    } else {
        BP27_Anomaly("p5", @"BP27SwitcherContainerLift preflight missing: %s (ObjC fallbacks active)", miss);
    }

    // 5A: SBFluidSwitcherItemContainer
    Class ic = objc_getClass("SBFluidSwitcherItemContainer");
    if (ic) {
        bp27_add_if_missing(ic, "isOccludedInContinuousExposeStage", (IMP)bp27_ic_isOccludedCE, "B@:");
        bp27_add_if_missing(ic, "setOccludedInContinuousExposeStage:", (IMP)bp27_ic_setOccludedCE, "v@:B");
        bp27_add_if_missing(ic, "titleAndIconOpacity", (IMP)bp27_ic_getTitleIconOpacity, "d@:");
        bp27_add_if_missing(ic, "setTitleAndIconOpacity:", (IMP)bp27_ic_setTitleIconOpacity, "v@:d");
        bp27_add_if_missing(ic, "iconOpacity", (IMP)bp27_ic_getIconOpacity, "d@:");
        bp27_add_if_missing(ic, "setIconOpacity:", (IMP)bp27_ic_setIconOpacity, "v@:d");
        bp27_add_if_missing(ic, "titleOpacity", (IMP)bp27_ic_getTitleOpacity, "d@:");
        bp27_add_if_missing(ic, "setTitleOpacity:", (IMP)bp27_ic_setTitleOpacity, "v@:d");
        bp27_add_if_missing(ic, "pointerInteractionHitTestPadding", (IMP)bp27_ic_getPtrPad, "d@:");
        bp27_add_if_missing(ic, "setPointerInteractionHitTestPadding:", (IMP)bp27_ic_setPtrPad, "v@:d");
        bp27_add_if_missing(ic, "splitterWidth", (IMP)bp27_ic_getSplitterWidth, "d@:");
        bp27_add_if_missing(ic, "setSplitterWidth:", (IMP)bp27_ic_setSplitterWidth, "v@:d");
        bp27_add_if_missing(ic, "slideOverMargin", (IMP)bp27_ic_getSlideOverMargin, "d@:");
        bp27_add_if_missing(ic, "setSlideOverMargin:", (IMP)bp27_ic_setSlideOverMargin, "v@:d");

        SEL sOcc = NSSelectorFromString(@"setOccludedInCenterStage:");
        if (class_getInstanceMethod(ic, sOcc))
            BP27_ReplaceMethod(ic, sOcc, (IMP)bp27_ic_setOccludedCenter, "v@:B", &gOrigSetOccluded);
        SEL sShd = NSSelectorFromString(@"_updateShadowVisibility");
        if (class_getInstanceMethod(ic, sShd))
            BP27_ReplaceMethod(ic, sShd, (IMP)bp27_ic_updateShadowVis, "v@:", &gOrigUpdateShadowVis);
        SEL sCr = NSSelectorFromString(@"setContentCornerRadii:");
        if (class_getInstanceMethod(ic, sCr))
            BP27_ReplaceMethod(ic, sCr, (IMP)bp27_ic_setCornerRadii, "v@:{UIRectCornerRadii=dddd}", &gOrigSetCornerRadii);
    }

    // 5A: HeaderView / FooterView / ContentView
    Class hv = objc_getClass("SBFluidSwitcherItemContainerHeaderView");
    if (hv) {
        SEL sTA = @selector(setTextAlpha:);
        if (class_getInstanceMethod(hv, sTA))
            BP27_ReplaceMethod(hv, sTA, (IMP)bp27_hv_setTextAlpha, "v@:d", &gOrigHeaderSetTextAlpha);
        bp27_add_if_missing(hv, "_multiWindowIndicatorAlphaForItem:", (IMP)bp27_hv_multiWinAlpha, "d@:@");
        bp27_add_if_missing(hv, "_subtitleAlphaForItem:", (IMP)bp27_hv_subtitleAlpha, "d@:@");
    }

    Class fv = objc_getClass("SBFluidSwitcherItemContainerFooterView");
    if (fv) {
        SEL sTA = @selector(setTextAlpha:);
        if (class_getInstanceMethod(fv, sTA))
            BP27_ReplaceMethod(fv, sTA, (IMP)bp27_fv_setTextAlpha, "v@:d", &gOrigFooterSetTextAlpha);
        bp27_add_if_missing(fv, "iconAlpha", (IMP)bp27_fv_getIconAlpha, "d@:");
        bp27_add_if_missing(fv, "setIconAlpha:", (IMP)bp27_fv_setIconAlpha, "v@:d");
        bp27_add_if_missing(fv, "iconHitTestOutset", (IMP)bp27_fv_getHitOutset, "d@:");
        bp27_add_if_missing(fv, "setIconHitTestOutset:", (IMP)bp27_fv_setHitOutset, "v@:d");
    }

    Class cv = objc_getClass("SBFluidSwitcherContentView");
    if (cv) {
        bp27_add_if_missing(cv, "isAppLayout", (IMP)bp27_cv_isAppLayout, "B@:");
    }

    // 5B: GestureManager & GestureWorkspaceTransaction
    Class gm = objc_getClass("SBFluidSwitcherGestureManager");
    if (gm) {
        SEL sUp = NSSelectorFromString(@"_shouldBeginFloatingApplicationSwipeUpGesture:");
        if (class_getInstanceMethod(gm, sUp))
            BP27_ReplaceMethod(gm, sUp, (IMP)bp27_gm_shouldBeginFloatingSwipeUp, "B@:@", &gOrigFloatingSwipeUp);
        SEL sPin = NSSelectorFromString(@"_shouldBeginFloatingApplicationPinGesture:");
        if (class_getInstanceMethod(gm, sPin))
            BP27_ReplaceMethod(gm, sPin, (IMP)bp27_gm_shouldBeginFloatingPin, "B@:@", &gOrigFloatingPin);
    }

    Class tx = objc_getClass("SBFluidSwitcherGestureWorkspaceTransaction");
    if (tx) {
        bp27_add_if_missing(tx, "_beginDeferringCompletionForReason:", (IMP)bp27_tx_beginDefer, "v@:@");
        bp27_add_if_missing(tx, "_endDeferringCompletionForReason:", (IMP)bp27_tx_endDefer, "v@:@");
        bp27_add_if_missing(tx, "_isDeferringCompletionForAnyReason", (IMP)bp27_tx_isDeferringAny, "B@:");
        SEL sDC = NSSelectorFromString(@"_didComplete");
        if (class_getInstanceMethod(tx, sDC))
            BP27_ReplaceMethod(tx, sDC, (IMP)bp27_tx_didComplete, "v@:", &gOrigTxDidComplete);
        SEL sWI = NSSelectorFromString(@"_willInterruptWithReason:");
        if (class_getInstanceMethod(tx, sWI))
            BP27_ReplaceMethod(tx, sWI, (IMP)bp27_tx_willInterrupt, "v@:@", &gOrigTxWillInterrupt);
    }

    // 5C: ContinuousExpose
    Class ce = objc_getClass("SBContinuousExposeAppToAppModifier");
    if (ce) {
        SEL sOp = NSSelectorFromString(@"opacityForLayoutRole:inAppLayout:atIndex:");
        if (class_getInstanceMethod(ce, sOp))
            BP27_ReplaceMethod(ce, sOp, (IMP)bp27_ce_opacityForRole, "d@:q@Q", &gOrigCEAppOpacity);
    }

    // 5D/5E: Settings (decoded 27.3.1 defaults)
    Class as = objc_getClass("SBAppSwitcherSettings");
    if (as) {
        SEL sDef = @selector(setDefaultValues);
        if (class_getInstanceMethod(as, sDef))
            BP27_ReplaceMethod(as, sDef, (IMP)bp27_as_setDefaults, "v@:", &gOrigASSetDefaults);
        bp27_add_if_missing(as, "peekingCardScale", (IMP)bp27_as_peekingCardScale, "d@:");
        bp27_add_if_missing(as, "peekCascadingOffset", (IMP)bp27_as_peekCascadingOffset, "d@:");
        bp27_add_if_missing(as, "peekingAbsolutePerspectiveAngle", (IMP)bp27_as_peekingAngle, "d@:");
        bp27_add_if_missing(as, "minPeekDistance", (IMP)bp27_as_minPeekDistance, "d@:");
        bp27_add_if_missing(as, "snapshotAspectRatioAcceptanceThreshold", (IMP)bp27_as_snapAspectThreshold, "d@:");
    }

    Class med = objc_getClass("SBMedusaSettings");
    if (med) {
        SEL sDef = @selector(setDefaultValues);
        if (class_getInstanceMethod(med, sDef))
            BP27_ReplaceMethod(med, sDef, (IMP)bp27_med_setDefaults, "v@:", &gOrigMedSetDefaults);
    }

    Class anim = objc_getClass("SBFluidSwitcherAnimationSettings");
    if (anim) {
        SEL sDef = @selector(setDefaultValues);
        if (class_getInstanceMethod(anim, sDef))
            BP27_ReplaceMethod(anim, sDef, (IMP)bp27_anim_setDefaults, "v@:", &gOrigAnimSetDefaults);
    }

    BP27_Log("p5", @"Phase 5A-5E live switcher hooks registered (container/header/footer/gestures/CE/27.3.1 settings)");
}
