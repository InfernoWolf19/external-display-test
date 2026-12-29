// BP27TopAffordance.m - LIVE hooks on 16.0's real SBTopAffordanceViewController.
// In iPadOS 27.3.1, Apple removed SBTopAffordanceDotsView and unified SBTopAffordanceViewController
// with SWKWindowControlsViewController (SystemUIWindowingKit).
//
// Live behavior (kill switch: Backport27.off.top_affordance):
//   1. Mounts real traffic-light window controls (Close / Minimize / Full Screen / Tile / Move to Display)
//      in the window's top-leading corner (trailing in RTL) on vc.view.superview
//      (SBMedusaDecoratedDeviceApplicationSceneViewController's view), NOT offset right of the centered
//      three-dots pill.
//   2. Hides ALL stock 16.0 pill chrome (_dotsView, _pillContentsView, _pillBackgroundContainerView,
//      _pillBackgroundView, _captureOnlyPillBackgroundView, _pillShadowView) whenever traffic lights
//      are active, and restores them cleanly when disabled.
//   3. Tracks ALL 16.0 hide/presence/dismiss paths (setHidden:, setHidden:forReason:animated:,
//      affordancePresenceController:didChangeToPresence:, dismissAnimated:, viewDidDisappear:,
//      viewDidLayoutSubviews) and resets interaction state + hides synchronously BEFORE firing
//      _closeAction so zero blur capsule can ever linger across app close/reopen.
//
// Zero hardcoded addresses. Zero dealloc/.cxx_destruct hooks.

#import "Compat/BP27Compat.h"
#import "WindowControls/BP27WindowControls.h"
#import "WindowManager/BP27WindowingModeCoordinator.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <notify.h>
#include <unistd.h>

extern BP27WindowingMode BP27_CurrentLiveMode(void);

static const void *kBP27ControlsVCKey = &kBP27ControlsVCKey;
static const void *kBP27ControlsWrapperKey = &kBP27ControlsWrapperKey;
static const void *kBP27WrapperConstraintsKey = &kBP27WrapperConstraintsKey;
static const void *kBP27WrapperHostKey = &kBP27WrapperHostKey;
static const void *kBP27LastMenuArgsKey = &kBP27LastMenuArgsKey;
static const void *kBP27BridgeKey = &kBP27BridgeKey;
static const void *kBP27DoubleTapKey = &kBP27DoubleTapKey;

static NSHashTable<UIViewController *> *gLiveAffordances;
static IMP gOrigViewDidLoad;
static IMP gOrigViewDidLayout;
static IMP gOrigViewDidDisappear;
static IMP gOrigUpdateMenu;
static IMP gOrigSetHidden;
static IMP gOrigSetHiddenReason;
static IMP gOrigDidChangePresence;
static IMP gOrigSetOverrideStyle;
static IMP gOrigSetHighlighted;
static IMP gOrigDismissAnimated;

static BOOL bp27_should_show_traffic_lights(void) {
    if (!BP27_SwitchEnabled("top_affordance")) return NO;
    BP27WindowingMode mode = BP27_CurrentLiveMode();
    if (mode == BP27WindowingModeWindowed) return YES;
    char p[1024];
    snprintf(p, sizeof(p), "%s/Backport27.enable.top_affordance_traffic_lights", BP27_TmpDir());
    return (mode == BP27WindowingModeStageManager) && (access(p, F_OK) == 0);
}

static BOOL bp27_is_affordance_hidden(UIViewController *vc) {
    if (!vc || !vc.isViewLoaded) return YES;
    if (!vc.view.superview || !vc.view.window) return YES;
    if (vc.view.hidden || vc.view.alpha <= 0.01) return YES;
    if ([vc respondsToSelector:@selector(isHidden)]) {
        if (((BOOL (*)(id, SEL))objc_msgSend)(vc, @selector(isHidden))) return YES;
    }
    return NO;
}

