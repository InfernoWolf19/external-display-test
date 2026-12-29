// BP27PTR.m - Backport27 pointeruid daemon component (iPadOS 27.3.1 -> 16.0 / 20A8372).
// Loaded strictly into pointeruid via Backport27PTR.plist (arm64e).
// Zero hardcoded binary addresses: uses pure ObjC runtime + ivar access (safe against objc_direct getters).
//
// Faithful 27.3.1 changes ported (see specs/SLICE1-DAEMONS.md):
//   1. PUIDPointerShapeView drops +layerClass (CABackdropLayer -> plain CALayer).
//   2. hiddenForPerformanceReasons: hide PUIDPointerRenderingRootViewController.view when a display
//      has a systemPointerWindow (pointer renders exclusively through the system pointer portal).
//   3. Nil systemPointerScene guard in displayAttached:pointerRenderingScene:systemPointerScene:.
//   4. Hover-region ownership cleanup when moving pointer between displays (_movePointerToDisplay:),
//      preventing stale resize/hover shapes across display transitions.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <math.h>
#include <os/log.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <string.h>
#include <unistd.h>

static os_log_t gPTRLog;
static IMP gOrigSetSystemRenderingVC;
static IMP gOrigDisplayAttached;
static IMP gOrigCreatePortal;
static IMP gOrigMovePointerToDisplay;
static IMP gOrigDidReceivePointerEvent;
static IMP gOrigSettingsSetDefaults;
static _Thread_local int gSuppressSystemPortalDepth;

// Exact decoded iPadOS 27.3.1 PUIDPointerSettings shakeToFind defaults (0x100015cb0..0x100015d00).
static const NSInteger kBP27ShakeWiggleCount = 8;
static const double kBP27ShakeGestureInterval = 0.1;
static const double kBP27ShakeDecayInterval = 0.1;
static const double kBP27ShakeScaleFactor = 0.5;
static const double kBP27ShakeMaxScaleUpFactor = 5.0;
static const double kBP27ShakeSlopeVarianceThreshold = 0.2;
static const double kBP27ShakeScaleUpdateInterval = 1.0 / 120.0;

static CFAbsoluteTime gShakeLastTime;
static double gShakeLastDX;
static double gShakeLastDY;
static NSInteger gShakeFlips;
static double gShakeCurrentScale = 1.0;
static CFAbsoluteTime gShakeLastScaleUpdate;

// Runtime-resolved IOKit HID helpers inside pointeruid (avoids static IOKit link dependency).
typedef struct __IOHIDEvent *BP27IOHIDEventRef;
static double (*gFnHIDGetFloat)(BP27IOHIDEventRef event, uint32_t field);
static uint32_t (*gFnHIDGetType)(BP27IOHIDEventRef event);
static void bp27ptr_resolve_hid_syms(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gFnHIDGetType  = (uint32_t (*)(BP27IOHIDEventRef))dlsym(RTLD_DEFAULT, "IOHIDEventGetType");
        gFnHIDGetFloat = (double (*)(BP27IOHIDEventRef, uint32_t))dlsym(RTLD_DEFAULT, "IOHIDEventGetFloatValue");
    });
}
static const uint32_t kBP27HIDEventTypePointer = 17; // kIOHIDEventTypePointer
static const uint32_t kBP27HIDPointerX = (17U << 16) | 0U;
static const uint32_t kBP27HIDPointerY = (17U << 16) | 1U;

static bool bp27ptr_exists(const char *path) {
    struct stat st;
    return path && stat(path, &st) == 0;
}

static bool bp27ptr_switch_enabled(const char *name) {
    if (bp27ptr_exists("/var/jb/tmp/Backport27.off.all")) return false;
    if (bp27ptr_exists("/var/jb/tmp/Backport27.off.ptr")) return false;
    if (!name || !name[0]) return true;
    char buf[160];
    snprintf(buf, sizeof(buf), "/var/jb/tmp/Backport27.off.%s", name);
    return !bp27ptr_exists(buf);
}

static id bp27ptr_get_ivar_obj(id obj, const char *name) {
    if (!obj || !name) return nil;
    Ivar iv = class_getInstanceVariable(object_getClass(obj), name);
    return iv ? object_getIvar(obj, iv) : nil;
}

