// BP27TopAffordance.m - LIVE hooks on 16.0's real SBTopAffordanceViewController.
// In iPadOS 27.3.1, Apple removed SBTopAffordanceDotsView and unified SBTopAffordanceViewController
// with SWKWindowControlsViewController (SystemUIWindowingKit).
//
// Live behavior (kill switch: Backport27.off.top_affordance):
//   1. Automatically mounts real traffic-light window controls (Close / Minimize / Full Screen /
//      Left Half / Right Half) inside live SBTopAffordanceViewController windows whenever in
//      Windowed Apps mode (or opt-in Backport27.enable.top_affordance_traffic_lights in Stage Manager).
//      Every button fires the window's REAL stock UIAction (_closeAction, _removeFromSetAction,
//      _fullScreenAction, _leftSplitAction, _rightSplitAction, _maximizationAction) — NEVER fake
//      overlays pasted onto app-switcher cards!
//   2. Tracks live SBTopAffordanceViewController instances and refreshes their menus & controls
//      immediately when switching Full Screen Apps <-> Windowed Apps <-> Stage Manager.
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
static const void *kBP27LastMenuArgsKey = &kBP27LastMenuArgsKey;
static const void *kBP27BridgeKey = &kBP27BridgeKey;
static const void *kBP27DoubleTapKey = &kBP27DoubleTapKey;

static NSHashTable<UIViewController *> *gLiveAffordances;
static IMP gOrigViewDidLoad;
static IMP gOrigUpdateMenu;
static IMP gOrigSetHidden;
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
    if (self.affordanceVC) bp27_fire_ui_action(self.affordanceVC, "_closeAction");
}
- (void)windowControlsViewControllerDidTapMinimize:(BP27WindowControlsViewController *)controller {
    (void)controller;
    if (self.affordanceVC) bp27_fire_ui_action(self.affordanceVC, "_removeFromSetAction");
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

static void bp27_sync_traffic_lights(UIViewController *vc) {
    if (!vc.isViewLoaded) return;
    UIView *dotsView = BP27_GetObjIvar(vc, "_dotsView");
    BOOL wantTrafficLights = bp27_should_show_traffic_lights();
    BP27WindowControlsWrapperView *wrapper = objc_getAssociatedObject(vc, kBP27ControlsWrapperKey);

    if (!wantTrafficLights) {
        if (wrapper) wrapper.hidden = YES;
        if (dotsView) dotsView.hidden = NO;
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
        wrapper.translatesAutoresizingMaskIntoConstraints = NO;
        vc.view.clipsToBounds = NO;
        [vc.view addSubview:wrapper];
        [NSLayoutConstraint activateConstraints:@[
            [wrapper.leadingAnchor constraintEqualToAnchor:vc.view.leadingAnchor constant:12.0],
            [wrapper.centerYAnchor constraintEqualToAnchor:vc.view.centerYAnchor],
            [wrapper.widthAnchor constraintEqualToConstant:96.0],
            [wrapper.heightAnchor constraintEqualToConstant:40.0],
        ]];
        objc_setAssociatedObject(vc, kBP27BridgeKey, bridge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(vc, kBP27ControlsVCKey, controls, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(vc, kBP27ControlsWrapperKey, wrapper, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    wrapper.hidden = vc.view.hidden;
    if (dotsView) dotsView.hidden = YES;

    BP27WindowControlsViewController *controls = objc_getAssociatedObject(vc, kBP27ControlsVCKey);
    if (controls) {
        controls.supportsMoveToDisplay = (BP27_GetObjIvar(vc, "_moveToDisplayAction") != nil);
        [controls updateAdaptiveStyle:vc.overrideUserInterfaceStyle adaptive:YES];
    }

    // Wire real 27.3.1 SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled setting live in BOTH Windowed Apps & Stage Manager.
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

static void bp27_ta_updateContextMenu(UIViewController *self, SEL _cmd,
                                      long long role, long long spaceCfg,
                                      long long floatingCfg, long long orientation, BOOL isZoomed) {
    // Fix 16.0 bug where Zoom/Unzoom title never updates or lags one menu open behind:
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

    // On first menu build (_maximizationAction didn't exist before orig), update & rebuild once.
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
    BP27WindowControlsWrapperView *wrapper = objc_getAssociatedObject(self, kBP27ControlsWrapperKey);
    if (wrapper) {
        wrapper.hidden = hidden || !bp27_should_show_traffic_lights();
    }
    if (hidden) {
        BP27WindowControlsViewController *controls = objc_getAssociatedObject(self, kBP27ControlsVCKey);
        [controls dismissMenuIfPresented];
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
    BP27WindowControlsViewController *controls = objc_getAssociatedObject(self, kBP27ControlsVCKey);
    if (controls) {
        [controls dismissMenuIfPresented];
    }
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

    SEL upd = NSSelectorFromString(@"updateContextMenuWithLayoutRole:spaceConfiguration:floatingConfiguration:interfaceOrientation:isZoomed:");
    if (class_getInstanceMethod(cls, upd))
        BP27_ReplaceMethod(cls, upd, (IMP)bp27_ta_updateContextMenu, "v@:qqqqB", &gOrigUpdateMenu);

    SEL hid = @selector(setHidden:);
    if (class_getInstanceMethod(cls, hid))
        BP27_ReplaceMethod(cls, hid, (IMP)bp27_ta_setHidden, "v@:B", &gOrigSetHidden);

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

    BP27_Log("topaff", @"registered live SBTopAffordanceViewController slice (6 hooks + 27.3.1 SystemUIWindowingKit controls)");
}