static void bp27_set_stock_pill_hidden(UIViewController *vc, BOOL hide) {
    static const char *const kPillIvars[] = {
        "_dotsView",
        "_pillContentsView",
        "_pillBackgroundContainerView",
        "_pillBackgroundView",
        "_captureOnlyPillBackgroundView",
        "_pillShadowView",
    };
    for (size_t i = 0; i < sizeof(kPillIvars) / sizeof(kPillIvars[0]); i++) {
        UIView *v = BP27_GetObjIvar(vc, kPillIvars[i]);
        if ([v isKindOfClass:[UIView class]]) {
            v.hidden = hide;
            if (hide) v.alpha = 0.0;
            else if (i == 0 || i == 1) v.alpha = 1.0;
        }
    }
}

static void bp27_hide_and_reset_wrapper(UIViewController *vc, BOOL detach) {
    BP27WindowControlsViewController *controls = objc_getAssociatedObject(vc, kBP27ControlsVCKey);
    if (controls) {
        [controls resetInteractionState];
    }
    BP27WindowControlsWrapperView *wrapper = objc_getAssociatedObject(vc, kBP27ControlsWrapperKey);
    if (wrapper) {
        [wrapper.layer removeAllAnimations];
        wrapper.hidden = YES;
        wrapper.alpha = 0.0;
        if (detach && wrapper.superview) {
            NSArray<NSLayoutConstraint *> *old = objc_getAssociatedObject(vc, kBP27WrapperConstraintsKey);
            if (old) [NSLayoutConstraint deactivateConstraints:old];
            objc_setAssociatedObject(vc, kBP27WrapperConstraintsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(vc, kBP27WrapperHostKey, nil, OBJC_ASSOCIATION_ASSIGN);
            [wrapper removeFromSuperview];
        }
    }
}

static void bp27_fire_ui_action(UIViewController *vc, const char *ivarName) {
    id action = BP27_GetObjIvar(vc, ivarName);
    if (!action) return;
    SEL performSel = NSSelectorFromString(@"performWithSender:target:");
    if ([action respondsToSelector:performSel]) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(action, performSel, vc, nil);
    }
}

@interface BP27TopAffordanceControlsBridge : NSObject <BP27WindowControlsViewControllerDelegate>
@property (nonatomic, weak) UIViewController *affordanceVC;
@end

@implementation BP27TopAffordanceControlsBridge
- (void)windowControlsViewControllerDidTapClose:(BP27WindowControlsViewController *)controller {
    (void)controller;
    UIViewController *vc = self.affordanceVC;
    if (!vc) return;
    // Hide & tear down blur synchronously BEFORE firing _closeAction so iOS 16.0
    // CoreAnimation cannot snapshot a lingering CABackdropLayer during close/reopen.
    bp27_hide_and_reset_wrapper(vc, YES);
    bp27_fire_ui_action(vc, "_closeAction");
}
- (void)windowControlsViewControllerDidTapMinimize:(BP27WindowControlsViewController *)controller {
    (void)controller;
    UIViewController *vc = self.affordanceVC;
    if (!vc) return;
    bp27_hide_and_reset_wrapper(vc, NO);
    bp27_fire_ui_action(vc, "_removeFromSetAction");
}
- (void)windowControlsViewControllerDidTapMoveToDisplay:(BP27WindowControlsViewController *)controller {
    (void)controller;
    if (self.affordanceVC) bp27_fire_ui_action(self.affordanceVC, "_moveToDisplayAction");
}
- (void)bp27_handleDoubleTapToZoom:(UITapGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateEnded) return;
    if (!BP27_SwitchEnabled("top_affordance") || BP27_CurrentLiveMode() == BP27WindowingModeOff) return;
    if (!CFPreferencesGetAppBooleanValue(CFSTR("SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled"),
                                         CFSTR("com.apple.springboard"), NULL)) return;
    if (self.affordanceVC) bp27_fire_ui_action(self.affordanceVC, "_maximizationAction");
}
- (void)windowControlsViewController:(BP27WindowControlsViewController *)controller didSelectTilingZone:(BP27TilingZone)zone {
    (void)controller;
    UIViewController *vc = self.affordanceVC;
    if (!vc) return;
    switch (zone) {
        case BP27TilingZoneFullScreen: bp27_fire_ui_action(vc, "_fullScreenAction"); break;
        case BP27TilingZoneLeftHalf:   bp27_fire_ui_action(vc, "_leftSplitAction"); break;
        case BP27TilingZoneRightHalf:  bp27_fire_ui_action(vc, "_rightSplitAction"); break;
        default:                       bp27_fire_ui_action(vc, "_maximizationAction"); break;
    }
}
@end