static bool bp27ptr_is_target_build(void) {
    char build[64] = {0};
    size_t len = sizeof(build) - 1;
    if (sysctlbyname("kern.osversion", build, &len, NULL, 0) != 0) return false;
    return strcmp(build, "20A8372") == 0;
}

// 1. iPadOS 27.3.1 (and 16.1+): PUIDPointerShapeView no longer overrides +layerClass to CABackdropLayer.
static Class bp27ptr_shape_layerClass(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return [CALayer class];
}

// 2. iPadOS 27.3.1 hiddenForPerformanceReasons:
//    PUIDDisplayContextFactoryImpl sets systemPointerWindow first and systemPointerRenderingController second.
//    When both are non-nil, this display has a system pointer scene and renders via portal view; hide the
//    rendering controller's root view so duplicate/stale pixels cannot remain on screen.
static void bp27ptr_ctx_setSystemRenderingVC(id self, SEL _cmd, id controller) {
    ((void (*)(id, SEL, id))gOrigSetSystemRenderingVC)(self, _cmd, controller);
    if (!controller || !bp27ptr_switch_enabled("ptr_hidden")) return;
    id sysWin = bp27ptr_get_ivar_obj(self, "_systemPointerWindow");
    if (!sysWin) return;
    UIViewController *renderVC = (UIViewController *)bp27ptr_get_ivar_obj(self, "_pointerRenderingController");
    if (renderVC && renderVC.viewLoaded) {
        [renderVC.view setHidden:YES];
        os_log_info(gPTRLog, "hiddenForPerformanceReasons: hid rendering root view for display context %{public}@", self);
    }
}

// 3. iPadOS 27.3.1 nil systemPointerScene guard in displayAttached:pointerRenderingScene:systemPointerScene:.
//    Scopes suppression of createPointerPortalSourceCollectionForClient: so 16.0 skips portal setup cleanly.
static id bp27ptr_createPortalSourceCollection(id self, SEL _cmd, id client) {
    if (gSuppressSystemPortalDepth > 0) {
        return nil;
    }
    return ((id (*)(id, SEL, id))gOrigCreatePortal)(self, _cmd, client);
}

static void bp27ptr_displayAttached(id self, SEL _cmd, id display, id renderingScene, id systemScene) {
    if (!systemScene && bp27ptr_switch_enabled("ptr_scene")) {
        os_log_info(gPTRLog, "displayAttached: nil systemPointerScene for display %{public}@ (skipping portal setup)", display);
        gSuppressSystemPortalDepth++;
        ((void (*)(id, SEL, id, id, id))gOrigDisplayAttached)(self, _cmd, display, renderingScene, nil);
        gSuppressSystemPortalDepth--;
        return;
    }
    ((void (*)(id, SEL, id, id, id))gOrigDisplayAttached)(self, _cmd, display, renderingScene, systemScene);
}

// 4. iPadOS 27.3.1 hover-region cleanup across display transitions (_movePointerToDisplay:).
//    Clears active hover regions held by non-system clients on the previous display so shapes (e.g. resize arrows) do not stick.
static void bp27ptr_clear_stale_hover_regions(id controller, id prevContext, id newContext) {
    NSMapTable *clientStates = (NSMapTable *)bp27ptr_get_ivar_obj(controller, "_pointerClientToClientStateMap");
    if (!clientStates || ![clientStates respondsToSelector:@selector(keyEnumerator)]) return;
    id prevSysClient = bp27ptr_get_ivar_obj(prevContext, "_systemPointerClient");
    id newSysClient = bp27ptr_get_ivar_obj(newContext, "_systemPointerClient");
    SEL selInvalidate = NSSelectorFromString(@"invalidateAutomaticRegionExitTimer");
    SEL selGetHover = NSSelectorFromString(@"activeHoverRegion");
    SEL selSetHover = NSSelectorFromString(@"setActiveHoverRegion:");
    SEL selSetHitState = NSSelectorFromString(@"setPreviousPointerEventActiveHoverRegionHitTestState:");
    NSUInteger cleared = 0;
    for (id client in [clientStates keyEnumerator]) {
        if (client == prevSysClient || client == newSysClient) continue;
        id state = [clientStates objectForKey:client];
        if (!state || ![state respondsToSelector:selGetHover] || ![state respondsToSelector:selSetHover]) continue;
        id region = ((id (*)(id, SEL))objc_msgSend)(state, selGetHover);
        if (!region) continue;
        if ([state respondsToSelector:selInvalidate]) {
            ((void (*)(id, SEL))objc_msgSend)(state, selInvalidate);
        }
        ((void (*)(id, SEL, id))objc_msgSend)(state, selSetHover, nil);
        if ([state respondsToSelector:selSetHitState]) {
            ((void (*)(id, SEL, NSInteger))objc_msgSend)(state, selSetHitState, 0);
        }
        cleared++;
    }
    if (cleared > 0) {
        os_log_info(gPTRLog, "movePointerToDisplay: cleared %lu stale non-system hover region(s)", (unsigned long)cleared);
    }
}

