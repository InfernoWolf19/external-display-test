// BP27MilestoneC.m - Live SpringBoard hooks wired directly to a2c27-lifted iPadOS 27.3.1
// modifier functions (BP27MilestoneCLift.gen.c). Zero uncalled aliases, zero raw 27.3.1 pointers.
//
// Hooked 16.0 classes -> lifted 27.3.1 ARM64e functions:
//   - SBContinuousExposeRootSwitcherModifier shouldScaleContentToFillBoundsAtIndex:
//       -> bp27_mc_ce_rootScaleToFill (0x22ab322cc)
//   - SBContinuousExposeRootSwitcherModifier shouldUseNonuniformSnapshotScalingForLayoutRole:inAppLayout:
//       -> bp27_mc_ce_rootNonuniform (0x22ab322d4)
//   - SBItemResizeGestureSwitcherModifier maskedCornersForIndex:
//       -> bp27_mc_resize_maskedCorners (0x22abdd494)
//   - SBHomeGestureSwitcherModifier _switcherCardScale
//       -> bp27_mc_home_cardScale (0x22a967004)
//
// Kill switch: <jbroot>/tmp/Backport27.off.lift_switcher (default ON)

#import "Compat/BP27Compat.h"
#import "WindowManager/BP27WindowingModeCoordinator.h"
#import <objc/runtime.h>
#include <string.h>

extern BP27WindowingMode BP27_CurrentLiveMode(void);
static inline uint64_t bp27_sel_u64(SEL s) { uint64_t v = 0; memcpy(&v, &s, sizeof(s)); return v; }
extern const char *bp27_mc_preflight_all(void);
extern uint64_t bp27_mc_ce_rootScaleToFill(uint64_t self_, uint64_t cmd_, uint64_t index_);
extern uint64_t bp27_mc_ce_rootNonuniform(uint64_t self_, uint64_t cmd_, uint64_t role_, uint64_t layout_);
extern uint64_t bp27_mc_resize_maskedCorners(uint64_t self_, uint64_t cmd_, uint64_t index_);
extern double   bp27_mc_home_cardScale(uint64_t self_, uint64_t cmd_);

static BOOL gMCLiftReady;
static IMP gOrigCERootScaleToFill;
static IMP gOrigCERootNonuniform;
static IMP gOrigResizeMaskedCorners;
static IMP gOrigHomeCardScale;

static BOOL bp27_mc_active(void) {
    return gMCLiftReady && BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("lift_switcher");
}

static BOOL bp27_mc_hook_ceRootScaleToFill(id self, SEL _cmd, NSUInteger index) {
    if (bp27_mc_active() && BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        return bp27_mc_ce_rootScaleToFill((uint64_t)(uintptr_t)self, bp27_sel_u64(_cmd), (uint64_t)index) != 0;
    }
    return gOrigCERootScaleToFill ? ((BOOL (*)(id, SEL, NSUInteger))gOrigCERootScaleToFill)(self, _cmd, index) : NO;
}

static BOOL bp27_mc_hook_ceRootNonuniform(id self, SEL _cmd, long long role, id layout) {
    if (bp27_mc_active() && BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        return bp27_mc_ce_rootNonuniform((uint64_t)(uintptr_t)self, bp27_sel_u64(_cmd), (uint64_t)role, (uint64_t)(uintptr_t)layout) != 0;
    }
    return gOrigCERootNonuniform ? ((BOOL (*)(id, SEL, long long, id))gOrigCERootNonuniform)(self, _cmd, role, layout) : NO;
}

static unsigned long long bp27_mc_hook_resizeMaskedCorners(id self, SEL _cmd, NSUInteger index) {
    if (bp27_mc_active() && BP27_CurrentLiveMode() == BP27WindowingModeWindowed) {
        return (unsigned long long)bp27_mc_resize_maskedCorners((uint64_t)(uintptr_t)self, bp27_sel_u64(_cmd), (uint64_t)index);
    }
    return gOrigResizeMaskedCorners ? ((unsigned long long (*)(id, SEL, NSUInteger))gOrigResizeMaskedCorners)(self, _cmd, index) : 0ULL;
}

static double bp27_mc_hook_homeCardScale(id self, SEL _cmd) {
    if (bp27_mc_active() && BP27_CurrentLiveMode() == BP27WindowingModeWindowed) {
        double s = bp27_mc_home_cardScale((uint64_t)(uintptr_t)self, bp27_sel_u64(_cmd));
        if (s > 0.25 && s <= 1.0) return s;
    }
    return gOrigHomeCardScale ? ((double (*)(id, SEL))gOrigHomeCardScale)(self, _cmd) : 0.75;
}

void BP27_RegisterMilestoneC(void) {
    if (!BP27_SwitchEnabled("lift_switcher")) return;
    const char *miss = bp27_mc_preflight_all();
    if (miss) {
        BP27_Anomaly("mc", @"BP27MilestoneCLift preflight missing: %s", miss);
        return;
    }
    gMCLiftReady = YES;
    int installed = 0;

    Class ceRoot = objc_getClass("SBContinuousExposeRootSwitcherModifier");
    if (ceRoot) {
        SEL s1 = NSSelectorFromString(@"shouldScaleContentToFillBoundsAtIndex:");
        SEL s2 = NSSelectorFromString(@"shouldUseNonuniformSnapshotScalingForLayoutRole:inAppLayout:");
        if (class_getInstanceMethod(ceRoot, s1)) {
            BP27_ReplaceMethod(ceRoot, s1, (IMP)bp27_mc_hook_ceRootScaleToFill, "B@:Q", &gOrigCERootScaleToFill);
            installed++;
        }
        if (class_getInstanceMethod(ceRoot, s2)) {
            BP27_ReplaceMethod(ceRoot, s2, (IMP)bp27_mc_hook_ceRootNonuniform, "B@:q@", &gOrigCERootNonuniform);
            installed++;
        }
    }

    Class resize = objc_getClass("SBItemResizeGestureSwitcherModifier");
    if (resize) {
        SEL sM = NSSelectorFromString(@"maskedCornersForIndex:");
        if (class_getInstanceMethod(resize, sM)) {
            BP27_ReplaceMethod(resize, sM, (IMP)bp27_mc_hook_resizeMaskedCorners, "Q@:Q", &gOrigResizeMaskedCorners);
            installed++;
        }
    }

    Class home = objc_getClass("SBHomeGestureSwitcherModifier");
    if (home) {
        SEL sC = NSSelectorFromString(@"_switcherCardScale");
        if (class_getInstanceMethod(home, sC)) {
            BP27_ReplaceMethod(home, sC, (IMP)bp27_mc_hook_homeCardScale, "d@:", &gOrigHomeCardScale);
            installed++;
        }
    }

    BP27_Log("mc", @"BP27MilestoneCLift preflight OK (4/4 lifted 27.3.1 modifier methods, %d live hook(s) installed)", installed);
}
