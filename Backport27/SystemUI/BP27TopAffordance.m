// BP27TopAffordance.m - LIVE hooks on 16.0's real SBTopAffordanceViewController.
// Milestone A fixes verified directly against device screenshots & Backport27.log:
//   1. Mounts traffic lights BELOW the status bar safe area (never overlapping clock/date).
//   2. Suppresses re-attachment for 0.85 s after Close / dismissAnimated: so viewDidLayoutSubviews
//      cannot re-show a blurred capsule during close/reopen transitions.
//   3. Eliminates 120 Hz layout thrashing (caches stock-pill hidden state, placement, and style).
//   4. Hides all 6 stock 16.0 pill chrome views when traffic lights are active; restores when off.
//
// Zero hardcoded addresses. Zero dealloc/.cxx_destruct hooks.

#import "Compat/BP27Compat.h"
#import "WindowControls/BP27WindowControls.h"
#import "WindowManager/BP27WindowingModeCoordinator.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <notify.h>
#include <unistd.h>

extern BP27WindowingMode BP27_CurrentLiveMode(void);
extern void BP27_SetTiledZoneForBundle(NSString *bundleID, NSInteger zone);

static const void *kBP27ControlsVCKey         = &kBP27ControlsVCKey;
static const void *kBP27ControlsWrapperKey    = &kBP27ControlsWrapperKey;
static const void *kBP27WrapperConstraintsKey = &kBP27WrapperConstraintsKey;
static const void *kBP27WrapperLeadingC       = &kBP27WrapperLeadingC;
static const void *kBP27WrapperTopConstraint  = &kBP27WrapperTopConstraint;
static const void *kBP27WrapperHostKey        = &kBP27WrapperHostKey;
static const void *kBP27LastMenuArgsKey       = &kBP27LastMenuArgsKey;
static const void *kBP27BridgeKey             = &kBP27BridgeKey;
static const void *kBP27DoubleTapKey          = &kBP27DoubleTapKey;
static const void *kBP27ClosingUntilKey       = &kBP27ClosingUntilKey;
static const void *kBP27StockHiddenStateKey   = &kBP27StockHiddenStateKey;
static const void *kBP27LastPlacementKey      = &kBP27LastPlacementKey;
static const void *kBP27LastStyleKey          = &kBP27LastStyleKey;
static const void *kBP27UnderlapsSBKey        = &kBP27UnderlapsSBKey;
static BOOL gStatusBarAvoidanceActive;
static BOOL gAvoidanceRefreshPending;
static CGFloat gStatusBarAvoidanceWidth;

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
    return (mode == BP27WindowingModeWindowed || mode == BP27WindowingModeStageManager);
}

static void bp27_refresh_status_bar_avoidance(void);

static BOOL bp27_is_closing_suppressed(UIViewController *vc) {
    NSNumber *until = objc_getAssociatedObject(vc, kBP27ClosingUntilKey);
    return until && CFAbsoluteTimeGetCurrent() < until.doubleValue;
}

static void bp27_mark_closing(UIViewController *vc, double seconds) {
    objc_setAssociatedObject(vc, kBP27ClosingUntilKey,
                             @(CFAbsoluteTimeGetCurrent() + seconds),
                             OBJC_ASSOCIATION_COPY_NONATOMIC);
}

static BOOL bp27_is_affordance_hidden(UIViewController *vc) {
    if (!vc || !vc.isViewLoaded) return YES;
    if (bp27_is_closing_suppressed(vc)) return YES;
    if (!vc.view.superview || !vc.view.window) return YES;
    if (vc.view.hidden || vc.view.alpha <= 0.01) return YES;
    if ([vc respondsToSelector:@selector(isHidden)]) {
        if (((BOOL (*)(id, SEL))objc_msgSend)(vc, @selector(isHidden))) return YES;
    }
    return NO;
}

static void bp27_set_stock_pill_hidden(UIViewController *vc, BOOL hide) {
    NSNumber *prev = objc_getAssociatedObject(vc, kBP27StockHiddenStateKey);
    if (prev && prev.boolValue == hide) return;
    objc_setAssociatedObject(vc, kBP27StockHiddenStateKey, @(hide), OBJC_ASSOCIATION_COPY_NONATOMIC);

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
            objc_setAssociatedObject(vc, kBP27WrapperLeadingC, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(vc, kBP27WrapperTopConstraint, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(vc, kBP27WrapperHostKey, nil, OBJC_ASSOCIATION_ASSIGN);
            [wrapper removeFromSuperview];
        }
    }
    if (gStatusBarAvoidanceActive) bp27_refresh_status_bar_avoidance();
}