static void bp27ptr_apply_shake_scale(id controller, double scale) {
    id activeCtx = bp27ptr_get_ivar_obj(controller, "_activeDisplayContext");
    UIViewController *renderVC = (UIViewController *)bp27ptr_get_ivar_obj(activeCtx, "_pointerRenderingController");
    if (!renderVC || !renderVC.viewLoaded) return;
    UIView *v = renderVC.view;
    CGAffineTransform t = (scale > 1.01) ? CGAffineTransformMakeScale(scale, scale) : CGAffineTransformIdentity;
    [UIView animateWithDuration:(scale > 1.01) ? 0.12 : 0.20
                          delay:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ v.transform = t; }
                     completion:nil];
}

// Faithful 27.3.1 shakeToFind detector (verified 16.0 selector on PUIDPointerController).
static void bp27ptr_didReceivePointerEvent(id self, SEL _cmd, id provider, void *event) {
    ((void (*)(id, SEL, id, void *))gOrigDidReceivePointerEvent)(self, _cmd, provider, event);
    if (!event || !bp27ptr_switch_enabled("ptr_shake")) return;
    bp27ptr_resolve_hid_syms();
    if (!gFnHIDGetType || !gFnHIDGetFloat) return;
    BP27IOHIDEventRef ev = (BP27IOHIDEventRef)event;
    if (gFnHIDGetType(ev) != kBP27HIDEventTypePointer) return;

    double dx = gFnHIDGetFloat(ev, kBP27HIDPointerX);
    double dy = gFnHIDGetFloat(ev, kBP27HIDPointerY);
    double mag = hypot(dx, dy);
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    double dt = (gShakeLastTime > 0.0) ? (now - gShakeLastTime) : 0.0;

    if (dt > kBP27ShakeDecayInterval) {
        gShakeFlips = 0;
        if (gShakeCurrentScale > 1.01) {
            gShakeCurrentScale = 1.0;
            __weak id weakSelf = self;
            dispatch_async(dispatch_get_main_queue(), ^{
                id strongSelf = weakSelf;
                if (strongSelf) bp27ptr_apply_shake_scale(strongSelf, 1.0);
            });
        }
    } else if (mag > 6.0 && hypot(gShakeLastDX, gShakeLastDY) > 6.0) {
        double dot = dx * gShakeLastDX + dy * gShakeLastDY;
        if (dot < -kBP27ShakeSlopeVarianceThreshold * mag * hypot(gShakeLastDX, gShakeLastDY)) {
            if (dt <= kBP27ShakeGestureInterval) {
                gShakeFlips++;
            }
            if (gShakeFlips >= kBP27ShakeWiggleCount && (now - gShakeLastScaleUpdate) >= kBP27ShakeScaleUpdateInterval) {
                gShakeLastScaleUpdate = now;
                double next = MIN(kBP27ShakeMaxScaleUpFactor,
                                  1.0 + (double)(gShakeFlips - kBP27ShakeWiggleCount + 1) * kBP27ShakeScaleFactor);
                if (fabs(next - gShakeCurrentScale) > 0.05) {
                    gShakeCurrentScale = next;
                    __weak id weakSelf = self;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        id strongSelf = weakSelf;
                        if (strongSelf) bp27ptr_apply_shake_scale(strongSelf, next);
                    });
                }
            }
        }
    }
    gShakeLastTime = now;
    gShakeLastDX = dx;
    gShakeLastDY = dy;
}

