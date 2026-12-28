// BP27SwitcherAnimations.m - Ports Unicorn-verified iPadOS 27.3.1 (24C101)
// SBFluidSwitcherAnimationSettings home-gesture spring physics onto iPadOS 16.0 (20A8372).
//
// Ground-truth diff obtained by executing BOTH 16.0 (0x1c5f106fc) and 27.3.1 (0x22a44df90)
// -[SBFluidSwitcherAnimationSettings _setHomeGestureAnimationDefaultValues] directly in Unicorn 2.1.4
// (userInterfaceIdiom == 1 / iPad):
//   - Zeroes retargetImpulse on all 8 home-gesture springs (16.0 used 0.016-0.02, causing mid-gesture snap/jitter).
//   - Unifies top & bottom row zoom-down curves:
//       layout:   damping 1.10, response 0.375, retarget 0.0  (16.0 top row was 0.425)
//       position: damping 0.86, response 0.550, retarget 0.0  (16.0 was 0.86/0.50 & 0.88/0.45)
//       scale:    damping 0.80, response 0.500, retarget 0.0  (16.0 was 0.90/0.50 & 0.96/0.40)

#import "Compat/BP27Compat.h"
#import <objc/message.h>

static IMP gOrigSetHomeGestureDefaults;

static void bp27_apply_spring(id settingsObj, const char *ivarName, double damping, double response, double retarget) {
    id spring = BP27_GetObjIvar(settingsObj, ivarName);
    if (!spring) return;
    SEL sD = NSSelectorFromString(@"setDampingRatio:");
    SEL sR = NSSelectorFromString(@"setResponse:");
    SEL sI = NSSelectorFromString(@"setRetargetImpulse:");
    if ([spring respondsToSelector:sD]) ((void (*)(id, SEL, double))objc_msgSend)(spring, sD, damping);
    if ([spring respondsToSelector:sR]) ((void (*)(id, SEL, double))objc_msgSend)(spring, sR, response);
    if ([spring respondsToSelector:sI]) ((void (*)(id, SEL, double))objc_msgSend)(spring, sI, retarget);
}

static void bp27_hook_setHomeGestureDefaults(id self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigSetHomeGestureDefaults)(self, _cmd);
    if (!BP27_SwitchEnabled("switcher_animations")) return;

    bp27_apply_spring(self, "_homeGestureBottomRowZoomDownLayoutSettings",   1.10, 0.375, 0.0);
    bp27_apply_spring(self, "_homeGestureBottomRowZoomDownPositionSettings", 0.86, 0.550, 0.0);
    bp27_apply_spring(self, "_homeGestureBottomRowZoomDownScaleSettings",    0.80, 0.500, 0.0);
    bp27_apply_spring(self, "_homeGestureCenterRowZoomUpSettings",           1.10, 0.300, 0.0);
    bp27_apply_spring(self, "_homeGestureEdgeRowZoomUpSettings",             1.10, 0.340, 0.0);
    bp27_apply_spring(self, "_homeGestureTopRowZoomDownLayoutSettings",      1.10, 0.375, 0.0);
    bp27_apply_spring(self, "_homeGestureTopRowZoomDownPositionSettings",    0.86, 0.550, 0.0);
    bp27_apply_spring(self, "_homeGestureTopRowZoomDownScaleSettings",       0.80, 0.500, 0.0);

    BP27_Log("anim", @"applied 27.3.1 verified home-gesture spring physics (8 springs)");
}

void BP27_RegisterSwitcherAnimations(void) {
    Class cls = objc_getClass("SBFluidSwitcherAnimationSettings");
    if (!cls) {
        BP27_Anomaly("anim", @"SBFluidSwitcherAnimationSettings missing");
        return;
    }
    SEL sel = NSSelectorFromString(@"_setHomeGestureAnimationDefaultValues");
    if (!class_getInstanceMethod(cls, sel)) {
        BP27_Anomaly("anim", @"_setHomeGestureAnimationDefaultValues missing");
        return;
    }
    BP27_ReplaceMethod(cls, sel, (IMP)bp27_hook_setHomeGestureDefaults, "v@:", &gOrigSetHomeGestureDefaults);
}