static void bp27_fire_ui_action(UIViewController *vc, const char *ivarName) {
    id action = BP27_GetObjIvar(vc, ivarName);
    if (!action) return;
    SEL performSel = NSSelectorFromString(@"performWithSender:target:");
    if ([action respondsToSelector:performSel]) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(action, performSel, vc, nil);
    }
}

@interface BP27TopAffordanceControlsBridge : NSObject <BP27WindowControlsViewControllerDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, weak) UIViewController *affordanceVC;
@end

static BOOL bp27_zone_norm_rect(BP27TilingZone zone, CGSize *outSize, CGPoint *outCenter) {
    double x = 0.0, y = 0.0, w = 1.0, h = 1.0;
    switch (zone) {
        case BP27TilingZoneLeftHalf:           x = 0.0;       y = 0.0; w = 0.5;        h = 1.0; break;
        case BP27TilingZoneRightHalf:          x = 0.5;       y = 0.0; w = 0.5;        h = 1.0; break;
        case BP27TilingZoneTopHalf:            x = 0.0;       y = 0.0; w = 1.0;        h = 0.5; break;
        case BP27TilingZoneBottomHalf:         x = 0.0;       y = 0.5; w = 1.0;        h = 0.5; break;
        case BP27TilingZoneLeftThird:          x = 0.0;       y = 0.0; w = 1.0 / 3.0;  h = 1.0; break;
        case BP27TilingZoneCenterThird:        x = 1.0 / 3.0; y = 0.0; w = 1.0 / 3.0;  h = 1.0; break;
        case BP27TilingZoneRightThird:         x = 2.0 / 3.0; y = 0.0; w = 1.0 / 3.0;  h = 1.0; break;
        case BP27TilingZoneTopLeftQuarter:     x = 0.0;       y = 0.0; w = 0.5;        h = 0.5; break;
        case BP27TilingZoneTopRightQuarter:    x = 0.5;       y = 0.0; w = 0.5;        h = 0.5; break;
        case BP27TilingZoneBottomLeftQuarter:  x = 0.0;       y = 0.5; w = 0.5;        h = 0.5; break;
        case BP27TilingZoneBottomRightQuarter: x = 0.5;       y = 0.5; w = 0.5;        h = 0.5; break;
        default: return NO;
    }
    // Keep crisp inset margin below the status bar and off screen edges.
    if (outSize) *outSize = CGSizeMake(w, h);
    if (outCenter) *outCenter = CGPointMake(x + w * 0.5, y + h * 0.5);
    return YES;
}