// 5. Verified iPadOS 27.3.1 PUIDPointerSettings setDefaultValues (0x100015500..0x100015770).
static void bp27ptr_settings_setDefaults(id self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigSettingsSetDefaults)(self, _cmd);
    if (!bp27ptr_switch_enabled("ptr_settings")) return;
    if ([self respondsToSelector:@selector(setTapToClickButtonDownTime:)])
        ((void (*)(id, SEL, double))objc_msgSend)(self, @selector(setTapToClickButtonDownTime:), 0.073);
    if ([self respondsToSelector:@selector(setDelayBeforeUnhidingOnTrackpadTouchDown:)])
        ((void (*)(id, SEL, double))objc_msgSend)(self, @selector(setDelayBeforeUnhidingOnTrackpadTouchDown:), 0.125);
    if ([self respondsToSelector:@selector(setAutohideDurationForSystemPointer:)])
        ((void (*)(id, SEL, double))objc_msgSend)(self, @selector(setAutohideDurationForSystemPointer:), 3.25);
    if ([self respondsToSelector:@selector(setAutohideDurationForFocusedPointer:)])
        ((void (*)(id, SEL, double))objc_msgSend)(self, @selector(setAutohideDurationForFocusedPointer:), 3.25);
    if ([self respondsToSelector:@selector(setAutohideDurationForSystemPointerMouse:)])
        ((void (*)(id, SEL, double))objc_msgSend)(self, @selector(setAutohideDurationForSystemPointerMouse:), 8.0);
    if ([self respondsToSelector:@selector(setAutohideDurationForFocusedPointerMouse:)])
        ((void (*)(id, SEL, double))objc_msgSend)(self, @selector(setAutohideDurationForFocusedPointerMouse:), 8.0);
    if ([self respondsToSelector:@selector(setCustomMorphInitialVelocityProgressMultiplier:)])
        ((void (*)(id, SEL, double))objc_msgSend)(self, @selector(setCustomMorphInitialVelocityProgressMultiplier:), 20.0);
    SEL pressedSel = NSSelectorFromString(@"pressedScaleAnimationSettings");
    if ([self respondsToSelector:pressedSel]) {
        id ps = ((id (*)(id, SEL))objc_msgSend)(self, pressedSel);
        if (ps && [ps respondsToSelector:@selector(setDampingRatio:)])
            ((void (*)(id, SEL, double))objc_msgSend)(ps, @selector(setDampingRatio:), 1.0);
        if (ps && [ps respondsToSelector:@selector(setResponse:)])
            ((void (*)(id, SEL, double))objc_msgSend)(ps, @selector(setResponse:), 0.11);
    }
    SEL morphSel = NSSelectorFromString(@"customShapeMorphAnimationSettings");
    if ([self respondsToSelector:morphSel]) {
        id ms = ((id (*)(id, SEL))objc_msgSend)(self, morphSel);
        if (ms && [ms respondsToSelector:@selector(setDampingRatio:)])
            ((void (*)(id, SEL, double))objc_msgSend)(ms, @selector(setDampingRatio:), 1.0);
        if (ms && [ms respondsToSelector:@selector(setResponse:)])
            ((void (*)(id, SEL, double))objc_msgSend)(ms, @selector(setResponse:), 0.24);
    }
}

static void bp27ptr_movePointerToDisplay(id self, SEL _cmd, id displayContext) {
    id prev = bp27ptr_get_ivar_obj(self, "_activeDisplayContext");
    ((void (*)(id, SEL, id))gOrigMovePointerToDisplay)(self, _cmd, displayContext);
    if (prev != displayContext && bp27ptr_switch_enabled("ptr_hover")) {
        bp27ptr_clear_stale_hover_regions(self, prev, displayContext);
    }
}

