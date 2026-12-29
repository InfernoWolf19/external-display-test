// BP27SwitcherAnimations.m - Ports Unicorn-verified iPadOS 27.3.1 (24C101)
// SBFluidSwitcherAnimationSettings physics onto iPadOS 16.0 (20A8372).
//
// Ground-truth diffs obtained by executing BOTH 16.0 and 27.3.1 ARM64e bytecode directly in Unicorn 2.1.4
// (userInterfaceIdiom == 1 / iPad):
//   1. _setHomeGestureAnimationDefaultValues (16.0 0x1c5f106fc vs 27.3.1 0x22a44df90):
//      - Zeroes retargetImpulse on all 8 home-gesture springs (16.0 used 0.016-0.02, causing mid-gesture snap/jitter).
//      - Unifies top & bottom row zoom-down curves:
//          layout:   damping 1.10, response 0.375, retarget 0.0  (16.0 top row was 0.425)
//          position: damping 0.86, response 0.550, retarget 0.0  (16.0 was 0.86/0.50 & 0.88/0.45)
//          scale:    damping 0.80, response 0.500, retarget 0.0  (16.0 was 0.90/0.50 & 0.96/0.40)
//   2. setDefaultValues (16.0 0x1c5f0f074 vs 27.3.1 0x22a44bfd4):
//      - homeScreenOpacitySettings: damping 1.0, response 0.230 (16.0 was 0.601 / 0.444; eliminates bouncy slow fade).
//      - Verified zero diffs in _setTopAffordanceTransitionDefaultValues (13/13),
//        _setEntityPresentationDefaultValues (1/1), and _setKeyboardShortcutDefaultValues (4/4).

#import "Compat/BP27Compat.h"
#import <objc/message.h>

static IMP gOrigSetDefaultValues;
static IMP gOrigSetHomeGestureDefaults;

static void bp27_apply_spring(id settingsObj, const char *ivarName, double damping, double response, BOOL setRetarget, double retarget) {
    id spring = BP27_GetObjIvar(settingsObj, ivarName);
    if (!spring) return;
    SEL sD = NSSelectorFromString(@"setDampingRatio:");
    SEL sR = NSSelectorFromString(@"setResponse:");
    SEL sI = NSSelectorFromString(@"setRetargetImpulse:");
    if ([spring respondsToSelector:sD]) ((void (*)(id, SEL, double))objc_msgSend)(spring, sD, damping);
    if ([spring respondsToSelector:sR]) ((void (*)(id, SEL, double))objc_msgSend)(spring, sR, response);
    if (setRetarget && [spring respondsToSelector:sI]) ((void (*)(id, SEL, double))objc_msgSend)(spring, sI, retarget);
}

static void bp27_hook_setDefaultValues(id self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigSetDefaultValues)(self, _cmd);
    if (!BP27_SwitchEnabled("switcher_animations")) return;

    bp27_apply_spring(self, "_homeScreenOpacitySettings", 1.0, 0.230, NO, 0.0);
    BP27_Log("anim", @"applied 27.3.1 verified setDefaultValues physics (homeScreenOpacitySettings 1.0/0.230)");
}

static void bp27_hook_setHomeGestureDefaults(id self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigSetHomeGestureDefaults)(self, _cmd);
    if (!BP27_SwitchEnabled("switcher_animations")) return;

    bp27_apply_spring(self, "_homeGestureBottomRowZoomDownLayoutSettings",   1.10, 0.375, YES, 0.0);
    bp27_apply_spring(self, "_homeGestureBottomRowZoomDownPositionSettings", 0.86, 0.550, YES, 0.0);
    bp27_apply_spring(self, "_homeGestureBottomRowZoomDownScaleSettings",    0.80, 0.500, YES, 0.0);
    bp27_apply_spring(self, "_homeGestureCenterRowZoomUpSettings",           1.10, 0.300, YES, 0.0);
    bp27_apply_spring(self, "_homeGestureEdgeRowZoomUpSettings",             1.10, 0.340, YES, 0.0);
    bp27_apply_spring(self, "_homeGestureTopRowZoomDownLayoutSettings",      1.10, 0.375, YES, 0.0);
    bp27_apply_spring(self, "_homeGestureTopRowZoomDownPositionSettings",    0.86, 0.550, YES, 0.0);
    bp27_apply_spring(self, "_homeGestureTopRowZoomDownScaleSettings",       0.80, 0.500, YES, 0.0);

    BP27_Log("anim", @"applied 27.3.1 verified home-gesture spring physics (8 springs)");
}

void BP27_RegisterSwitcherAnimations(void) {
    Class cls = objc_getClass("SBFluidSwitcherAnimationSettings");
    if (!cls) {
        BP27_Anomaly("anim", @"SBFluidSwitcherAnimationSettings missing");
        return;
    }
    SEL defSel = NSSelectorFromString(@"setDefaultValues");
    if (class_getInstanceMethod(cls, defSel)) {
        BP27_ReplaceMethod(cls, defSel, (IMP)bp27_hook_setDefaultValues, "v@:", &gOrigSetDefaultValues);
    } else {
        BP27_Anomaly("anim", @"setDefaultValues missing on SBFluidSwitcherAnimationSettings");
    }
    SEL hgSel = NSSelectorFromString(@"_setHomeGestureAnimationDefaultValues");
    if (class_getInstanceMethod(cls, hgSel)) {
        BP27_ReplaceMethod(cls, hgSel, (IMP)bp27_hook_setHomeGestureDefaults, "v@:", &gOrigSetHomeGestureDefaults);
    } else {
        BP27_Anomaly("anim", @"_setHomeGestureAnimationDefaultValues missing");
    }
}