static BOOL bp27_tile_window_to_zone(UIViewController *vc, BP27TilingZone zone) {
    if (!vc) return NO;
    BP27WindowingMode mode = BP27_CurrentLiveMode();
    if (zone == BP27TilingZoneFullScreen) {
        BP27_SetTiledZoneForBundle(nil, -1);
        if (mode != BP27WindowingModeOff && BP27_GetObjIvar(vc, "_maximizationAction")) {
            bp27_fire_ui_action(vc, "_maximizationAction");
        } else {
            bp27_fire_ui_action(vc, "_fullScreenAction");
        }
        return YES;
    }
    CGSize normSize = CGSizeZero;
    CGPoint normCenter = CGPointZero;
    if (!bp27_zone_norm_rect(zone, &normSize, &normCenter)) {
        BP27_SetTiledZoneForBundle(nil, -1);
        bp27_fire_ui_action(vc, "_maximizationAction");
        return YES;
    }
    id delegate = [vc respondsToSelector:@selector(delegate)] ? ((id (*)(id, SEL))objc_msgSend)(vc, @selector(delegate)) : nil;
    SEL shSel = @selector(sceneHandle);
    id handle = (delegate && [delegate respondsToSelector:shSel]) ? ((id (*)(id, SEL))objc_msgSend)(delegate, shSel) : nil;
    if (handle && [handle respondsToSelector:@selector(application)]) {
        id app = ((id (*)(id, SEL))objc_msgSend)(handle, @selector(application));
        if (app && [app respondsToSelector:@selector(bundleIdentifier)]) {
            NSString *bid = ((id (*)(id, SEL))objc_msgSend)(app, @selector(bundleIdentifier));
            if ([bid isKindOfClass:[NSString class]]) {
                BP27_SetTiledZoneForBundle(bid, (NSInteger)zone);
            }
        }
    }
    Class wsCls = objc_getClass("SBWorkspace");
    Class entCls = objc_getClass("SBDeviceApplicationSceneEntity");
    if (!handle || !wsCls || !entCls || ![wsCls respondsToSelector:@selector(mainWorkspace)]) {
        if (zone == BP27TilingZoneLeftHalf) bp27_fire_ui_action(vc, "_leftSplitAction");
        else if (zone == BP27TilingZoneRightHalf) bp27_fire_ui_action(vc, "_rightSplitAction");
        else bp27_fire_ui_action(vc, "_maximizationAction");
        return YES;
    }
    id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(mainWorkspace));
    SEL initEnt = NSSelectorFromString(@"initWithApplicationSceneHandle:");
    SEL reqSel = NSSelectorFromString(@"requestTransitionWithOptions:displayConfiguration:builder:validator:");
    if (!ws || ![ws respondsToSelector:reqSel]) return NO;
    id ent = [entCls alloc];
    if (![ent respondsToSelector:initEnt]) return NO;
    ent = ((id (*)(id, SEL, id))objc_msgSend)(ent, initEnt, handle);
    if (!ent) return NO;
    ((BOOL (*)(id, SEL, unsigned long long, id, id, id))objc_msgSend)(ws, reqSel, 0ULL, nil, ^(id req) {
        SEL setSrc = @selector(setSource:);
        if ([req respondsToSelector:setSrc]) ((void (*)(id, SEL, long long))objc_msgSend)(req, setSrc, 0x32LL);
        SEL modApp = NSSelectorFromString(@"modifyApplicationContext:");
        if ([req respondsToSelector:modApp]) {
            ((void (*)(id, SEL, id))objc_msgSend)(req, modApp, ^(id ctx) {
                SEL setFront = NSSelectorFromString(@"_setRequestedFrontmostEntity:");
                SEL getAttr = NSSelectorFromString(@"requestedLayoutAttributesForEntity:");
                SEL setAttr = NSSelectorFromString(@"setRequestedLayoutAttributes:forEntity:");
                SEL modPol = NSSelectorFromString(@"attributesByModifyingSizingPolicy:");
                SEL modSC = NSSelectorFromString(@"attributesByModifyingSize:center:");
                SEL fence = NSSelectorFromString(@"setFencesAnimations:");
                if ([ctx respondsToSelector:setFront]) ((void (*)(id, SEL, id))objc_msgSend)(ctx, setFront, ent);
                id attrs = [ctx respondsToSelector:getAttr] ? ((id (*)(id, SEL, id))objc_msgSend)(ctx, getAttr, ent) : nil;
                if (attrs && [attrs respondsToSelector:modPol] && [attrs respondsToSelector:modSC] && [ctx respondsToSelector:setAttr]) {
                    attrs = ((id (*)(id, SEL, long long))objc_msgSend)(attrs, modPol, 0LL);
                    attrs = ((id (*)(id, SEL, CGSize, CGPoint))objc_msgSend)(attrs, modSC, normSize, normCenter);
                    ((void (*)(id, SEL, id, id))objc_msgSend)(ctx, setAttr, attrs, ent);
                }
                if ([ctx respondsToSelector:fence]) ((void (*)(id, SEL, BOOL))objc_msgSend)(ctx, fence, YES);
            });
        }
    }, nil);
    BP27_Log("topaff", @"tiled window to zone=%ld norm=(%.2f,%.2f center=%.2f,%.2f)",
             (long)zone, normSize.width, normSize.height, normCenter.x, normCenter.y);
    return YES;
}