static bool bp27ptr_replace_instance(Class cls, SEL sel, IMP newImp, IMP *outOrig) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return false;
    const char *types = method_getTypeEncoding(m);
    IMP prev = class_replaceMethod(cls, sel, newImp, types);
    if (!prev) prev = method_getImplementation(m);
    if (outOrig) *outOrig = prev;
    return true;
}

static bool bp27ptr_replace_class(Class cls, SEL sel, IMP newImp) {
    Class meta = object_getClass(cls);
    Method m = class_getClassMethod(cls, sel);
    if (!meta || !m) return false;
    class_replaceMethod(meta, sel, newImp, method_getTypeEncoding(m));
    return true;
}

__attribute__((constructor)) static void bp27ptr_init(void) {
    @autoreleasepool {
        gPTRLog = os_log_create("com.infernowolf19.backport27", "pointeruid");
        const char *pn = getprogname();
        if (!pn || strcmp(pn, "pointeruid") != 0) return;
        if (!bp27ptr_is_target_build()) {
            os_log_error(gPTRLog, "skipping pointeruid hooks: not build 20A8372");
            return;
        }
        if (!bp27ptr_switch_enabled(NULL)) {
            os_log_info(gPTRLog, "disabled by kill switch");
            return;
        }

        int installed = 0;
        if (bp27ptr_switch_enabled("ptr_layerclass")) {
            Class shapeCls = objc_getClass("PUIDPointerShapeView");
            if (shapeCls && bp27ptr_replace_class(shapeCls, @selector(layerClass), (IMP)bp27ptr_shape_layerClass)) {
                installed++;
            }
        }
        if (bp27ptr_switch_enabled("ptr_hidden")) {
            Class ctxCls = objc_getClass("PUIDDisplayContext");
            SEL sel = NSSelectorFromString(@"setSystemPointerRenderingController:");
            if (ctxCls && bp27ptr_replace_instance(ctxCls, sel, (IMP)bp27ptr_ctx_setSystemRenderingVC, &gOrigSetSystemRenderingVC)) {
                installed++;
            }
        }
        Class ctrlCls = objc_getClass("PUIDPointerController");
        if (ctrlCls) {
            if (bp27ptr_switch_enabled("ptr_scene")) {
                SEL selAttach = NSSelectorFromString(@"displayAttached:pointerRenderingScene:systemPointerScene:");
                SEL selPortal = NSSelectorFromString(@"createPointerPortalSourceCollectionForClient:");
                Class renderCls = objc_getClass("PUIDPointerRenderingRootViewController");
                bool okPortal = renderCls && bp27ptr_replace_instance(renderCls, selPortal, (IMP)bp27ptr_createPortalSourceCollection, &gOrigCreatePortal);
                if (okPortal && bp27ptr_replace_instance(ctrlCls, selAttach, (IMP)bp27ptr_displayAttached, &gOrigDisplayAttached)) {
                    installed++;
                }
            }
            if (bp27ptr_switch_enabled("ptr_hover")) {
                SEL selMove = NSSelectorFromString(@"_movePointerToDisplay:");
                if (bp27ptr_replace_instance(ctrlCls, selMove, (IMP)bp27ptr_movePointerToDisplay, &gOrigMovePointerToDisplay)) {
                    installed++;
                }
            }
            if (bp27ptr_switch_enabled("ptr_shake")) {
                SEL selEvt = NSSelectorFromString(@"pointerEventStreamProvider:didReceivePointerEvent:");
                if (bp27ptr_replace_instance(ctrlCls, selEvt, (IMP)bp27ptr_didReceivePointerEvent, &gOrigDidReceivePointerEvent)) {
                    installed++;
                }
            }
        }
        if (bp27ptr_switch_enabled("ptr_settings")) {
            Class setsCls = objc_getClass("PUIDPointerSettings");
            if (setsCls && bp27ptr_replace_instance(setsCls, @selector(setDefaultValues), (IMP)bp27ptr_settings_setDefaults, &gOrigSettingsSetDefaults)) {
                installed++;
            }
        }
        os_log_info(gPTRLog, "Backport27PTR loaded (20A8372): %d hook(s) installed", installed);
    }
}