static void bp27_attach_wrapper_to_host(UIViewController *vc, BP27WindowControlsWrapperView *wrapper, UIView *host) {
    UIView *curHost = objc_getAssociatedObject(vc, kBP27WrapperHostKey);
    if (curHost == host && wrapper.superview == host) {
        [host bringSubviewToFront:wrapper];
        return;
    }
    NSArray<NSLayoutConstraint *> *old = objc_getAssociatedObject(vc, kBP27WrapperConstraintsKey);
    if (old) [NSLayoutConstraint deactivateConstraints:old];
    [wrapper removeFromSuperview];

    wrapper.translatesAutoresizingMaskIntoConstraints = NO;
    [host addSubview:wrapper];
    [host bringSubviewToFront:wrapper];

    BOOL rtl = ([UIApplication sharedApplication].userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft);
    NSLayoutConstraint *hPin = rtl
        ? [wrapper.trailingAnchor constraintEqualToAnchor:host.trailingAnchor constant:-14.0]
        : [wrapper.leadingAnchor constraintEqualToAnchor:host.leadingAnchor constant:14.0];
    // Anchor vertically in the top chrome band of the app window (never offscreen, never shifted center).
    NSLayoutConstraint *vPin = [wrapper.topAnchor constraintEqualToAnchor:host.topAnchor constant:8.0];
    NSArray<NSLayoutConstraint *> *constraints = @[
        hPin,
        vPin,
        [wrapper.widthAnchor constraintEqualToConstant:96.0],
        [wrapper.heightAnchor constraintEqualToConstant:32.0],
    ];
    [NSLayoutConstraint activateConstraints:constraints];
    objc_setAssociatedObject(vc, kBP27WrapperConstraintsKey, constraints, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(vc, kBP27WrapperHostKey, host, OBJC_ASSOCIATION_ASSIGN);
}

static void bp27_sync_traffic_lights(UIViewController *vc) {
    if (!vc.isViewLoaded) return;
    BOOL wantTrafficLights = bp27_should_show_traffic_lights();
    BP27WindowControlsWrapperView *wrapper = objc_getAssociatedObject(vc, kBP27ControlsWrapperKey);

    if (!wantTrafficLights) {
        bp27_hide_and_reset_wrapper(vc, YES);
        bp27_set_stock_pill_hidden(vc, NO);
        return;
    }

    UIView *host = vc.view.superview;
    if (!host || !vc.view.window) {
        bp27_hide_and_reset_wrapper(vc, YES);
        return;
    }

    if (!wrapper) {
        BP27TopAffordanceControlsBridge *bridge = [BP27TopAffordanceControlsBridge new];
        bridge.affordanceVC = vc;
        BP27WindowControlsViewController *controls = [[BP27WindowControlsViewController alloc] initWithElements:BP27WindowControlElementAll];
        controls.delegate = bridge;
        controls.placement = ([UIApplication sharedApplication].userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)
            ? BP27WindowControlPlacementTrailing
            : BP27WindowControlPlacementLeading;
        controls.supportsMoveToDisplay = (BP27_GetObjIvar(vc, "_moveToDisplayAction") != nil);
        wrapper = [[BP27WindowControlsWrapperView alloc] initWithWindowControlsView:controls.view];
        objc_setAssociatedObject(vc, kBP27BridgeKey, bridge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(vc, kBP27ControlsVCKey, controls, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(vc, kBP27ControlsWrapperKey, wrapper, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    bp27_attach_wrapper_to_host(vc, wrapper, host);
    bp27_set_stock_pill_hidden(vc, YES);

    BOOL hidden = bp27_is_affordance_hidden(vc);
    if (hidden) {
        bp27_hide_and_reset_wrapper(vc, NO);
    } else {
        wrapper.hidden = NO;
        wrapper.alpha = 1.0;
    }

    BP27WindowControlsViewController *controls = objc_getAssociatedObject(vc, kBP27ControlsVCKey);
    if (controls) {
        controls.placement = ([UIApplication sharedApplication].userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)
            ? BP27WindowControlPlacementTrailing
            : BP27WindowControlPlacementLeading;
        controls.supportsMoveToDisplay = (BP27_GetObjIvar(vc, "_moveToDisplayAction") != nil);
        [controls updateAdaptiveStyle:vc.overrideUserInterfaceStyle adaptive:YES];
    }

    // Wire real 27.3.1 SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled setting live.
    BOOL wantDoubleTap = BP27_SwitchEnabled("top_affordance") &&
                         (BP27_CurrentLiveMode() != BP27WindowingModeOff) &&
                         CFPreferencesGetAppBooleanValue(CFSTR("SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled"),
                                                         CFSTR("com.apple.springboard"), NULL);
    UITapGestureRecognizer *dt = objc_getAssociatedObject(vc, kBP27DoubleTapKey);
    if (wantDoubleTap && !dt) {
        BP27TopAffordanceControlsBridge *bridge = objc_getAssociatedObject(vc, kBP27BridgeKey);
        if (!bridge) {
            bridge = [BP27TopAffordanceControlsBridge new];
            bridge.affordanceVC = vc;
            objc_setAssociatedObject(vc, kBP27BridgeKey, bridge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        dt = [[UITapGestureRecognizer alloc] initWithTarget:bridge action:@selector(bp27_handleDoubleTapToZoom:)];
        dt.numberOfTapsRequired = 2;
        dt.cancelsTouchesInView = NO;
        dt.delaysTouchesBegan = NO;
        [vc.view addGestureRecognizer:dt];
        objc_setAssociatedObject(vc, kBP27DoubleTapKey, dt, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (dt) {
        dt.enabled = wantDoubleTap;
    }
}

static void bp27_ta_viewDidLoad(UIViewController *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigViewDidLoad)(self, _cmd);
    if (!BP27_SwitchEnabled("top_affordance")) return;
    if (gLiveAffordances) [gLiveAffordances addObject:self];
    bp27_sync_traffic_lights(self);
}

static void bp27_ta_viewDidLayoutSubviews(UIViewController *self, SEL _cmd) {
    if (gOrigViewDidLayout) {
        ((void (*)(id, SEL))gOrigViewDidLayout)(self, _cmd);
    }
    if (!BP27_SwitchEnabled("top_affordance")) return;
    bp27_sync_traffic_lights(self);
}

static void bp27_ta_viewDidDisappear(UIViewController *self, SEL _cmd, BOOL animated) {
    bp27_hide_and_reset_wrapper(self, YES);
    if (gOrigViewDidDisappear) {
        ((void (*)(id, SEL, BOOL))gOrigViewDidDisappear)(self, _cmd, animated);
    }
}

static void bp27_ta_updateContextMenu(UIViewController *self, SEL _cmd,
                                      long long role, long long spaceCfg,
                                      long long floatingCfg, long long orientation, BOOL isZoomed) {
    // Fix 16.0 bug where Zoom/Unzoom title lags one menu open behind:
    // set _maximizationAction title BEFORE stock builds the UIMenu (matching 16.2/27.3.1 order).
    NSString *wantTitle = isZoomed ? @"Unzoom" : @"Zoom";
    if (BP27_SwitchEnabled("top_affordance")) {
        UIAction *maxAction = BP27_GetObjIvar(self, "_maximizationAction");
        if (maxAction && [maxAction respondsToSelector:@selector(setTitle:)]) {
            maxAction.title = wantTitle;
        }
    }
    if (gOrigUpdateMenu) {
        ((void (*)(id, SEL, long long, long long, long long, long long, BOOL))gOrigUpdateMenu)(
            self, _cmd, role, spaceCfg, floatingCfg, orientation, isZoomed);
    }
    if (!BP27_SwitchEnabled("top_affordance")) return;

    UIAction *builtAction = BP27_GetObjIvar(self, "_maximizationAction");
    if (builtAction && [builtAction respondsToSelector:@selector(title)] &&
        [builtAction respondsToSelector:@selector(setTitle:)] &&
        ![builtAction.title isEqualToString:wantTitle]) {
        builtAction.title = wantTitle;
        if (gOrigUpdateMenu) {
            ((void (*)(id, SEL, long long, long long, long long, long long, BOOL))gOrigUpdateMenu)(
                self, _cmd, role, spaceCfg, floatingCfg, orientation, isZoomed);
        }
    }

    NSArray *args = @[@(role), @(spaceCfg), @(floatingCfg), @(orientation), @(isZoomed)];
    objc_setAssociatedObject(self, kBP27LastMenuArgsKey, args, OBJC_ASSOCIATION_COPY_NONATOMIC);
    bp27_sync_traffic_lights(self);
}

static void bp27_ta_setHidden(UIViewController *self, SEL _cmd, BOOL hidden) {
    ((void (*)(id, SEL, BOOL))gOrigSetHidden)(self, _cmd, hidden);
    if (hidden) {
        bp27_hide_and_reset_wrapper(self, NO);
    } else {
        bp27_sync_traffic_lights(self);
    }
}

static void bp27_ta_setHiddenForReason(UIViewController *self, SEL _cmd, BOOL hidden, id reason, BOOL animated) {
    ((void (*)(id, SEL, BOOL, id, BOOL))gOrigSetHiddenReason)(self, _cmd, hidden, reason, animated);
    if (!BP27_SwitchEnabled("top_affordance")) return;
    if (hidden || bp27_is_affordance_hidden(self)) {
        bp27_hide_and_reset_wrapper(self, NO);
    } else {
        bp27_sync_traffic_lights(self);
    }
}

// Verified in dsc160 @ 0x1c6457c4c: presence == 0 -> VISIBLE (alpha=1.0); presence != 0 -> HIDDEN (alpha=0.0).
static void bp27_ta_didChangeToPresence(UIViewController *self, SEL _cmd, id controller, long long presence) {
    ((void (*)(id, SEL, id, long long))gOrigDidChangePresence)(self, _cmd, controller, presence);
    if (!BP27_SwitchEnabled("top_affordance")) return;
    if (presence != 0 || !bp27_should_show_traffic_lights()) {
        bp27_hide_and_reset_wrapper(self, NO);
    } else {
        bp27_sync_traffic_lights(self);
    }
    if (bp27_should_show_traffic_lights()) {
        bp27_set_stock_pill_hidden(self, YES);
    }
}

static void bp27_ta_setOverrideStyle(UIViewController *self, SEL _cmd, long long style) {
    ((void (*)(id, SEL, long long))gOrigSetOverrideStyle)(self, _cmd, style);
    BP27WindowControlsViewController *controls = objc_getAssociatedObject(self, kBP27ControlsVCKey);
    if (controls) {
        [controls updateAdaptiveStyle:(UIUserInterfaceStyle)style adaptive:YES];
    }
}

static void bp27_ta_setHighlighted(UIViewController *self, SEL _cmd, BOOL highlighted) {
    ((void (*)(id, SEL, BOOL))gOrigSetHighlighted)(self, _cmd, highlighted);
    BP27WindowControlsViewController *controls = objc_getAssociatedObject(self, kBP27ControlsVCKey);
    if (controls) {
        [controls setHighlightedIfNeeded:highlighted animated:YES];
    }
}

static void bp27_ta_dismissAnimated(UIViewController *self, SEL _cmd, BOOL animated) {
    bp27_hide_and_reset_wrapper(self, NO);
    ((void (*)(id, SEL, BOOL))gOrigDismissAnimated)(self, _cmd, animated);
}

static void bp27_refresh_all_affordances(void) {
    if (!BP27_SwitchEnabled("top_affordance") || !gLiveAffordances) return;
    SEL updateSel = NSSelectorFromString(@"updateContextMenuWithLayoutRole:spaceConfiguration:floatingConfiguration:interfaceOrientation:isZoomed:");
    NSArray<UIViewController *> *snapshot = gLiveAffordances.allObjects;
    for (UIViewController *vc in snapshot) {
        if (!vc) continue;
        NSArray *args = objc_getAssociatedObject(vc, kBP27LastMenuArgsKey);
        if (args.count == 5 && [vc respondsToSelector:updateSel]) {
            ((void (*)(id, SEL, long long, long long, long long, long long, BOOL))objc_msgSend)(
                vc, updateSel,
                [args[0] longLongValue], [args[1] longLongValue],
                [args[2] longLongValue], [args[3] longLongValue],
                [args[4] boolValue]);
        }
        bp27_sync_traffic_lights(vc);
    }
    BP27_DebugLog("topaff", @"refreshed %lu live SBTopAffordanceViewController instance(s)", (unsigned long)snapshot.count);
}

void BP27_RegisterTopAffordanceSlice(void) {
    Class cls = objc_getClass("SBTopAffordanceViewController");
    if (!cls) {
        BP27_Anomaly("topaff", @"SBTopAffordanceViewController missing");
        return;
    }
    gLiveAffordances = [NSHashTable weakObjectsHashTable];

    SEL vdl = @selector(viewDidLoad);
    if (class_getInstanceMethod(cls, vdl))
        BP27_ReplaceMethod(cls, vdl, (IMP)bp27_ta_viewDidLoad, "v@:", &gOrigViewDidLoad);

    SEL vls = @selector(viewDidLayoutSubviews);
    if (class_getInstanceMethod(cls, vls)) {
        BP27_ReplaceMethod(cls, vls, (IMP)bp27_ta_viewDidLayoutSubviews, "v@:", &gOrigViewDidLayout);
    } else {
        gOrigViewDidLayout = class_getMethodImplementation([UIViewController class], vls);
        class_addMethod(cls, vls, (IMP)bp27_ta_viewDidLayoutSubviews, "v@:");
    }

    SEL vdd = @selector(viewDidDisappear:);
    if (class_getInstanceMethod(cls, vdd)) {
        BP27_ReplaceMethod(cls, vdd, (IMP)bp27_ta_viewDidDisappear, "v@:B", &gOrigViewDidDisappear);
    } else {
        gOrigViewDidDisappear = class_getMethodImplementation([UIViewController class], vdd);
        class_addMethod(cls, vdd, (IMP)bp27_ta_viewDidDisappear, "v@:B");
    }

    SEL upd = NSSelectorFromString(@"updateContextMenuWithLayoutRole:spaceConfiguration:floatingConfiguration:interfaceOrientation:isZoomed:");
    if (class_getInstanceMethod(cls, upd))
        BP27_ReplaceMethod(cls, upd, (IMP)bp27_ta_updateContextMenu, "v@:qqqqB", &gOrigUpdateMenu);

    SEL hid = @selector(setHidden:);
    if (class_getInstanceMethod(cls, hid))
        BP27_ReplaceMethod(cls, hid, (IMP)bp27_ta_setHidden, "v@:B", &gOrigSetHidden);

    SEL hidR = NSSelectorFromString(@"setHidden:forReason:animated:");
    if (class_getInstanceMethod(cls, hidR))
        BP27_ReplaceMethod(cls, hidR, (IMP)bp27_ta_setHiddenForReason, "v@:B@B", &gOrigSetHiddenReason);

    SEL pres = NSSelectorFromString(@"affordancePresenceController:didChangeToPresence:");
    if (class_getInstanceMethod(cls, pres))
        BP27_ReplaceMethod(cls, pres, (IMP)bp27_ta_didChangeToPresence, "v@:@q", &gOrigDidChangePresence);

    SEL sty = @selector(setOverrideUserInterfaceStyle:);
    if (class_getInstanceMethod(cls, sty))
        BP27_ReplaceMethod(cls, sty, (IMP)bp27_ta_setOverrideStyle, "v@:q", &gOrigSetOverrideStyle);

    SEL hlt = @selector(setHighlighted:);
    if (class_getInstanceMethod(cls, hlt))
        BP27_ReplaceMethod(cls, hlt, (IMP)bp27_ta_setHighlighted, "v@:B", &gOrigSetHighlighted);

    SEL dis = NSSelectorFromString(@"dismissAnimated:");
    if (class_getInstanceMethod(cls, dis))
        BP27_ReplaceMethod(cls, dis, (IMP)bp27_ta_dismissAnimated, "v@:B", &gOrigDismissAnimated);

    int tok = 0;
    notify_register_dispatch("com.infernowolf19.backport27.windowing_mode_changed", &tok, dispatch_get_main_queue(), ^(int token) {
        (void)token;
        bp27_refresh_all_affordances();
    });

    BP27_Log("topaff", @"registered live SBTopAffordanceViewController slice (10 hooks + top-leading corner mount + blur cleanup)");
}