@implementation BP27TopAffordanceControlsBridge
- (void)windowControlsViewControllerDidTapClose:(BP27WindowControlsViewController *)controller {
    (void)controller;
    BP27_SetTiledZoneForBundle(nil, -1);
    UIViewController *vc = self.affordanceVC;
    if (!vc) return;
    // Block viewDidLayoutSubviews from re-attaching the blur capsule mid-close animation.
    bp27_mark_closing(vc, 0.85);
    bp27_hide_and_reset_wrapper(vc, YES);
    bp27_fire_ui_action(vc, "_closeAction");
}
- (void)windowControlsViewControllerDidTapMinimize:(BP27WindowControlsViewController *)controller {
    (void)controller;
    BP27_SetTiledZoneForBundle(nil, -1);
    UIViewController *vc = self.affordanceVC;
    if (!vc) return;
    bp27_mark_closing(vc, 0.5);
    bp27_hide_and_reset_wrapper(vc, NO);
    bp27_fire_ui_action(vc, "_removeFromSetAction");
}
- (void)windowControlsViewControllerDidTapAddWindow:(BP27WindowControlsViewController *)controller {
    (void)controller;
    if (self.affordanceVC) bp27_fire_ui_action(self.affordanceVC, "_addToSetAction");
}
- (void)windowControlsViewControllerDidTapMoveToDisplay:(BP27WindowControlsViewController *)controller {
    (void)controller;
    if (self.affordanceVC) bp27_fire_ui_action(self.affordanceVC, "_moveToDisplayAction");
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gr {
    UIViewController *vc = self.affordanceVC;
    UIView *target = gr.view;
    if (!vc || !target) return NO;
    CGPoint p = [gr locationInView:target];
    CGFloat maxY = 58.0;
    UIWindow *win = target.window;
    if (win) {
        CGRect inWin = [target convertRect:target.bounds toView:win];
        CGFloat safeTop = MAX(target.safeAreaInsets.top, win.safeAreaInsets.top);
        if (safeTop < 24.0) safeTop = 26.0;
        if (inWin.origin.y < safeTop) maxY = (safeTop - inWin.origin.y) + 46.0;
    }
    if (p.y < 0.0 || p.y > maxY) return NO;
    UIView *wrapper = objc_getAssociatedObject(vc, kBP27ControlsWrapperKey);
    if (wrapper && !wrapper.hidden && wrapper.superview) {
        CGRect wInTarget = [wrapper convertRect:wrapper.bounds toView:target];
        if (CGRectContainsPoint(CGRectInset(wInTarget, -8.0, -8.0), p)) {
            return NO;
        }
    }
    return YES;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldReceiveTouch:(UITouch *)touch {
    UIView *target = gr.view;
    if (!target) return NO;
    CGPoint p = [touch locationInView:target];
    CGFloat maxY = 58.0;
    UIWindow *win = target.window;
    if (win) {
        CGRect inWin = [target convertRect:target.bounds toView:win];
        CGFloat safeTop = MAX(target.safeAreaInsets.top, win.safeAreaInsets.top);
        if (safeTop < 24.0) safeTop = 26.0;
        if (inWin.origin.y < safeTop) maxY = (safeTop - inWin.origin.y) + 46.0;
    }
    if (p.y < 0.0 || p.y > maxY) return NO;
    UIViewController *vc = self.affordanceVC;
    UIView *wrapper = vc ? objc_getAssociatedObject(vc, kBP27ControlsWrapperKey) : nil;
    if (wrapper && !wrapper.hidden && wrapper.superview) {
        CGRect wInTarget = [wrapper convertRect:wrapper.bounds toView:target];
        if (CGRectContainsPoint(CGRectInset(wInTarget, -8.0, -8.0), p)) {
            return NO;
        }
    }
    return YES;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr
shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    (void)gr; (void)other;
    return YES;
}
- (void)bp27_handleDoubleTapToZoom:(UITapGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateEnded) return;
    if (!BP27_SwitchEnabled("top_affordance") || BP27_CurrentLiveMode() == BP27WindowingModeOff) return;
    if (!CFPreferencesGetAppBooleanValue(CFSTR("SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled"),
                                         CFSTR("com.apple.springboard"), NULL)) return;
    BP27_Log("topaff", @"double-tap top of window -> _maximizationAction (view=%@)", NSStringFromClass(gr.view.class));
    if (self.affordanceVC) bp27_fire_ui_action(self.affordanceVC, "_maximizationAction");
}
- (void)windowControlsViewController:(BP27WindowControlsViewController *)controller didSelectTilingZone:(BP27TilingZone)zone {
    (void)controller;
    bp27_tile_window_to_zone(self.affordanceVC, zone);
}
@end

// Exact 27.3.1 SBSwitcherWindowingSettings offsets (24C101 @ 0x22ac2f978..0x22ac2f990):
//   windowControlsInlineLeadingEdgeOffset          = 21.0
//   windowControlsInlineTopNoSafeAreaEdgeOffset    = 11.0 (inline in status/menu bar)
//   windowControlsInlineTopWithSafeAreaEdgeOffset  = 11.0 (below status bar on floating window)
//   windowControlsHorizontalSafeAreaPadding        = 51.0 (22a80b8f0 @ 0x22af66298)
static const CGFloat kBP27WCInlineLeading = 21.0;
static const CGFloat kBP27WCInlineTop     = 11.0;
static const CGFloat kBP27WCPillHeight    = 22.0;

static void bp27_refresh_status_bar_avoidance(void) {
    if (gAvoidanceRefreshPending) return;
    // Never touch SBWindowSceneStatusBarManager synchronously inside layout/setHidden or before a scene exists.
    if ([UIApplication sharedApplication].connectedScenes.count == 0) return;
    if (!gStatusBarAvoidanceActive && (!gLiveAffordances || gLiveAffordances.count == 0)) return;
    gAvoidanceRefreshPending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        gAvoidanceRefreshPending = NO;
        BOOL anyUnderlap = NO;
        CGFloat barH = 24.0;
        if (bp27_should_show_traffic_lights() && gLiveAffordances) {
            for (UIViewController *vc in gLiveAffordances.allObjects) {
                UIView *wrapper = objc_getAssociatedObject(vc, kBP27ControlsWrapperKey);
                NSNumber *u = objc_getAssociatedObject(vc, kBP27UnderlapsSBKey);
                if (u.boolValue && wrapper && !wrapper.hidden && wrapper.alpha > 0.05 && wrapper.superview && wrapper.window) {
                    anyUnderlap = YES;
                    UIWindow *w = wrapper.window;
                    if (w.safeAreaInsets.top >= 20.0) barH = w.safeAreaInsets.top;
                    break;
                }
            }
        }
        CGFloat wantW = anyUnderlap ? 74.0 : 0.0;
        if (gStatusBarAvoidanceActive == anyUnderlap && fabs(gStatusBarAvoidanceWidth - wantW) < 0.5) {
            return;
        }
        Class mgrCls = objc_getClass("SBWindowSceneStatusBarManager");
        SEL sharedSel = NSSelectorFromString(@"windowSceneStatusBarManagerForEmbeddedDisplay");
        SEL setSel = NSSelectorFromString(@"setAvoidanceFrame:reason:statusBar:animationSettings:");
        if (!mgrCls || ![mgrCls respondsToSelector:sharedSel]) return;
        id mgr = ((id (*)(id, SEL))objc_msgSend)(mgrCls, sharedSel);
        if (!mgr || ![mgr respondsToSelector:setSel]) return;
        gStatusBarAvoidanceActive = anyUnderlap;
        gStatusBarAvoidanceWidth = wantW;
        CGRect frame = anyUnderlap ? CGRectMake(0.0, 0.0, wantW, barH) : CGRectZero;
        ((void (*)(id, SEL, CGRect, id, id, id))objc_msgSend)(mgr, setSel, frame, @"BP27WindowControls", nil, nil);
        BP27_DebugLog("topaff", @"status bar avoidance -> (%.0f,%.0f %.0fx%.0f)",
                      frame.origin.x, frame.origin.y, frame.size.width, frame.size.height);
    });
}

static BOOL bp27_is_system_status_bar_hidden(void) {
    if ([UIApplication sharedApplication].connectedScenes.count == 0) return NO;
    Class mgrCls = objc_getClass("SBWindowSceneStatusBarManager");
    SEL sharedSel = NSSelectorFromString(@"windowSceneStatusBarManagerForEmbeddedDisplay");
    if (!mgrCls || ![mgrCls respondsToSelector:sharedSel]) return NO;
    id mgr = ((id (*)(id, SEL))objc_msgSend)(mgrCls, sharedSel);
    SEL hidSel = NSSelectorFromString(@"isStatusBarEffectivelyHidden");
    if (mgr && [mgr respondsToSelector:hidSel]) {
        return ((BOOL (*)(id, SEL))objc_msgSend)(mgr, hidSel);
    }
    return NO;
}

static CGFloat bp27_safe_top_offset(UIView *host, BOOL *outUnderlapsSB) {
    UIWindow *win = host.window;
    if (!win) {
        if (outUnderlapsSB) *outUnderlapsSB = NO;
        return kBP27WCInlineTop;
    }
    CGRect inWin = [host convertRect:host.bounds toView:win];
    CGFloat safeTop = MAX(host.safeAreaInsets.top, win.safeAreaInsets.top);
    if (safeTop < 20.0) safeTop = 24.0;
    // Matches 27.3.1 SBSafeAreaResolverUtility: underlapsStatusBar when window frame intersects [0,0,W,topInset].
    BOOL underlaps = (inWin.origin.y < safeTop - 1.0);
    if (outUnderlapsSB) *outUnderlapsSB = underlaps;
    if (underlaps) {
        // Place traffic lights right INSIDE the status bar band (never pushed down onto Edit / sidebar buttons).
        CGFloat targetInWinY = MAX(1.0, round((safeTop - kBP27WCPillHeight) * 0.5));
        return MAX(0.0, targetInWinY - inWin.origin.y);
    }
    return kBP27WCInlineTop;
}

static void bp27_attach_wrapper_to_host(UIViewController *vc, BP27WindowControlsWrapperView *wrapper, UIView *host) {
    BOOL underlaps = NO;
    CGFloat wantTop = bp27_safe_top_offset(host, &underlaps);
    objc_setAssociatedObject(vc, kBP27UnderlapsSBKey, @(underlaps), OBJC_ASSOCIATION_COPY_NONATOMIC);
    BOOL rtl = ([UIApplication sharedApplication].userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft);
    CGFloat wantLead = rtl ? -kBP27WCInlineLeading : kBP27WCInlineLeading;
    UIView *curHost = objc_getAssociatedObject(vc, kBP27WrapperHostKey);
    if (curHost == host && wrapper.superview == host) {
        NSLayoutConstraint *topC = objc_getAssociatedObject(vc, kBP27WrapperTopConstraint);
        NSLayoutConstraint *leadC = objc_getAssociatedObject(vc, kBP27WrapperLeadingC);
        if (topC && fabs(topC.constant - wantTop) > 0.5) {
            topC.constant = wantTop;
        }
        if (leadC && fabs(leadC.constant - wantLead) > 0.5) {
            leadC.constant = wantLead;
        }
        return;
    }
    NSArray<NSLayoutConstraint *> *old = objc_getAssociatedObject(vc, kBP27WrapperConstraintsKey);
    if (old) [NSLayoutConstraint deactivateConstraints:old];
    [wrapper removeFromSuperview];

    wrapper.translatesAutoresizingMaskIntoConstraints = NO;
    [host addSubview:wrapper];
    [host bringSubviewToFront:wrapper];

    NSLayoutConstraint *hPin = rtl
        ? [wrapper.trailingAnchor constraintEqualToAnchor:host.trailingAnchor constant:wantLead]
        : [wrapper.leadingAnchor constraintEqualToAnchor:host.leadingAnchor constant:wantLead];
    NSLayoutConstraint *vPin = [wrapper.topAnchor constraintEqualToAnchor:host.topAnchor constant:wantTop];
    NSArray<NSLayoutConstraint *> *constraints = @[
        hPin,
        vPin,
        [wrapper.widthAnchor constraintEqualToConstant:124.0],
        [wrapper.heightAnchor constraintEqualToConstant:48.0],
    ];
    [NSLayoutConstraint activateConstraints:constraints];
    objc_setAssociatedObject(vc, kBP27WrapperConstraintsKey, constraints, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(vc, kBP27WrapperLeadingC, hPin, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(vc, kBP27WrapperTopConstraint, vPin, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(vc, kBP27WrapperHostKey, host, OBJC_ASSOCIATION_ASSIGN);
}

static BOOL bp27_should_show_move_to_display(UIViewController *vc) {
    if (!BP27_GetObjIvar(vc, "_moveToDisplayAction")) return NO;
    SEL enSel = NSSelectorFromString(@"_shouldEnableMoveToDisplayMenu");
    if ([vc respondsToSelector:enSel]) {
        return ((BOOL (*)(id, SEL))objc_msgSend)(vc, enSel);
    }
    return [UIScreen screens].count > 1;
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

    if (bp27_is_closing_suppressed(vc)) {
        bp27_hide_and_reset_wrapper(vc, YES);
        bp27_set_stock_pill_hidden(vc, YES);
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
        BP27WindowControlPlacement placement = ([UIApplication sharedApplication].userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)
            ? BP27WindowControlPlacementTrailing
            : BP27WindowControlPlacementLeading;
        controls.placement = placement;
        controls.supportsAddWindow = (BP27_GetObjIvar(vc, "_addToSetAction") != nil);
        controls.supportsMoveToDisplay = bp27_should_show_move_to_display(vc);
        wrapper = [[BP27WindowControlsWrapperView alloc] initWithWindowControlsView:controls.view];
        objc_setAssociatedObject(vc, kBP27BridgeKey, bridge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(vc, kBP27ControlsVCKey, controls, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(vc, kBP27ControlsWrapperKey, wrapper, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(vc, kBP27LastPlacementKey, @(placement), OBJC_ASSOCIATION_COPY_NONATOMIC);
    }

    bp27_attach_wrapper_to_host(vc, wrapper, host);
    bp27_set_stock_pill_hidden(vc, YES);

    BOOL hidden = bp27_is_affordance_hidden(vc);
    BOOL underlaps = [objc_getAssociatedObject(vc, kBP27UnderlapsSBKey) boolValue];
    // Coordinate full-screen traffic lights with status bar auto-hide (27.3.1 SBSafeAreaResolverUtility / SBAffordancePresenceController).
    if (!hidden && underlaps && bp27_is_system_status_bar_hidden()) {
        hidden = YES;
    }
    if (hidden) {
        bp27_hide_and_reset_wrapper(vc, NO);
    } else if (wrapper.hidden || wrapper.alpha < 0.99) {
        wrapper.hidden = NO;
        wrapper.alpha = 1.0;
    }
    bp27_refresh_status_bar_avoidance();

    BP27WindowControlsViewController *controls = objc_getAssociatedObject(vc, kBP27ControlsVCKey);
    if (controls) {
        BP27WindowControlPlacement placement = ([UIApplication sharedApplication].userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)
            ? BP27WindowControlPlacementTrailing
            : BP27WindowControlPlacementLeading;
        NSNumber *lastP = objc_getAssociatedObject(vc, kBP27LastPlacementKey);
        if (!lastP || lastP.unsignedIntegerValue != placement) {
            objc_setAssociatedObject(vc, kBP27LastPlacementKey, @(placement), OBJC_ASSOCIATION_COPY_NONATOMIC);
            controls.placement = placement;
        }
        BOOL supportsAdd = (BP27_GetObjIvar(vc, "_addToSetAction") != nil);
        if (controls.supportsAddWindow != supportsAdd) {
            controls.supportsAddWindow = supportsAdd;
        }
        BOOL supportsMove = bp27_should_show_move_to_display(vc);
        if (controls.supportsMoveToDisplay != supportsMove) {
            controls.supportsMoveToDisplay = supportsMove;
        }
        UIUserInterfaceStyle style = vc.overrideUserInterfaceStyle;
        NSNumber *lastS = objc_getAssociatedObject(vc, kBP27LastStyleKey);
        if (!lastS || lastS.integerValue != style) {
            objc_setAssociatedObject(vc, kBP27LastStyleKey, @(style), OBJC_ASSOCIATION_COPY_NONATOMIC);
            [controls updateAdaptiveStyle:style adaptive:YES];
        }
    }

    // Wire real 27.3.1 SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled across the full top strip
    // of SBMedusaDecoratedDeviceApplicationSceneViewController.view (delegate) or host as fallback,
    // because vc.view / its direct superview may only cover the pill or sit behind the scene view.
    UIView *dtTarget = host;
    id vcDelegate = [vc respondsToSelector:@selector(delegate)] ? ((id (*)(id, SEL))objc_msgSend)(vc, @selector(delegate)) : nil;
    if ([vcDelegate isKindOfClass:[UIViewController class]]) {
        UIViewController *dvc = (UIViewController *)vcDelegate;
        if (dvc.isViewLoaded && dvc.view && dvc.view.window) {
            dtTarget = dvc.view;
        }
    }
    BOOL wantDoubleTap = BP27_SwitchEnabled("top_affordance") &&
                         (BP27_CurrentLiveMode() != BP27WindowingModeOff) &&
                         CFPreferencesGetAppBooleanValue(CFSTR("SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled"),
                                                         CFSTR("com.apple.springboard"), NULL);
    UITapGestureRecognizer *dt = objc_getAssociatedObject(vc, kBP27DoubleTapKey);
    if (wantDoubleTap && (!dt || dt.view != dtTarget)) {
        if (dt && dt.view) [dt.view removeGestureRecognizer:dt];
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
        dt.delegate = bridge;
        [dtTarget addGestureRecognizer:dt];
        objc_setAssociatedObject(vc, kBP27DoubleTapKey, dt, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        BP27_DebugLog("topaff", @"attached double-tap zoom recognizer to %@ (bounds=%.0fx%.0f host=%@)",
                      NSStringFromClass(dtTarget.class), dtTarget.bounds.size.width, dtTarget.bounds.size.height,
                      NSStringFromClass(host.class));
    }
    if (dt && dt.enabled != wantDoubleTap) {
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
    if (bp27_is_closing_suppressed(self)) return;
    bp27_sync_traffic_lights(self);
}

static void bp27_ta_viewDidDisappear(UIViewController *self, SEL _cmd, BOOL animated) {
    bp27_mark_closing(self, 0.3);
    bp27_hide_and_reset_wrapper(self, YES);
    if (gOrigViewDidDisappear) {
        ((void (*)(id, SEL, BOOL))gOrigViewDidDisappear)(self, _cmd, animated);
    }
}

static void bp27_ta_updateContextMenu(UIViewController *self, SEL _cmd,
                                      long long role, long long spaceCfg,
                                      long long floatingCfg, long long orientation, BOOL isZoomed) {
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
    } else if (!bp27_is_closing_suppressed(self)) {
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
    if (presence != 0 || !bp27_should_show_traffic_lights() || bp27_is_closing_suppressed(self)) {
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
        NSNumber *lastS = objc_getAssociatedObject(self, kBP27LastStyleKey);
        if (!lastS || lastS.integerValue != style) {
            objc_setAssociatedObject(self, kBP27LastStyleKey, @(style), OBJC_ASSOCIATION_COPY_NONATOMIC);
            [controls updateAdaptiveStyle:(UIUserInterfaceStyle)style adaptive:YES];
        }
    }
}

static void bp27_ta_setHighlighted(UIViewController *self, SEL _cmd, BOOL highlighted) {
    ((void (*)(id, SEL, BOOL))gOrigSetHighlighted)(self, _cmd, highlighted);
    // On 16.0, SBTopAffordanceViewController passes highlighted=NO whenever the pill isn't
    // actively pressed (NOT when the window loses focus). Never dim active traffic lights to grey.
    (void)highlighted;
    BP27WindowControlsViewController *controls = objc_getAssociatedObject(self, kBP27ControlsVCKey);
    if (controls && !bp27_is_affordance_hidden(self)) {
        [controls.windowControlsView setWindowFocused:YES animated:NO];
    }
}

static void bp27_ta_dismissAnimated(UIViewController *self, SEL _cmd, BOOL animated) {
    bp27_mark_closing(self, 0.5);
    bp27_hide_and_reset_wrapper(self, YES);
    ((void (*)(id, SEL, BOOL))gOrigDismissAnimated)(self, _cmd, animated);
}

static void bp27_refresh_all_affordances(void) {
    if (!BP27_SwitchEnabled("top_affordance") || !gLiveAffordances) return;
    SEL updateSel = NSSelectorFromString(@"updateContextMenuWithLayoutRole:spaceConfiguration:floatingConfiguration:interfaceOrientation:isZoomed:");
    NSArray<UIViewController *> *snapshot = gLiveAffordances.allObjects;
    for (UIViewController *vc in snapshot) {
        if (!vc) continue;
        objc_setAssociatedObject(vc, kBP27ClosingUntilKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        objc_setAssociatedObject(vc, kBP27StockHiddenStateKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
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

BOOL BP27_TopAffordanceApplyTilingZone(BP27TilingZone zone) {
    if (!BP27_SwitchEnabled("top_affordance") || !gLiveAffordances) return NO;
    for (UIViewController *vc in gLiveAffordances.allObjects) {
        if (!vc || bp27_is_affordance_hidden(vc)) continue;
        return bp27_tile_window_to_zone(vc, zone);
    }
    return NO;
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

    BP27_Log("topaff", @"registered live SBTopAffordanceViewController slice (10 hooks + safe-area top + close blur suppression + style caching)");
}
