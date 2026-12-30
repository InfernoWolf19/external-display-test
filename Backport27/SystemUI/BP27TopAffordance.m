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
static const void *kBP27MountedOverlayKey     = &kBP27MountedOverlayKey;
static const void *kBP27LastDiagKey           = &kBP27LastDiagKey;
static BOOL gStatusBarAvoidanceActive;
static BOOL gAvoidanceRefreshPending;
static CGFloat gStatusBarAvoidanceWidth;
static CGFloat gStatusBarAvoidanceHeight = 24.0;
static UIWindow *gOverlayWindow;
static IMP gOrigSBViewInit;
static IMP gOrigSBViewAvoidance;
static IMP gOrigSBViewScrollToTop;
static IMP gOrigDevAppScrollToTop;
static IMP gOrigCCDidDismiss;
static IMP gOrigCCDidEndTransition;
static IMP gOrigCCWillPresent;
static IMP gOrigLSReallySetLocked;
static CFAbsoluteTime gLastSBScrollTapTime;
static CGPoint gLastSBScrollTapPt;

static NSHashTable<UIViewController *> *gLiveAffordances;
static void bp27_refresh_overlay_window_visibility(void);
static void bp27_ensure_system_double_tap_registered(void);
static void bp27_dump_sb_diag(UIViewController *vc, NSString *reason);
static BOOL bp27_fire_double_tap_zoom_active(NSString *source, CGPoint ptInBar);
static BOOL bp27_is_closing_suppressed(UIViewController *vc);
static void bp27_fire_ui_action(UIViewController *vc, const char *ivarName);
static void bp27_diag_bottom_sliver_once(UIViewController *vc, UIView *host);
static void bp27_sync_home_grabbers_for_vc(UIViewController *vc, BOOL sbHidden);

@interface BP27WindowControlsOverlayWindow : UIWindow
@end

@implementation BP27WindowControlsOverlayWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (!hit || hit == self || hit == self.rootViewController.view) {
        return nil;
    }
    return hit;
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    for (UIView *sub in self.subviews) {
        if (sub.hidden || sub.alpha <= 0.01) continue;
        CGPoint local = [self convertPoint:point toView:sub];
        if ([sub pointInside:local withEvent:event]) return YES;
    }
    return NO;
}
@end

static BOOL bp27_is_lock_or_cc_active(void) {
    Class lsCls = objc_getClass("SBLockScreenManager");
    SEL lsShared = NSSelectorFromString(@"sharedInstanceIfExists");
    if (lsCls && [lsCls respondsToSelector:lsShared]) {
        id ls = ((id (*)(id, SEL))objc_msgSend)(lsCls, lsShared);
        SEL lockSel = @selector(isUILocked);
        if (ls && [ls respondsToSelector:lockSel] && ((BOOL (*)(id, SEL))objc_msgSend)(ls, lockSel)) {
            return YES;
        }
    }
    Class ccCls = objc_getClass("SBControlCenterController");
    SEL ccShared = NSSelectorFromString(@"sharedInstanceIfExists");
    if (ccCls && [ccCls respondsToSelector:ccShared]) {
        id cc = ((id (*)(id, SEL))objc_msgSend)(ccCls, ccShared);
        SEL visSel = @selector(isVisible);
        if (cc && [cc respondsToSelector:visSel] && ((BOOL (*)(id, SEL))objc_msgSend)(cc, visSel)) {
            return YES;
        }
    }
    return NO;
}

static long long bp27_unlocked_environment_mode(UIWindow *win) {
    if (!win) return 0;
    id scene = [win respondsToSelector:@selector(windowScene)] ? win.windowScene : nil;
    if (!scene) return 0;
    SEL scSel = @selector(switcherController);
    SEL lsSel = @selector(layoutState);
    SEL emSel = NSSelectorFromString(@"unlockedEnvironmentMode");
    if (![scene respondsToSelector:scSel]) return 0;
    id sc = ((id (*)(id, SEL))objc_msgSend)(scene, scSel);
    if (!sc || ![sc respondsToSelector:lsSel]) return 0;
    id ls = ((id (*)(id, SEL))objc_msgSend)(sc, lsSel);
    if (!ls || ![ls respondsToSelector:emSel]) return 0;
    return ((long long (*)(id, SEL))objc_msgSend)(ls, emSel);
}

static UIWindow *bp27_overlay_window_for_scene(UIWindowScene *scene) {
    if (!scene) return nil;
    if (gOverlayWindow && gOverlayWindow.windowScene != scene) {
        gOverlayWindow.hidden = YES;
        gOverlayWindow = nil;
    }
    if (!gOverlayWindow) {
        BP27WindowControlsOverlayWindow *ow = [[BP27WindowControlsOverlayWindow alloc] initWithWindowScene:scene];
        ow.backgroundColor = [UIColor clearColor];
        ow.opaque = NO;
        ow.windowLevel = UIWindowLevelStatusBar + 1.0;
        ow.userInteractionEnabled = YES;
        ow.hidden = YES;
        UIViewController *rvc = [UIViewController new];
        rvc.view.backgroundColor = [UIColor clearColor];
        rvc.view.opaque = NO;
        rvc.view.userInteractionEnabled = YES;
        ow.rootViewController = rvc;
        gOverlayWindow = ow;
        BP27_Log("topaff", @"created inline status-bar overlay window (level=%.1f)", (double)ow.windowLevel);
    }
    return gOverlayWindow;
}

static void bp27_refresh_overlay_window_visibility(void) {
    if (!gOverlayWindow) return;
    BOOL anyVisible = NO;
    UIView *container = gOverlayWindow.rootViewController ? gOverlayWindow.rootViewController.view : gOverlayWindow;
    for (UIView *sub in container.subviews) {
        if (!sub.hidden && sub.alpha > 0.01) { anyVisible = YES; break; }
    }
    if (anyVisible && bp27_is_lock_or_cc_active()) anyVisible = NO;
    if (gOverlayWindow.hidden != !anyVisible) {
        gOverlayWindow.hidden = !anyVisible;
    }
}

static BOOL bp27_is_double_tap_zoom_enabled(void) {
    if (!BP27_SwitchEnabled("top_affordance") || BP27_CurrentLiveMode() == BP27WindowingModeOff) return NO;
    return CFPreferencesGetAppBooleanValue(CFSTR("SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled"),
                                           CFSTR("com.apple.springboard"), NULL) != 0;
}

static CFAbsoluteTime gLastDoubleTapZoomFire;

static BOOL bp27_toggle_zoom_on_vc(UIViewController *vc, NSString *source) {
    if (!vc) return NO;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - gLastDoubleTapZoomFire < 0.55) {
        BP27_DebugLog("topaff", @"debounced duplicate double-tap zoom (%@ dt=%.0fms)",
                      source, (now - gLastDoubleTapZoomFire) * 1000.0);
        return YES;
    }
    gLastDoubleTapZoomFire = now;
    BP27_SetTiledZoneForBundle(nil, -1);
    UIAction *act = BP27_GetObjIvar(vc, "_maximizationAction");
    id delegate = [vc respondsToSelector:@selector(delegate)] ? ((id (*)(id, SEL))objc_msgSend)(vc, @selector(delegate)) : nil;
    id sh = (delegate && [delegate respondsToSelector:@selector(sceneHandle)])
        ? ((id (*)(id, SEL))objc_msgSend)(delegate, @selector(sceneHandle)) : nil;
    long long supported = (sh && [sh respondsToSelector:NSSelectorFromString(@"_supportedSizingPolicies")])
        ? ((long long (*)(id, SEL))objc_msgSend)(sh, NSSelectorFromString(@"_supportedSizingPolicies")) : -1;
    long long curPolicy = -1;
    CGSize curSz = CGSizeZero;
    if (delegate && [delegate respondsToSelector:@selector(view)] && ((UIViewController *)delegate).isViewLoaded) {
        curSz = ((UIViewController *)delegate).view.bounds.size;
    }
    if (sh) {
        id ws = ([delegate isKindOfClass:[UIViewController class]] && ((UIViewController *)delegate).isViewLoaded && ((UIViewController *)delegate).view.window)
            ? ((UIViewController *)delegate).view.window.windowScene : nil;
        if (!ws) {
            SEL wsSel = NSSelectorFromString(@"_windowScene");
            ws = (delegate && [delegate respondsToSelector:wsSel]) ? ((id (*)(id, SEL))objc_msgSend)(delegate, wsSel) : nil;
        }
        id sc = (ws && [ws respondsToSelector:@selector(switcherController)]) ? ((id (*)(id, SEL))objc_msgSend)(ws, @selector(switcherController)) : nil;
        id ls = (sc && [sc respondsToSelector:@selector(layoutState)]) ? ((id (*)(id, SEL))objc_msgSend)(sc, @selector(layoutState)) : nil;
        id al = (ls && [ls respondsToSelector:@selector(appLayout)]) ? ((id (*)(id, SEL))objc_msgSend)(ls, @selector(appLayout)) : nil;
        SEL diSel = NSSelectorFromString(@"displayItemRepresentation");
        SEL laSel = NSSelectorFromString(@"layoutAttributesForItem:");
        id di = [sh respondsToSelector:diSel] ? ((id (*)(id, SEL))objc_msgSend)(sh, diSel) : nil;
        id la = (al && di && [al respondsToSelector:laSel]) ? ((id (*)(id, SEL, id))objc_msgSend)(al, laSel, di) : nil;
        if (!la && al && [al respondsToSelector:@selector(allItems)] && [al respondsToSelector:laSel]) {
            NSArray *items = ((NSArray *(*)(id, SEL))objc_msgSend)(al, @selector(allItems));
            if (items.count == 1) la = ((id (*)(id, SEL, id))objc_msgSend)(al, laSel, items.firstObject);
        }
        if (la && [la respondsToSelector:@selector(sizingPolicy)]) {
            curPolicy = ((long long (*)(id, SEL))objc_msgSend)(la, @selector(sizingPolicy));
        }
        BP27_DebugLog("zoomdiag", @"sh=%d ws=%d sc=%d ls=%d al=%d di=%d la=%d pol=%lld sup=0x%llx",
                 sh != nil, ws != nil, sc != nil, ls != nil, al != nil, di != nil, la != nil,
                 curPolicy, (unsigned long long)supported);
    }
    SEL haSel = NSSelectorFromString(@"_topAffordanceViewController:handleActionType:transitionSource:");
    if (delegate && [delegate respondsToSelector:haSel]) {
        BP27_Log("topaff", @"double-tap zoom (%@) -> delegate handleActionType:9 (title=%@ sup=0x%llx pol=%lld sz=%.0fx%.0f)",
                 source, [act respondsToSelector:@selector(title)] ? act.title : @"?",
                 (unsigned long long)supported, curPolicy, curSz.width, curSz.height);
        ((void (*)(id, SEL, id, long long, long long))objc_msgSend)(delegate, haSel, vc, 9LL, 1LL);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.65 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            bp27_dump_sb_diag(vc, @"after_dt_zoom");
        });
        return YES;
    }
    BP27_Log("topaff", @"double-tap zoom (%@) -> _maximizationAction title=%@",
             source, [act respondsToSelector:@selector(title)] ? act.title : @"?");
    bp27_fire_ui_action(vc, "_maximizationAction");
    return YES;
}

static BOOL bp27_fire_double_tap_zoom_active(NSString *source, CGPoint ptInBar) {
    if (!bp27_is_double_tap_zoom_enabled()) return NO;
    // Ignore double taps on the traffic-lights region itself (LTR leading 0..124 / RTL trailing).
    if (gStatusBarAvoidanceActive) {
        BOOL rtl = ([UIApplication sharedApplication].userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft);
        if (!rtl && ptInBar.x >= 0.0 && ptInBar.x < 126.0) return NO;
        if (rtl && ptInBar.x > 0.0 && ptInBar.x > ([UIScreen mainScreen].bounds.size.width - 126.0)) return NO;
    }
    if (!gLiveAffordances) return NO;
    UIViewController *best = nil;
    for (UIViewController *vc in gLiveAffordances.allObjects) {
        if (!vc || !vc.isViewLoaded || bp27_is_closing_suppressed(vc)) continue;
        if (!vc.view.window || !vc.view.superview) continue;
        if (!BP27_GetObjIvar(vc, "_maximizationAction")) continue;
        UIView *wrapper = objc_getAssociatedObject(vc, kBP27ControlsWrapperKey);
        if (wrapper && !wrapper.hidden && wrapper.alpha > 0.05) {
            best = vc;
            break;
        }
        if (!best && vc.view.alpha > 0.05) best = vc;
    }
    if (!best) return NO;
    return bp27_toggle_zoom_on_vc(best, [NSString stringWithFormat:@"%@ @ %.0f,%.0f", source, ptInBar.x, ptInBar.y]);
}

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

static BOOL bp27_is_affordance_hidden(UIViewController *vc);

// Returns YES if any visible foreground scene requests or is forced to hide its status bar
// (used by BP27SwitcherLiveFixes.m so empty-parts repair never forces bars onto fullscreen video/games).
BOOL BP27_ActiveSceneWantsStatusBarHidden(void) {
    if (bp27_is_lock_or_cc_active()) return YES;
    if (!gLiveAffordances) return NO;
    for (UIViewController *vc in gLiveAffordances.allObjects) {
        if (!vc || bp27_is_closing_suppressed(vc)) continue;
        if (!vc.isViewLoaded || !vc.view.window || vc.view.hidden || vc.view.alpha <= 0.05) continue;
        id sh = nil;
        SEL shSel = @selector(sceneHandle);
        if ([vc respondsToSelector:shSel]) sh = ((id (*)(id, SEL))objc_msgSend)(vc, shSel);
        if (!sh && [vc respondsToSelector:@selector(delegate)]) {
            id del = ((id (*)(id, SEL))objc_msgSend)(vc, @selector(delegate));
            if (del && [del respondsToSelector:shSel]) sh = ((id (*)(id, SEL))objc_msgSend)(del, shSel);
        }
        if (!sh) continue;
        NSSet *forced = BP27_GetObjIvar(sh, "_statusBarForcedHiddenReasons");
        if ([forced isKindOfClass:[NSSet class]] && forced.count > 0) return YES;
        SEL scIfSel = NSSelectorFromString(@"sceneIfExists");
        id fbScene = [sh respondsToSelector:scIfSel] ? ((id (*)(id, SEL))objc_msgSend)(sh, scIfSel) : nil;
        if (fbScene && [fbScene respondsToSelector:@selector(uiClientSettings)]) {
            id cs = ((id (*)(id, SEL))objc_msgSend)(fbScene, @selector(uiClientSettings));
            if (cs && [cs respondsToSelector:@selector(statusBarHidden)] &&
                ((BOOL (*)(id, SEL))objc_msgSend)(cs, @selector(statusBarHidden))) {
                return YES;
            }
        }
    }
    return NO;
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
    bp27_refresh_overlay_window_visibility();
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
    // Leave 24pt top safe area and 12pt bottom margin on full-height tiled zones (halves/thirds)
    // so windows never slide under the status bar to y=-12 or render white-on-white clock text.
    CGFloat screenW = [UIScreen mainScreen].bounds.size.width;
    CGFloat screenH = [UIScreen mainScreen].bounds.size.height;
    if (screenW < 320.0) screenW = 834.0;
    if (screenH < 400.0) screenH = 1194.0;
    // Match 27.3.1 minimumWindowWidthDuringPairResize = 300.0 so thirds on 834pt Portrait
    // don't send 278pt (< 300pt floor).
    double minThirdW = MIN(1.0, MAX(1.0 / 3.0, 300.0 / screenW));
    double topFrac = 24.0 / screenH;
    double botFrac = 12.0 / screenH;
    double usableH = 1.0 - topFrac - botFrac;
    double x = 0.0, y = topFrac, w = 1.0, h = usableH;
    switch (zone) {
        case BP27TilingZoneLeftHalf:           x = 0.0;       y = topFrac; w = 0.5;        h = usableH; break;
        case BP27TilingZoneRightHalf:          x = 0.5;       y = topFrac; w = 0.5;        h = usableH; break;
        case BP27TilingZoneTopHalf:            x = 0.0;       y = topFrac; w = 1.0;        h = usableH * 0.5; break;
        case BP27TilingZoneBottomHalf:         x = 0.0;       y = topFrac + usableH * 0.5; w = 1.0; h = usableH * 0.5; break;
        case BP27TilingZoneLeftThird:          x = 0.0;       y = topFrac; w = minThirdW;  h = usableH; break;
        case BP27TilingZoneCenterThird:        x = (1.0 - minThirdW) * 0.5; y = topFrac; w = minThirdW; h = usableH; break;
        case BP27TilingZoneRightThird:         x = 1.0 - minThirdW; y = topFrac; w = minThirdW; h = usableH; break;
        case BP27TilingZoneTopLeftQuarter:     x = 0.0;       y = topFrac; w = 0.5;        h = usableH * 0.5; break;
        case BP27TilingZoneTopRightQuarter:    x = 0.5;       y = topFrac; w = 0.5;        h = usableH * 0.5; break;
        case BP27TilingZoneBottomLeftQuarter:  x = 0.0;       y = topFrac + usableH * 0.5; w = 0.5; h = usableH * 0.5; break;
        case BP27TilingZoneBottomRightQuarter: x = 0.5;       y = topFrac + usableH * 0.5; w = 0.5; h = usableH * 0.5; break;
        default: return NO;
    }
    if (outSize) *outSize = CGSizeMake(w, h);
    if (outCenter) *outCenter = CGPointMake(x + w * 0.5, y + h * 0.5);
    return YES;
}

static void bp27_refresh_all_affordances(void);
static id bp27_scene_handle_for_vc(UIViewController *vc);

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
        // Re-sync inline [●●●] + status-bar shift + Home Bar once the Full Screen animation lands
        // (fixes p6_fs_on transient where inline pill waited for the next sbH diff).
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.40 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            bp27_refresh_all_affordances();
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.90 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            bp27_refresh_all_affordances();
        });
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
    __block BOOL hadAttrs = NO;
    __block long long origPol = -1;
    BOOL wsOk = ((BOOL (*)(id, SEL, unsigned long long, id, id, id))objc_msgSend)(ws, reqSel, 0ULL, nil, ^(id req) {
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
                hadAttrs = (attrs != nil);
                if (attrs && [attrs respondsToSelector:@selector(sizingPolicy)]) {
                    origPol = ((long long (*)(id, SEL))objc_msgSend)(attrs, @selector(sizingPolicy));
                }
                if (!attrs) {
                    Class laCls = objc_getClass("SBDisplayItemLayoutAttributes");
                    if (laCls && [laCls instancesRespondToSelector:modPol]) {
                        attrs = [[laCls alloc] init];
                    }
                }
                if (attrs && [attrs respondsToSelector:modPol] && [attrs respondsToSelector:modSC] && [ctx respondsToSelector:setAttr]) {
                    attrs = ((id (*)(id, SEL, long long))objc_msgSend)(attrs, modPol, 0LL);
                    attrs = ((id (*)(id, SEL, CGSize, CGPoint))objc_msgSend)(attrs, modSC, normSize, normCenter);
                    ((void (*)(id, SEL, id, id))objc_msgSend)(ctx, setAttr, attrs, ent);
                }
                if ([ctx respondsToSelector:fence]) ((void (*)(id, SEL, BOOL))objc_msgSend)(ctx, fence, YES);
            });
        }
    }, nil);
    BP27_Log("topaff", @"tiled window to zone=%ld norm=(%.2f,%.2f center=%.2f,%.2f) hadAttrs=%d origPol=%lld wsOk=%d",
             (long)zone, normSize.width, normSize.height, normCenter.x, normCenter.y,
             hadAttrs ? 1 : 0, origPol, wsOk ? 1 : 0);
    return YES;
}

static void bp27_force_keyboard_away(void) {
    Class arbCls = NSClassFromString(@"_UIKeyboardArbiterManager");
    SEL sharedSel = NSSelectorFromString(@"sharedArbiterManager");
    SEL forceSel = NSSelectorFromString(@"forceKeyboardAway");
    if (arbCls && [arbCls respondsToSelector:sharedSel]) {
        id mgr = ((id (*)(id, SEL))objc_msgSend)(arbCls, sharedSel);
        if (mgr && [mgr respondsToSelector:forceSel]) {
            ((void (*)(id, SEL))objc_msgSend)(mgr, forceSel);
        }
    }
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
    bp27_force_keyboard_away();
    bp27_fire_ui_action(vc, "_closeAction");
}
- (void)windowControlsViewControllerDidTapMinimize:(BP27WindowControlsViewController *)controller {
    (void)controller;
    BP27_SetTiledZoneForBundle(nil, -1);
    UIViewController *vc = self.affordanceVC;
    if (!vc) return;
    bp27_mark_closing(vc, 0.5);
    bp27_hide_and_reset_wrapper(vc, NO);
    bp27_force_keyboard_away();
    bp27_fire_ui_action(vc, "_removeFromSetAction");
}
- (void)windowControlsViewControllerDidTapAddWindow:(BP27WindowControlsViewController *)controller {
    (void)controller;
    bp27_force_keyboard_away();
    __weak UIViewController *weakVC = self.affordanceVC;
    if (!weakVC) return;
    // Let UIContextMenuInteraction finish tearing down its dimming/portal overlay before
    // SBFullScreenToPeekSwitcherModifier transitions the app scene to Split View picker (p38 #046).
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.08 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIViewController *vc = weakVC;
        if (vc) bp27_fire_ui_action(vc, "_addToSetAction");
    });
}
- (void)windowControlsViewControllerDidTapMoveToDisplay:(BP27WindowControlsViewController *)controller {
    (void)controller;
    if (self.affordanceVC) bp27_fire_ui_action(self.affordanceVC, "_moveToDisplayAction");
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gr {
    UIViewController *vc = self.affordanceVC;
    UIView *target = gr.view;
    if (!vc || !target || !vc.isViewLoaded || bp27_is_closing_suppressed(vc)) return NO;
    UIView *bandView = (vc.view.superview && vc.view.superview.window) ? vc.view.superview : target;
    if (!bandView.window || bp27_unlocked_environment_mode(bandView.window) != 3) return NO;
    CGPoint p = [gr locationInView:bandView];
    CGFloat maxY = 58.0;
    UIWindow *win = bandView.window;
    if (win) {
        CGRect inWin = [bandView convertRect:bandView.bounds toView:win];
        CGFloat safeTop = MAX(bandView.safeAreaInsets.top, win.safeAreaInsets.top);
        if (safeTop < 24.0) safeTop = 26.0;
        if (inWin.origin.y < safeTop) maxY = (safeTop - inWin.origin.y) + 46.0;
    }
    if (p.x < 0.0 || p.x > bandView.bounds.size.width || p.y < 0.0 || p.y > maxY) return NO;
    UIView *wrapper = objc_getAssociatedObject(vc, kBP27ControlsWrapperKey);
    if (wrapper && !wrapper.hidden && wrapper.superview) {
        CGRect wInTarget = [wrapper convertRect:wrapper.bounds toView:bandView];
        if (CGRectContainsPoint(CGRectInset(wInTarget, -8.0, -8.0), p)) {
            return NO;
        }
    }
    return YES;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldReceiveTouch:(UITouch *)touch {
    UIViewController *vc = self.affordanceVC;
    UIView *target = gr.view;
    if (!vc || !target || !vc.isViewLoaded || bp27_is_closing_suppressed(vc)) return NO;
    UIView *bandView = (vc.view.superview && vc.view.superview.window) ? vc.view.superview : target;
    if (!bandView.window || bp27_unlocked_environment_mode(bandView.window) != 3) return NO;
    CGPoint p = [touch locationInView:bandView];
    CGFloat maxY = 58.0;
    UIWindow *win = bandView.window;
    if (win) {
        CGRect inWin = [bandView convertRect:bandView.bounds toView:win];
        CGFloat safeTop = MAX(bandView.safeAreaInsets.top, win.safeAreaInsets.top);
        if (safeTop < 24.0) safeTop = 26.0;
        if (inWin.origin.y < safeTop) maxY = (safeTop - inWin.origin.y) + 46.0;
    }
    BOOL ok = !(p.x < 0.0 || p.x > bandView.bounds.size.width || p.y < 0.0 || p.y > maxY);
    if (p.y >= -20.0 && p.y <= 100.0) {
        BP27_DebugLog("dtz", @"recv=%d band=%@ p=%.0f,%.0f maxY=%.0f b=%.0fx%.0f",
                      ok ? 1 : 0, NSStringFromClass(bandView.class), p.x, p.y, maxY,
                      bandView.bounds.size.width, bandView.bounds.size.height);
    }
    if (!ok) return NO;
    UIView *wrapper = objc_getAssociatedObject(vc, kBP27ControlsWrapperKey);
    if (wrapper && !wrapper.hidden && wrapper.superview) {
        CGRect wInTarget = [wrapper convertRect:wrapper.bounds toView:bandView];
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
    bp27_toggle_zoom_on_vc(self.affordanceVC, NSStringFromClass(gr.view.class));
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

static NSHashTable<UIView *> *gLiveUIStatusBars;
extern void BP27_ReconcileSceneStatusBar(UIView *sb);

void BP27_RegisterLiveUIStatusBar(UIView *sb) {
    if (!sb) return;
    if (!gLiveUIStatusBars) gLiveUIStatusBars = [NSHashTable weakObjectsHashTable];
    [gLiveUIStatusBars addObject:sb];
}

static void bp27_shift_one_uisb(UIView *cur, UIView *sbHostView, BOOL active, CGFloat tx, NSUInteger idx) {
    SEL regSel = NSSelectorFromString(@"regionWithIdentifier:");
    SEL contentSel = @selector(contentView);
    if (![cur respondsToSelector:regSel]) return;
    id leading = ((id (*)(id, SEL, id))objc_msgSend)(cur, regSel, @"leading");
    if (!leading || ![leading respondsToSelector:contentSel]) return;
    UIView *cv = ((id (*)(id, SEL))objc_msgSend)(leading, contentSel);
    if ([cv isKindOfClass:[UIView class]] && fabs(cv.transform.tx - tx) > 0.5) {
        cv.transform = active ? CGAffineTransformMakeTranslation(tx, 0.0) : CGAffineTransformIdentity;
        BP27_Log("topaff", @"shifted _UIStatusBar#%lu (%@) leading tx=%.0f frame=%.0f,%.0f %.0fx%.0f",
                 (unsigned long)idx, NSStringFromClass(sbHostView.class),
                 tx, cv.frame.origin.x, cv.frame.origin.y, cv.frame.size.width, cv.frame.size.height);
    }
}

static void bp27_apply_leading_sb_shift(UIView *sbHostView, BOOL active) {
    if (!sbHostView) return;
    BOOL rtl = ([UIApplication sharedApplication].userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft);
    CGFloat tx = active ? (rtl ? -58.0 : 58.0) : 0.0;
    NSUInteger found = 0;
    // Fast O(1) path via weak registry (never truncated by multi-window subview counts > 512).
    if (gLiveUIStatusBars) {
        for (UIView *sb in gLiveUIStatusBars.allObjects) {
            if (!sb || ![sb isDescendantOfView:sbHostView]) continue;
            found++;
            BP27_ReconcileSceneStatusBar(sb);
            bp27_shift_one_uisb(sb, sbHostView, active, tx, found);
        }
    }
    if (found > 0) return;
    // Fallback BFS with raised cap (skipping UILabel/UIImageView leaf trees).
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:sbHostView];
    NSUInteger visited = 0;
    while (queue.count > 0 && visited < 4096) {
        UIView *cur = queue.firstObject;
        [queue removeObjectAtIndex:0];
        visited++;
        if ([NSStringFromClass(cur.class) isEqualToString:@"_UIStatusBar"]) {
            found++;
            BP27_RegisterLiveUIStatusBar(cur);
            bp27_shift_one_uisb(cur, sbHostView, active, tx, found);
            continue;
        }
        if ([cur isKindOfClass:[UILabel class]] || [cur isKindOfClass:[UIImageView class]]) continue;
        for (UIView *sub in cur.subviews) [queue addObject:sub];
    }
    if (!found) {
        static BOOL sLoggedMiss;
        if (!sLoggedMiss) {
            sLoggedMiss = YES;
            BP27_Log("topaff", @"_UIStatusBar not found inside %@ (visited=%lu)", NSStringFromClass(sbHostView.class), (unsigned long)visited);
        }
    }
}

static NSHashTable<UIView *> *gLiveSceneStatusBars;

static void bp27_dump_sb_diag(UIViewController *vc, NSString *reason) {
    id sh = nil;
    if (vc) {
        SEL shSel = @selector(sceneHandle);
        sh = [vc respondsToSelector:shSel] ? ((id (*)(id, SEL))objc_msgSend)(vc, shSel) : nil;
        if (!sh && [vc respondsToSelector:@selector(delegate)]) {
            id del = ((id (*)(id, SEL))objc_msgSend)(vc, @selector(delegate));
            if (del && [del respondsToSelector:shSel]) sh = ((id (*)(id, SEL))objc_msgSend)(del, shSel);
        }
    }
    NSString *bid = @"?";
    if (sh && [sh respondsToSelector:@selector(application)]) {
        id app = ((id (*)(id, SEL))objc_msgSend)(sh, @selector(application));
        if (app && [app respondsToSelector:@selector(bundleIdentifier)]) {
            id b = ((id (*)(id, SEL))objc_msgSend)(app, @selector(bundleIdentifier));
            if ([b isKindOfClass:[NSString class]]) bid = b;
        }
    }
    BOOL clientHid = NO;
    SEL scIfSel = NSSelectorFromString(@"sceneIfExists");
    id fbScene = (sh && [sh respondsToSelector:scIfSel]) ? ((id (*)(id, SEL))objc_msgSend)(sh, scIfSel) : nil;
    if (fbScene && [fbScene respondsToSelector:@selector(uiClientSettings)]) {
        id cs = ((id (*)(id, SEL))objc_msgSend)(fbScene, @selector(uiClientSettings));
        if (cs && [cs respondsToSelector:@selector(statusBarHidden)]) {
            clientHid = ((BOOL (*)(id, SEL))objc_msgSend)(cs, @selector(statusBarHidden));
        }
    }
    NSSet *forced = sh ? BP27_GetObjIvar(sh, "_statusBarForcedHiddenReasons") : nil;
    Class mgrCls = objc_getClass("SBWindowSceneStatusBarManager");
    SEL sharedSel = NSSelectorFromString(@"windowSceneStatusBarManagerForEmbeddedDisplay");
    id mgr = (mgrCls && [mgrCls respondsToSelector:sharedSel]) ? ((id (*)(id, SEL))objc_msgSend)(mgrCls, sharedSel) : nil;
    UIWindow *gWin = (mgr && [mgr respondsToSelector:@selector(statusBarWindow)]) ? ((id (*)(id, SEL))objc_msgSend)(mgr, @selector(statusBarWindow)) : nil;
    BOOL effHid = (mgr && [mgr respondsToSelector:@selector(isStatusBarEffectivelyHidden)]) ? ((BOOL (*)(id, SEL))objc_msgSend)(mgr, @selector(isStatusBarEffectivelyHidden)) : NO;
    UIView *wr = vc ? objc_getAssociatedObject(vc, kBP27ControlsWrapperKey) : nil;
    BP27_DebugLog("sbdiag", @"[%@] bid=%@ cliH=%d forced=%@ effH=%d wr=(h=%d a=%.2f sup=%@) ov=(h=%d a=%.2f) gWin=(h=%d a=%.2f lvl=%.0f f=%.0f,%.0f %.0fx%.0f)",
             reason, bid, clientHid ? 1 : 0, forced ?: @"{}", effHid ? 1 : 0,
             wr ? (wr.hidden ? 1 : 0) : -1, wr ? wr.alpha : -1.0,
             (wr && wr.superview) ? NSStringFromClass(wr.superview.class) : @"nil",
             gOverlayWindow ? (gOverlayWindow.hidden ? 1 : 0) : -1, gOverlayWindow ? gOverlayWindow.alpha : -1.0,
             gWin ? (gWin.hidden ? 1 : 0) : -1, gWin ? gWin.alpha : -1.0, gWin ? gWin.windowLevel : -1.0,
             gWin ? gWin.frame.origin.x : 0, gWin ? gWin.frame.origin.y : 0,
             gWin ? gWin.frame.size.width : 0, gWin ? gWin.frame.size.height : 0);
    if (gWin) {
        NSMutableArray<UIView *> *gq = [NSMutableArray arrayWithObject:gWin];
        NSUInteger gv = 0; int gf = 0;
        SEL regSel = NSSelectorFromString(@"regionWithIdentifier:");
        while (gq.count > 0 && gv < 256 && gf < 2) {
            UIView *cur = gq.firstObject; [gq removeObjectAtIndex:0]; gv++;
            if ([NSStringFromClass(cur.class) isEqualToString:@"_UIStatusBar"]) {
                id l = [cur respondsToSelector:regSel] ? ((id (*)(id, SEL, id))objc_msgSend)(cur, regSel, @"leading") : nil;
                id t = [cur respondsToSelector:regSel] ? ((id (*)(id, SEL, id))objc_msgSend)(cur, regSel, @"trailing") : nil;
                BOOL lEn = l && [l respondsToSelector:@selector(isEnabled)] && ((BOOL (*)(id, SEL))objc_msgSend)(l, @selector(isEnabled));
                BOOL tEn = t && [t respondsToSelector:@selector(isEnabled)] && ((BOOL (*)(id, SEL))objc_msgSend)(t, @selector(isEnabled));
                double lA = (l && [l respondsToSelector:@selector(alpha)]) ? ((double (*)(id, SEL))objc_msgSend)(l, @selector(alpha)) : -1;
                double tA = (t && [t respondsToSelector:@selector(alpha)]) ? ((double (*)(id, SEL))objc_msgSend)(t, @selector(alpha)) : -1;
                long long st = [cur respondsToSelector:@selector(style)] ? ((long long (*)(id, SEL))objc_msgSend)(cur, @selector(style)) : -1;
                id fg = [cur respondsToSelector:@selector(foregroundColor)] ? ((id (*)(id, SEL))objc_msgSend)(cur, @selector(foregroundColor)) : nil;
                id ep = [cur respondsToSelector:@selector(enabledPartIdentifiers)] ? ((id (*)(id, SEL))objc_msgSend)(cur, @selector(enabledPartIdentifiers)) : nil;
                UIView *lc = (l && [l respondsToSelector:@selector(contentView)]) ? ((id (*)(id, SEL))objc_msgSend)(l, @selector(contentView)) : nil;
                UIView *tc = (t && [t respondsToSelector:@selector(contentView)]) ? ((id (*)(id, SEL))objc_msgSend)(t, @selector(contentView)) : nil;
                NSMutableString *chain = [NSMutableString string];
                UIView *pv = cur.superview; int dep = 0;
                while (pv && dep < 5) {
                    [chain appendFormat:@"->%@(h=%d,a=%.2f)", NSStringFromClass(pv.class), pv.hidden ? 1 : 0, pv.alpha];
                    pv = pv.superview; dep++;
                }
                BP27_DebugLog("sbdiag", @"  gWin_UISB#%d h=%d a=%.2f lead(en=%d,a=%.2f,cv=%d/%.2f) trail(en=%d,a=%.2f,cv=%d/%.2f) style=%lld parts=%@ fg=%@ %@",
                         gf++, cur.hidden ? 1 : 0, cur.alpha,
                         lEn ? 1 : 0, lA, lc ? (lc.hidden ? 1 : 0) : -1, lc ? lc.alpha : -1.0,
                         tEn ? 1 : 0, tA, tc ? (tc.hidden ? 1 : 0) : -1, tc ? tc.alpha : -1.0,
                         st, ep ?: @"nil", fg ?: @"nil", chain);
                continue;
            }
            for (UIView *sub in cur.subviews) [gq addObject:sub];
        }
    }
    if (gLiveSceneStatusBars) {
        int n = 0;
        for (UIView *sbv in gLiveSceneStatusBars.allObjects) {
            if (!sbv.window || n >= 4) continue;
            UIView *sb = BP27_GetObjIvar(sbv, "_statusBar");
            UIView *wrap = BP27_GetObjIvar(sbv, "_statusBarWrapperView");
            id parts = (sb && [sb respondsToSelector:@selector(enabledPartIdentifiers)])
                ? ((id (*)(id, SEL))objc_msgSend)(sb, @selector(enabledPartIdentifiers)) : nil;
            BOOL sbEff = [sbv respondsToSelector:@selector(isStatusBarEffectivelyHidden)]
                ? ((BOOL (*)(id, SEL))objc_msgSend)(sbv, @selector(isStatusBarEffectivelyHidden)) : NO;
            BP27_DebugLog("sbdiag", @"  sbView#%d win=%@ h=%d a=%.2f effH=%d wrapH=%d wrapA=%.2f sbH=%d sbA=%.2f parts=%@ f=%.0f,%.0f %.0fx%.0f",
                     n++, NSStringFromClass(sbv.window.class), sbv.hidden ? 1 : 0, sbv.alpha, sbEff ? 1 : 0,
                     wrap ? (wrap.hidden ? 1 : 0) : -1, wrap ? wrap.alpha : -1.0,
                     sb ? (sb.hidden ? 1 : 0) : -1, sb ? sb.alpha : -1.0,
                     parts ? @(((NSArray *)parts).count) : @"nil",
                     sbv.frame.origin.x, sbv.frame.origin.y, sbv.frame.size.width, sbv.frame.size.height);
        }
    }
    if (vc && vc.isViewLoaded && vc.view.window) {
        NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:vc.view.window];
        NSUInteger visited = 0;
        int found = 0;
        SEL regSel = NSSelectorFromString(@"regionWithIdentifier:");
        while (q.count > 0 && visited < 512 && found < 4) {
            UIView *cur = q.firstObject; [q removeObjectAtIndex:0]; visited++;
            if ([NSStringFromClass(cur.class) isEqualToString:@"_UIStatusBar"]) {
                id l = [cur respondsToSelector:regSel] ? ((id (*)(id, SEL, id))objc_msgSend)(cur, regSel, @"leading") : nil;
                id t = [cur respondsToSelector:regSel] ? ((id (*)(id, SEL, id))objc_msgSend)(cur, regSel, @"trailing") : nil;
                BOOL lEn = l && [l respondsToSelector:@selector(isEnabled)] && ((BOOL (*)(id, SEL))objc_msgSend)(l, @selector(isEnabled));
                BOOL tEn = t && [t respondsToSelector:@selector(isEnabled)] && ((BOOL (*)(id, SEL))objc_msgSend)(t, @selector(isEnabled));
                double lA = (l && [l respondsToSelector:@selector(alpha)]) ? ((double (*)(id, SEL))objc_msgSend)(l, @selector(alpha)) : -1;
                double tA = (t && [t respondsToSelector:@selector(alpha)]) ? ((double (*)(id, SEL))objc_msgSend)(t, @selector(alpha)) : -1;
                long long st = [cur respondsToSelector:@selector(style)] ? ((long long (*)(id, SEL))objc_msgSend)(cur, @selector(style)) : -1;
                UIView *sup = cur.superview;
                id ep = [cur respondsToSelector:@selector(enabledPartIdentifiers)] ? ((id (*)(id, SEL))objc_msgSend)(cur, @selector(enabledPartIdentifiers)) : nil;
                UIView *lc = (l && [l respondsToSelector:@selector(contentView)]) ? ((id (*)(id, SEL))objc_msgSend)(l, @selector(contentView)) : nil;
                UIView *tc = (t && [t respondsToSelector:@selector(contentView)]) ? ((id (*)(id, SEL))objc_msgSend)(t, @selector(contentView)) : nil;
                NSMutableString *chain = [NSMutableString string];
                UIView *pv = sup; int dep = 0;
                while (pv && dep < 5) {
                    [chain appendFormat:@"->%@(h=%d,a=%.2f)", NSStringFromClass(pv.class), pv.hidden ? 1 : 0, pv.alpha];
                    pv = pv.superview; dep++;
                }
                BP27_DebugLog("sbdiag", @"  _UISB#%d h=%d a=%.2f lead(en=%d,a=%.2f,cv=%d/%.2f) trail(en=%d,a=%.2f,cv=%d/%.2f) style=%lld parts=%@ f=%.0f,%.0f %.0fx%.0f %@",
                         found++, cur.hidden ? 1 : 0, cur.alpha,
                         lEn ? 1 : 0, lA, lc ? (lc.hidden ? 1 : 0) : -1, lc ? lc.alpha : -1.0,
                         tEn ? 1 : 0, tA, tc ? (tc.hidden ? 1 : 0) : -1, tc ? tc.alpha : -1.0,
                         st, ep ?: @"nil",
                         cur.frame.origin.x, cur.frame.origin.y, cur.frame.size.width, cur.frame.size.height, chain);
                continue;
            }
            for (UIView *sub in cur.subviews) [q addObject:sub];
        }
    }
}

static BOOL bp27_is_system_status_bar_hidden(UIViewController *vc);

static void bp27_refresh_status_bar_avoidance(void) {
    if (gAvoidanceRefreshPending) return;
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
                    UIView *host = vc.isViewLoaded ? vc.view.superview : nil;
                    CGRect inWin = (host && host.window) ? [host convertRect:host.bounds toView:host.window] : CGRectZero;
                    // Only shift the leading clock/date when the window actually overlaps the leading edge.
                    if (inWin.origin.x < 120.0 && inWin.origin.x >= -10.0) {
                        anyUnderlap = YES;
                        UIWindow *w = wrapper.window;
                        if (w.safeAreaInsets.top >= 20.0) barH = w.safeAreaInsets.top;
                        break;
                    }
                }
            }
        }
        gStatusBarAvoidanceActive = anyUnderlap;
        gStatusBarAvoidanceWidth = anyUnderlap ? 74.0 : 0.0;
        gStatusBarAvoidanceHeight = barH;
        // Clear any global avoidance frame so iPadOS 16.0 never hides the full status bar.
        Class mgrCls = objc_getClass("SBWindowSceneStatusBarManager");
        SEL sharedSel = NSSelectorFromString(@"windowSceneStatusBarManagerForEmbeddedDisplay");
        SEL setSel = NSSelectorFromString(@"setAvoidanceFrame:reason:statusBar:animationSettings:");
        UIView *globalSBWin = nil;
        if (mgrCls && [mgrCls respondsToSelector:sharedSel]) {
            id mgr = ((id (*)(id, SEL))objc_msgSend)(mgrCls, sharedSel);
            if (mgr && [mgr respondsToSelector:setSel]) {
                ((void (*)(id, SEL, CGRect, id, id, id))objc_msgSend)(mgr, setSel, CGRectZero, @"BP27WindowControls", nil, nil);
            }
            SEL winSel = @selector(statusBarWindow);
            if (mgr && [mgr respondsToSelector:winSel]) {
                globalSBWin = ((id (*)(id, SEL))objc_msgSend)(mgr, winSel);
            }
        }
        if (globalSBWin) bp27_apply_leading_sb_shift(globalSBWin, anyUnderlap);
        if (gLiveSceneStatusBars) {
            for (UIView *sbv in gLiveSceneStatusBars.allObjects) {
                if (sbv.subviews.count > 0) bp27_apply_leading_sb_shift(sbv, anyUnderlap);
            }
        }
        // Also walk the active window hosting the full-screen app (scene status bar may live inside it).
        if (gLiveAffordances) {
            NSMutableSet<UIView *> *seenWins = [NSMutableSet set];
            for (UIViewController *vc in gLiveAffordances.allObjects) {
                if (!vc.isViewLoaded || !vc.view.window) continue;
                if ([seenWins containsObject:vc.view.window]) continue;
                [seenWins addObject:vc.view.window];
                bp27_apply_leading_sb_shift(vc.view.window, anyUnderlap);
            }
        }
        // Also ensure global status bar foreground stays legible when light-mode windows
        // fill the top band in Windowed Apps / Stage Manager (fixes p9_win_cal white-on-white).
        if (globalSBWin && !bp27_is_lock_or_cc_active()) {
            BOOL anyLightTop = NO;
            BOOL anyDarkTop = NO;
            if (!anyUnderlap && bp27_should_show_traffic_lights() && gLiveAffordances) {
                for (UIViewController *vc in gLiveAffordances.allObjects) {
                    if (!vc || !vc.isViewLoaded || bp27_is_closing_suppressed(vc)) continue;
                    UIView *host = vc.view.superview;
                    if (!host || !host.window || host.hidden || host.alpha <= 0.05) continue;
                    if (bp27_unlocked_environment_mode(host.window) != 3) continue;
                    CGRect inWin = [host convertRect:host.bounds toView:host.window];
                    // Only switch global status bar to dark-on-light when a light window actually
                    // sits behind the top status bar band (not when windows start below y=24 wallpaper).
                    if (inWin.origin.y > 12.0 || CGRectGetMaxY(inWin) < 20.0) continue;
                    long long st = -1;
                    id sh = bp27_scene_handle_for_vc(vc);
                    SEL provSel = NSSelectorFromString(@"statusBarStateProvider");
                    SEL stSel = NSSelectorFromString(@"statusBarStyle");
                    if (sh && [sh respondsToSelector:provSel]) {
                        id prov = ((id (*)(id, SEL))objc_msgSend)(sh, provSel);
                        if (prov && [prov respondsToSelector:stSel]) st = ((long long (*)(id, SEL))objc_msgSend)(prov, stSel);
                    }
                    if (st == 3 || (st == 0 && vc.overrideUserInterfaceStyle != UIUserInterfaceStyleDark) ||
                        vc.overrideUserInterfaceStyle == UIUserInterfaceStyleLight) anyLightTop = YES;
                    else if (st == 1 || vc.overrideUserInterfaceStyle == UIUserInterfaceStyleDark) anyDarkTop = YES;
                    BP27_DebugLog("topaff", @"sbLegibility cand st=%lld ov=%ld y=%.0f",
                                  st, (long)vc.overrideUserInterfaceStyle, inWin.origin.y);
                }
            }
            BOOL wantDarkText = (!anyUnderlap && anyLightTop && !anyDarkTop);
            static BOOL sLastDarkSBText;
            static __weak UIView *sLastGBWin;
            if (wantDarkText != sLastDarkSBText || globalSBWin != sLastGBWin) {
                sLastDarkSBText = wantDarkText;
                sLastGBWin = globalSBWin;
                NSMutableArray<UIView *> *gq = [NSMutableArray arrayWithObject:globalSBWin];
                NSUInteger gv = 0;
                SEL fgSel = @selector(setForegroundColor:);
                while (gq.count > 0 && gv < 128) {
                    UIView *cur = gq.firstObject; [gq removeObjectAtIndex:0]; gv++;
                    if ([NSStringFromClass(cur.class) isEqualToString:@"_UIStatusBar"] && [cur respondsToSelector:fgSel]) {
                        ((void (*)(id, SEL, id))objc_msgSend)(cur, fgSel, wantDarkText ? [UIColor blackColor] : nil);
                        BP27_Log("topaff", @"global _UIStatusBar legibility -> %s (anyLight=%d anyDark=%d)",
                                 wantDarkText ? "dark-on-light" : "auto", anyLightTop ? 1 : 0, anyDarkTop ? 1 : 0);
                        break;
                    }
                    for (UIView *sub in cur.subviews) [gq addObject:sub];
                }
            }
        }
        bp27_refresh_overlay_window_visibility();
    });
}

static BOOL bp27_is_system_status_bar_hidden(UIViewController *vc) {
    // On iPadOS 16.0, SBWindowSceneStatusBarManager.isStatusBarEffectivelyHidden returns YES
    // whenever a foreground app owns the status bar (global SpringBoard bar hidden). Read the
    // app scene's real per-scene statusBarStateProvider.statusBarHidden instead!
    if (vc) {
        SEL shSel = @selector(sceneHandle);
        id sh = [vc respondsToSelector:shSel] ? ((id (*)(id, SEL))objc_msgSend)(vc, shSel) : nil;
        if (!sh && [vc respondsToSelector:@selector(delegate)]) {
            id del = ((id (*)(id, SEL))objc_msgSend)(vc, @selector(delegate));
            if (del && [del respondsToSelector:shSel]) {
                sh = ((id (*)(id, SEL))objc_msgSend)(del, shSel);
            }
        }
        SEL provSel = NSSelectorFromString(@"statusBarStateProvider");
        SEL hidSel = NSSelectorFromString(@"statusBarHidden");
        if (sh && [sh respondsToSelector:provSel]) {
            id prov = ((id (*)(id, SEL))objc_msgSend)(sh, provSel);
            if (prov && [prov respondsToSelector:hidSel]) {
                return ((BOOL (*)(id, SEL))objc_msgSend)(prov, hidSel);
            }
        }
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

    UIView *targetHost = host;
    BOOL useOverlay = NO;
    if (underlaps && host.window.windowScene) {
        CGRect inWin = [host convertRect:host.bounds toView:host.window];
        BOOL touchesLeadingSB = (!rtl && inWin.origin.x >= -10.0 && inWin.origin.x < 120.0) ||
                                (rtl && CGRectGetMaxX(inWin) > host.window.bounds.size.width - 120.0);
        if (touchesLeadingSB) {
            UIWindow *ow = bp27_overlay_window_for_scene(host.window.windowScene);
            if (ow && ow.rootViewController.view) {
                targetHost = ow.rootViewController.view;
                CGFloat safeTop = MAX(host.safeAreaInsets.top, host.window.safeAreaInsets.top);
                if (safeTop < 20.0) safeTop = 24.0;
                // Center pill vertically inside the 24pt status bar band and anchor to window's actual leading edge.
                wantTop = MAX(1.0, round((safeTop - kBP27WCPillHeight) * 0.5));
                wantLead = rtl
                    ? -(MAX(0.0, host.window.bounds.size.width - CGRectGetMaxX(inWin)) + kBP27WCInlineLeading)
                    : (MAX(0.0, inWin.origin.x) + kBP27WCInlineLeading);
                useOverlay = YES;
            }
        }
    }
    objc_setAssociatedObject(vc, kBP27MountedOverlayKey, @(useOverlay), OBJC_ASSOCIATION_COPY_NONATOMIC);

    UIView *curHost = objc_getAssociatedObject(vc, kBP27WrapperHostKey);
    if (curHost == targetHost && wrapper.superview == targetHost) {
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
    [targetHost addSubview:wrapper];
    [targetHost bringSubviewToFront:wrapper];

    NSLayoutConstraint *hPin = rtl
        ? [wrapper.trailingAnchor constraintEqualToAnchor:targetHost.trailingAnchor constant:wantLead]
        : [wrapper.leadingAnchor constraintEqualToAnchor:targetHost.leadingAnchor constant:wantLead];
    NSLayoutConstraint *vPin = [wrapper.topAnchor constraintEqualToAnchor:targetHost.topAnchor constant:wantTop];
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
    objc_setAssociatedObject(vc, kBP27WrapperHostKey, targetHost, OBJC_ASSOCIATION_ASSIGN);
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
    BOOL sbHidden = bp27_is_system_status_bar_hidden(vc);
    long long envMode = bp27_unlocked_environment_mode(vc.view.window);
    BOOL lockOrCC = bp27_is_lock_or_cc_active();
    // 27.3.1 ground truth: in full screen (underlapsStatusBar == YES), traffic lights live INLINE inside
    // the status bar whenever the app is active (envMode == 3) and the status bar is visible —
    // even when 16.0's SBTopAffordanceViewController hides itself (vc.isHidden / presence != 0).
    if (underlaps) {
        BOOL canShowInline = (!bp27_is_closing_suppressed(vc)) && !sbHidden && !lockOrCC &&
                             vc.view.window && !vc.view.window.hidden &&
                             (envMode == 3 || envMode == 0);
        hidden = !canShowInline;
    } else if (lockOrCC) {
        hidden = YES;
    }
    bp27_diag_bottom_sliver_once(vc, host);

    CGRect inWin = [host convertRect:host.bounds toView:vc.view.window];
    NSString *diag = [NSString stringWithFormat:@"u=%d sbH=%d hid=%d ov=%d env=%lld lcc=%d vcH=%d vwH=%d a=%.2f y=%.0f h=%.0f",
                      underlaps ? 1 : 0, sbHidden ? 1 : 0, hidden ? 1 : 0,
                      [objc_getAssociatedObject(vc, kBP27MountedOverlayKey) boolValue] ? 1 : 0,
                      envMode, lockOrCC ? 1 : 0,
                      ([vc respondsToSelector:@selector(isHidden)] && ((BOOL (*)(id, SEL))objc_msgSend)(vc, @selector(isHidden))) ? 1 : 0,
                      vc.view.hidden ? 1 : 0, vc.view.alpha, inWin.origin.y, host.bounds.size.height];
    NSString *prevDiag = objc_getAssociatedObject(vc, kBP27LastDiagKey);
    if (!prevDiag || ![prevDiag isEqualToString:diag]) {
        objc_setAssociatedObject(vc, kBP27LastDiagKey, diag, OBJC_ASSOCIATION_COPY_NONATOMIC);
        BP27_Log("topaff", @"sync %@", diag);
        if (envMode == 3 && !lockOrCC) {
            bp27_sync_home_grabbers_for_vc(vc, sbHidden);
        }
        if (underlaps && envMode == 3 && !lockOrCC) {
            dispatch_async(dispatch_get_main_queue(), ^{
                bp27_dump_sb_diag(vc, sbHidden ? @"u1_sbH1" : @"u1_sbH0");
            });
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                bp27_refresh_status_bar_avoidance();
            });
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                bp27_dump_sb_diag(vc, @"u1_settled");
            });
        }
    }

    if (hidden) {
        bp27_hide_and_reset_wrapper(vc, NO);
    } else if (wrapper.hidden || wrapper.alpha < 0.99) {
        wrapper.hidden = NO;
        wrapper.alpha = 1.0;
    }
    bp27_refresh_overlay_window_visibility();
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
        CGSize winSz = vc.view.window.bounds.size;
        BOOL visuallyZoomed = (winSz.width > 100.0 && winSz.height > 100.0 &&
                               inWin.size.width >= winSz.width - 10.0 &&
                               inWin.size.height >= winSz.height - 40.0);
        if (controls.isZoomed != visuallyZoomed) {
            controls.isZoomed = visuallyZoomed;
        }
        UIUserInterfaceStyle style = vc.overrideUserInterfaceStyle;
        NSNumber *lastS = objc_getAssociatedObject(vc, kBP27LastStyleKey);
        if (!lastS || lastS.integerValue != style) {
            objc_setAssociatedObject(vc, kBP27LastStyleKey, @(style), OBJC_ASSOCIATION_COPY_NONATOMIC);
            [controls updateAdaptiveStyle:style adaptive:YES];
        }
    }

    // Wire real 27.3.1 SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled via SBSystemGestureManager
    // so floating windows receive top-strip double taps even when FBScene remote content swallows
    // touches on SBHitTestExtendedView; shouldReceiveTouch clamps strictly to host's top 58pt band
    // outside the traffic-light wrapper with cancelsTouchesInView=NO.
    BOOL wantDoubleTap = BP27_SwitchEnabled("top_affordance") &&
                         (BP27_CurrentLiveMode() != BP27WindowingModeOff) &&
                         CFPreferencesGetAppBooleanValue(CFSTR("SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled"),
                                                         CFSTR("com.apple.springboard"), NULL);
    if (wantDoubleTap) {
        bp27_ensure_system_double_tap_registered();
    }
    UIView *dtTarget = host;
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
    BP27WindowControlsViewController *controls = objc_getAssociatedObject(self, kBP27ControlsVCKey);
    if (controls) {
        if (controls.isZoomed != isZoomed) {
            controls.isZoomed = isZoomed;
            [controls resetInteractionState];
        }
    }
    bp27_sync_traffic_lights(self);
}

static void bp27_ta_setHidden(UIViewController *self, SEL _cmd, BOOL hidden) {
    ((void (*)(id, SEL, BOOL))gOrigSetHidden)(self, _cmd, hidden);
    if (!BP27_SwitchEnabled("top_affordance")) return;
    if (bp27_is_closing_suppressed(self)) {
        bp27_hide_and_reset_wrapper(self, NO);
    } else if (hidden && ![objc_getAssociatedObject(self, kBP27UnderlapsSBKey) boolValue]) {
        bp27_hide_and_reset_wrapper(self, NO);
    } else {
        bp27_sync_traffic_lights(self);
    }
}

static void bp27_ta_setHiddenForReason(UIViewController *self, SEL _cmd, BOOL hidden, id reason, BOOL animated) {
    ((void (*)(id, SEL, BOOL, id, BOOL))gOrigSetHiddenReason)(self, _cmd, hidden, reason, animated);
    if (!BP27_SwitchEnabled("top_affordance")) return;
    if (bp27_is_closing_suppressed(self)) {
        bp27_hide_and_reset_wrapper(self, NO);
    } else if ((hidden || bp27_is_affordance_hidden(self)) && ![objc_getAssociatedObject(self, kBP27UnderlapsSBKey) boolValue]) {
        bp27_hide_and_reset_wrapper(self, NO);
    } else {
        bp27_sync_traffic_lights(self);
    }
}

// Verified in dsc160 @ 0x1c6457c4c: presence == 0 -> VISIBLE (alpha=1.0); presence != 0 -> HIDDEN (alpha=0.0).
static void bp27_ta_didChangeToPresence(UIViewController *self, SEL _cmd, id controller, long long presence) {
    ((void (*)(id, SEL, id, long long))gOrigDidChangePresence)(self, _cmd, controller, presence);
    if (!BP27_SwitchEnabled("top_affordance")) return;
    BOOL underlaps = [objc_getAssociatedObject(self, kBP27UnderlapsSBKey) boolValue];
    if (!bp27_should_show_traffic_lights() || bp27_is_closing_suppressed(self)) {
        bp27_hide_and_reset_wrapper(self, NO);
    } else if (presence != 0 && !underlaps) {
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

@interface BP27SystemDoubleTapZoomHandler : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UIViewController *lastMatchedVC;
@end

static BP27SystemDoubleTapZoomHandler *gSysDoubleTapHandler;
static UITapGestureRecognizer *gSysDoubleTapGR;

static UIViewController *bp27_match_floating_vc_for_touch(UITouch *touch, UIView *refView) {
    if (!gLiveAffordances || !touch) return nil;
    UIViewController *best = nil;
    NSString *rej = nil;
    for (UIViewController *vc in gLiveAffordances.allObjects) {
        if (!vc || !vc.isViewLoaded) { rej = @"unloaded"; continue; }
        if (bp27_is_closing_suppressed(vc)) { rej = @"closing"; continue; }
        UIView *bandView = vc.view.superview;
        if (!bandView || !bandView.window || bandView.hidden || bandView.alpha <= 0.01) {
            rej = [NSString stringWithFormat:@"band(%p,w=%d,h=%d,a=%.2f)", bandView, bandView.window != nil, bandView.hidden, bandView.alpha];
            continue;
        }
        long long env = bp27_unlocked_environment_mode(bandView.window);
        if (env != 3) { rej = [NSString stringWithFormat:@"env=%lld", env]; continue; }
        if (bp27_is_lock_or_cc_active()) { rej = @"lcc"; continue; }
        UIWindow *win = bandView.window;
        CGPoint inTouchWin = touch.window ? [touch locationInView:touch.window] : [touch locationInView:refView];
        CGPoint p = [bandView convertPoint:inTouchWin fromView:nil];
        CGFloat maxY = 58.0;
        CGRect inWin = [bandView convertRect:bandView.bounds toView:win];
        CGFloat safeTop = MAX(bandView.safeAreaInsets.top, win.safeAreaInsets.top);
        if (safeTop < 24.0) safeTop = 26.0;
        if (inWin.origin.y < safeTop) maxY = (safeTop - inWin.origin.y) + 46.0;
        if (p.x < 0.0 || p.x > bandView.bounds.size.width || p.y < 0.0 || p.y > maxY) {
            rej = [NSString stringWithFormat:@"oob(p=%.0f,%.0f maxY=%.0f inW=%.0f,%.0f %.0fx%.0f)",
                   p.x, p.y, maxY, inWin.origin.x, inWin.origin.y, inWin.size.width, inWin.size.height];
            continue;
        }
        UIView *wrapper = objc_getAssociatedObject(vc, kBP27ControlsWrapperKey);
        if (wrapper && !wrapper.hidden && wrapper.superview) {
            CGRect wInTarget = [wrapper convertRect:wrapper.bounds toView:bandView];
            if (CGRectContainsPoint(CGRectInset(wInTarget, -8.0, -8.0), p)) { rej = @"inWrap"; continue; }
        }
        best = vc;
        break;
    }
    if (!best && rej) {
        static CFAbsoluteTime sLastRej;
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (now - sLastRej > 0.35) { sLastRej = now; BP27_DebugLog("dtz", @"sysGR rej=%@", rej); }
    }
    (void)refView;
    return best;
}

@implementation BP27SystemDoubleTapZoomHandler
- (UIView *)viewForSystemGestureRecognizer:(UIGestureRecognizer *)recognizer {
    (void)recognizer;
    static int sVLogs;
    UIView *ret = nil;
    UIViewController *vc = self.lastMatchedVC;
    if (vc && vc.isViewLoaded && vc.view.window) ret = vc.view.window;
    if (!ret && gLiveAffordances) {
        for (UIViewController *cand in gLiveAffordances.allObjects) {
            if (cand && cand.isViewLoaded && cand.view.window) { ret = cand.view.window; break; }
        }
    }
    if (sVLogs < 6) { sVLogs++; BP27_DebugLog("dtz", @"sysGR view=%@", ret ? NSStringFromClass(ret.class) : @"nil"); }
    return ret;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldReceiveTouch:(UITouch *)touch {
    BOOL en = bp27_is_double_tap_zoom_enabled();
    UIViewController *matched = en ? bp27_match_floating_vc_for_touch(touch, gr.view) : nil;
    static CFAbsoluteTime sLastDTZ;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (matched || now - sLastDTZ > 0.35) {
        sLastDTZ = now;
        CGPoint wp = gr.view ? [touch locationInView:gr.view] : CGPointZero;
        BP27_DebugLog("dtz", @"sysGR touch en=%d match=%d wp=%.0f,%.0f nAff=%lu",
                 en ? 1 : 0, matched != nil, wp.x, wp.y, (unsigned long)gLiveAffordances.count);
    }
    if (!matched) return NO;
    self.lastMatchedVC = matched;
    return YES;
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gr {
    (void)gr;
    return bp27_is_double_tap_zoom_enabled() && self.lastMatchedVC != nil;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr
shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    (void)gr; (void)other;
    return YES;
}
- (void)handleSystemDoubleTap:(UITapGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateEnded) return;
    UIViewController *vc = self.lastMatchedVC;
    self.lastMatchedVC = nil;
    if (vc && bp27_is_double_tap_zoom_enabled()) {
        bp27_toggle_zoom_on_vc(vc, @"SBSystemGestureManager");
    }
}
@end

static IMP gOrigSGMIsTouch;
static IMP gOrigSGMShouldEnable;

static BOOL bp27_sgm_isTouchGestureWithType(id self, SEL _cmd, unsigned long long type) {
    if (type == 0xB2701ULL) return YES;
    return gOrigSGMIsTouch ? ((BOOL (*)(id, SEL, unsigned long long))gOrigSGMIsTouch)(self, _cmd, type) : NO;
}

static BOOL bp27_sgm_shouldEnableWithType(id self, SEL _cmd, unsigned long long type) {
    if (type == 0xB2701ULL) return bp27_is_double_tap_zoom_enabled();
    return gOrigSGMShouldEnable ? ((BOOL (*)(id, SEL, unsigned long long))gOrigSGMShouldEnable)(self, _cmd, type) : NO;
}

static void bp27_ensure_system_double_tap_registered(void) {
    if (gSysDoubleTapGR) return;
    Class sgmCls = objc_getClass("SBSystemGestureManager");
    SEL mdSel = NSSelectorFromString(@"mainDisplayManager");
    SEL addSel = NSSelectorFromString(@"addGestureRecognizer:withType:");
    if (!sgmCls || ![sgmCls respondsToSelector:mdSel]) return;
    if (!gOrigSGMIsTouch) {
        SEL itSel = NSSelectorFromString(@"_isTouchGestureWithType:");
        if (class_getInstanceMethod(sgmCls, itSel))
            BP27_ReplaceMethod(sgmCls, itSel, (IMP)bp27_sgm_isTouchGestureWithType, "B@:Q", &gOrigSGMIsTouch);
        SEL seSel = NSSelectorFromString(@"shouldEnableSystemGestureWithType:");
        if (class_getInstanceMethod(sgmCls, seSel))
            BP27_ReplaceMethod(sgmCls, seSel, (IMP)bp27_sgm_shouldEnableWithType, "B@:Q", &gOrigSGMShouldEnable);
    }
    id sgm = ((id (*)(id, SEL))objc_msgSend)(sgmCls, mdSel);
    if (!sgm || ![sgm respondsToSelector:addSel]) return;
    gSysDoubleTapHandler = [BP27SystemDoubleTapZoomHandler new];
    UITapGestureRecognizer *gr = [[UITapGestureRecognizer alloc] initWithTarget:gSysDoubleTapHandler
                                                                         action:@selector(handleSystemDoubleTap:)];
    gr.numberOfTapsRequired = 2;
    gr.cancelsTouchesInView = NO;
    gr.delaysTouchesBegan = NO;
    gr.delegate = gSysDoubleTapHandler;
    ((void (*)(id, SEL, id, unsigned long long))objc_msgSend)(sgm, addSel, gr, 0xB2701ULL);
    gSysDoubleTapGR = gr;
    BP27_Log("topaff", @"registered SBSystemGestureManager double-tap zoom recognizer (type=0xB2701, touch+enabled hooked)");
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

@interface BP27StatusBarDoubleTapHandler : NSObject <UIGestureRecognizerDelegate>
@end

@implementation BP27StatusBarDoubleTapHandler
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr
shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    (void)gr; (void)other;
    return YES;
}
- (void)handleDoubleTap:(UITapGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateEnded) return;
    CGPoint pt = [gr locationInView:gr.view];
    bp27_fire_double_tap_zoom_active(NSStringFromClass(gr.view.class), pt);
}
@end

static BP27StatusBarDoubleTapHandler *gSBBarDoubleTapHandler;

static id bp27_sbViewInitWithFrame(UIView *self, SEL _cmd, CGRect frame) {
    UIView *v = ((id (*)(id, SEL, CGRect))gOrigSBViewInit)(self, _cmd, frame);
    if (v && BP27_SwitchEnabled("top_affordance")) {
        if (!gLiveSceneStatusBars) gLiveSceneStatusBars = [NSHashTable weakObjectsHashTable];
        [gLiveSceneStatusBars addObject:v];
        if (!gSBBarDoubleTapHandler) gSBBarDoubleTapHandler = [BP27StatusBarDoubleTapHandler new];
        UITapGestureRecognizer *dt = [[UITapGestureRecognizer alloc] initWithTarget:gSBBarDoubleTapHandler
                                                                             action:@selector(handleDoubleTap:)];
        dt.numberOfTapsRequired = 2;
        dt.cancelsTouchesInView = NO;
        dt.delaysTouchesBegan = NO;
        dt.delegate = gSBBarDoubleTapHandler;
        [v addGestureRecognizer:dt];
        if (gStatusBarAvoidanceActive) {
            dispatch_async(dispatch_get_main_queue(), ^{
                bp27_apply_leading_sb_shift(v, YES);
            });
        }
    }
    return v;
}

static CGRect bp27_sbViewAvoidanceFrame(UIView *self, SEL _cmd) {
    return ((CGRect (*)(id, SEL))gOrigSBViewAvoidance)(self, _cmd);
}

static void bp27_sbViewScrollToTop(UIView *self, SEL _cmd, id gr) {
    if (bp27_is_double_tap_zoom_enabled() && [gr isKindOfClass:[UIGestureRecognizer class]]) {
        CGPoint pt = [(UIGestureRecognizer *)gr locationInView:self];
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (now - gLastSBScrollTapTime < 0.40 && fabs(pt.x - gLastSBScrollTapPt.x) < 60.0) {
            gLastSBScrollTapTime = 0.0;
            if (bp27_fire_double_tap_zoom_active(@"SBMainDisplaySceneLayoutStatusBarView.scrollToTop", pt)) {
                return;
            }
        }
        gLastSBScrollTapTime = now;
        gLastSBScrollTapPt = pt;
    }
    if (gOrigSBViewScrollToTop) {
        ((void (*)(id, SEL, id))gOrigSBViewScrollToTop)(self, _cmd, gr);
    }
}

static void bp27_devAppScrollToTop(id self, SEL _cmd, id gr) {
    if (bp27_is_double_tap_zoom_enabled() && [gr isKindOfClass:[UIGestureRecognizer class]]) {
        UIView *v = [(UIGestureRecognizer *)gr view];
        CGPoint pt = v ? [(UIGestureRecognizer *)gr locationInView:v] : CGPointMake(200, 12);
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (now - gLastSBScrollTapTime < 0.40 && fabs(pt.x - gLastSBScrollTapPt.x) < 60.0) {
            gLastSBScrollTapTime = 0.0;
            if (bp27_fire_double_tap_zoom_active(@"SBDeviceAppSceneVC.scrollToTop", pt)) {
                return;
            }
        }
        gLastSBScrollTapTime = now;
        gLastSBScrollTapPt = pt;
    }
    if (gOrigDevAppScrollToTop) {
        ((void (*)(id, SEL, id))gOrigDevAppScrollToTop)(self, _cmd, gr);
    }
}

static void bp27_refresh_all_affordances_soon(void) {
    if (!BP27_SwitchEnabled("top_affordance") || !gLiveAffordances) return;
    bp27_refresh_all_affordances();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.10 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        bp27_refresh_all_affordances();
    });
}

static void bp27_cc_didDismiss(id self, SEL _cmd) {
    if (gOrigCCDidDismiss) ((void (*)(id, SEL))gOrigCCDidDismiss)(self, _cmd);
    bp27_refresh_all_affordances_soon();
}

static void bp27_cc_didEndTransition(id self, SEL _cmd) {
    if (gOrigCCDidEndTransition) ((void (*)(id, SEL))gOrigCCDidEndTransition)(self, _cmd);
    bp27_refresh_all_affordances_soon();
}

static void bp27_cc_willPresent(id self, SEL _cmd) {
    if (gOrigCCWillPresent) ((void (*)(id, SEL))gOrigCCWillPresent)(self, _cmd);
    bp27_refresh_all_affordances_soon();
}

static id bp27_scene_handle_for_vc(UIViewController *vc) {
    if (!vc) return nil;
    SEL shSel = @selector(sceneHandle);
    id sh = [vc respondsToSelector:shSel] ? ((id (*)(id, SEL))objc_msgSend)(vc, shSel) : nil;
    if (!sh && [vc respondsToSelector:@selector(delegate)]) {
        id del = ((id (*)(id, SEL))objc_msgSend)(vc, @selector(delegate));
        if (del && [del respondsToSelector:shSel]) {
            sh = ((id (*)(id, SEL))objc_msgSend)(del, shSel);
        }
    }
    return sh;
}

static void bp27_diag_bottom_sliver_once(UIViewController *vc, UIView *host) {
    if (!vc || !host || !host.window) return;
    id sh = bp27_scene_handle_for_vc(vc);
    if (!sh || ![sh respondsToSelector:@selector(application)]) return;
    id app = ((id (*)(id, SEL))objc_msgSend)(sh, @selector(application));
    NSString *bid = (app && [app respondsToSelector:@selector(bundleIdentifier)])
        ? ((id (*)(id, SEL))objc_msgSend)(app, @selector(bundleIdentifier)) : nil;
    if (!bid.length) return;
    CGRect hInWin = [host convertRect:host.bounds toView:host.window];
    if (hInWin.size.width < 250.0 || hInWin.size.height < 400.0) return;
    SEL scIfSel = NSSelectorFromString(@"sceneIfExists");
    id fbScene = [sh respondsToSelector:scIfSel] ? ((id (*)(id, SEL))objc_msgSend)(sh, scIfSel) : nil;
    CGRect sFrame = CGRectZero;
    UIEdgeInsets sSafe = UIEdgeInsetsZero;
    if (fbScene && [fbScene respondsToSelector:@selector(uiSettings)]) {
        id ss = ((id (*)(id, SEL))objc_msgSend)(fbScene, @selector(uiSettings));
        if (ss && [ss respondsToSelector:@selector(frame)]) sFrame = ((CGRect (*)(id, SEL))objc_msgSend)(ss, @selector(frame));
        if (ss && [ss respondsToSelector:@selector(safeAreaInsetsPortrait)]) sSafe = ((UIEdgeInsets (*)(id, SEL))objc_msgSend)(ss, @selector(safeAreaInsetsPortrait));
    }
    BOOL mismatch = (sFrame.size.height > 100.0 && fabs(sFrame.size.height - hInWin.size.height) >= 1.0);
    if (!mismatch && ![bid isEqualToString:@"com.apple.iBooks"]) return;
    static NSMutableSet<NSString *> *sLogged;
    if (!sLogged) sLogged = [NSMutableSet set];
    NSString *key = [NSString stringWithFormat:@"%@|%.0fx%.0f|%.0fx%.0f", bid, hInWin.size.width, hInWin.size.height, sFrame.size.width, sFrame.size.height];
    if ([sLogged containsObject:key] || sLogged.count >= 16) return;
    [sLogged addObject:key];
    // Dump sceneView/contentView subview frames inside host/delegate
    id del = [vc respondsToSelector:@selector(delegate)] ? ((id (*)(id, SEL))objc_msgSend)(vc, @selector(delegate)) : nil;
    UIView *delV = ([del isKindOfClass:[UIViewController class]] && ((UIViewController *)del).isViewLoaded) ? ((UIViewController *)del).view : nil;
    NSMutableString *subs = [NSMutableString string];
    for (UIView *sub in (delV ? delV.subviews : host.subviews)) {
        [subs appendFormat:@",%@(%.0f,%.0f %.0fx%.0f)", NSStringFromClass(sub.class),
         sub.frame.origin.x, sub.frame.origin.y, sub.frame.size.width, sub.frame.size.height];
    }
    // Check SBAppLayout layoutAttributes sizingPolicy/size if available
    CGSize laSz = CGSizeZero; long long laPol = -1;
    id ws = host.window.windowScene;
    id sc = (ws && [ws respondsToSelector:@selector(switcherController)]) ? ((id (*)(id, SEL))objc_msgSend)(ws, @selector(switcherController)) : nil;
    id ls = (sc && [sc respondsToSelector:@selector(layoutState)]) ? ((id (*)(id, SEL))objc_msgSend)(sc, @selector(layoutState)) : nil;
    id al = (ls && [ls respondsToSelector:@selector(appLayout)]) ? ((id (*)(id, SEL))objc_msgSend)(ls, @selector(appLayout)) : nil;
    SEL diSel = NSSelectorFromString(@"displayItemRepresentation");
    SEL laSel = NSSelectorFromString(@"layoutAttributesForItem:");
    id di = [sh respondsToSelector:diSel] ? ((id (*)(id, SEL))objc_msgSend)(sh, diSel) : nil;
    id la = (al && di && [al respondsToSelector:laSel]) ? ((id (*)(id, SEL, id))objc_msgSend)(al, laSel, di) : nil;
    if (la && [la respondsToSelector:@selector(sizingPolicy)]) laPol = ((long long (*)(id, SEL))objc_msgSend)(la, @selector(sizingPolicy));
    if (la && [la respondsToSelector:@selector(attributedSize)]) laSz = ((CGSize (*)(id, SEL))objc_msgSend)(la, @selector(attributedSize));
    BP27_DebugLog("sliverdiag", @"bid=%@ hostInWin=%.0f,%.0f %.0fx%.0f sceneF=%.0f,%.0f %.0fx%.0f laPol=%lld laSz=%.3fx%.3f safe=%.0f/%.0f subs=[%@]",
             bid, hInWin.origin.x, hInWin.origin.y, hInWin.size.width, hInWin.size.height,
             sFrame.origin.x, sFrame.origin.y, sFrame.size.width, sFrame.size.height,
             laPol, laSz.width, laSz.height, sSafe.top, sSafe.bottom, subs);
}

static NSHashTable<UIView *> *gLiveHomeGrabbers;

static BOOL bp27_is_app_scene_home_grabber(UIView *hg) {
    if (!hg) return NO;
    if ([hg respondsToSelector:@selector(delegate)]) {
        id del = ((id (*)(id, SEL))objc_msgSend)(hg, @selector(delegate));
        if (del && [NSStringFromClass([del class]) containsString:@"Keyboard"]) return NO;
    }
    UIView *sup = hg.superview;
    while (sup) {
        NSString *cn = NSStringFromClass([sup class]);
        if ([cn containsString:@"CoverSheet"] || [cn containsString:@"LockScreen"] || [cn containsString:@"Keyboard"]) return NO;
        if ([cn containsString:@"SceneView"] || [cn containsString:@"SwitcherItemContainer"] ||
            [cn containsString:@"GrabberRotationView"] || [cn containsString:@"SpaceOverlay"]) {
            return YES;
        }
        sup = sup.superview;
    }
    return NO;
}

static void bp27_track_home_grabber(UIView *hg) {
    if (!hg) return;
    if (!gLiveHomeGrabbers) gLiveHomeGrabbers = [NSHashTable weakObjectsHashTable];
    if (![gLiveHomeGrabbers containsObject:hg]) {
        [gLiveHomeGrabbers addObject:hg];
        NSMutableString *chain = [NSMutableString string];
        UIView *v = hg.superview;
        for (int i = 0; i < 4 && v; i++) {
            [chain appendFormat:@"->%@", NSStringFromClass(v.class)];
            v = v.superview;
        }
        id del = [hg respondsToSelector:@selector(delegate)] ? ((id (*)(id, SEL))objc_msgSend)(hg, @selector(delegate)) : nil;
        BP27_Log("homebar", @"tracked %p del=%@ chain=%@ app=%d",
                 hg, del ? NSStringFromClass([del class]) : @"nil", chain,
                 bp27_is_app_scene_home_grabber(hg) ? 1 : 0);
    }
}

static void bp27_apply_2731_home_grabber_autohide(UIView *hg, BOOL sbHidden, BOOL appRequestsAutoHide) {
    if (!hg || !bp27_is_app_scene_home_grabber(hg)) return;
    BOOL active = BP27_SwitchEnabled("top_affordance") && (BP27_CurrentLiveMode() != BP27WindowingModeOff);
    if (!active) return;
    SEL getAH = @selector(autoHides);
    SEL setAH = @selector(setAutoHides:);
    SEL turnOn = NSSelectorFromString(@"turnOnAutoHideWithInitialDelay:");
    SEL resetAH = NSSelectorFromString(@"resetAutoHideWithInitialDelay:");
    BOOL wasAH = [hg respondsToSelector:getAH] && ((BOOL (*)(id, SEL))objc_msgSend)(hg, getAH);
    double delay = (sbHidden || appRequestsAutoHide) ? 1.0 : 2.0;
    if (!wasAH) {
        if ([hg respondsToSelector:turnOn]) {
            ((void (*)(id, SEL, double))objc_msgSend)(hg, turnOn, delay);
        } else if ([hg respondsToSelector:setAH]) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(hg, setAH, YES);
        }
    } else if ([hg respondsToSelector:resetAH]) {
        ((void (*)(id, SEL, double))objc_msgSend)(hg, resetAH, delay);
    }
    BOOL nowAH = [hg respondsToSelector:getAH] && ((BOOL (*)(id, SEL))objc_msgSend)(hg, getAH);
    BOOL effAH = [hg respondsToSelector:NSSelectorFromString(@"_autohideEffectivelyEnabled")]
        && ((BOOL (*)(id, SEL))objc_msgSend)(hg, NSSelectorFromString(@"_autohideEffectivelyEnabled"));
    BOOL isHid = [hg respondsToSelector:@selector(isHidden)] && ((BOOL (*)(id, SEL))objc_msgSend)(hg, @selector(isHidden));
    static NSString *sLastHGLog;
    NSString *sig = [NSString stringWithFormat:@"%p|%d|%d|%d|%d|%d", hg, sbHidden ? 1 : 0, appRequestsAutoHide ? 1 : 0, wasAH ? 1 : 0, nowAH ? 1 : 0, effAH ? 1 : 0];
    if (![sig isEqualToString:sLastHGLog]) {
        sLastHGLog = sig;
        BP27_Log("homebar", @"apply %p sbH=%d appReq=%d wasAH=%d nowAH=%d effAH=%d hid=%d a=%.2f delay=%.1f",
                 hg, sbHidden ? 1 : 0, appRequestsAutoHide ? 1 : 0, wasAH ? 1 : 0, nowAH ? 1 : 0, effAH ? 1 : 0,
                 isHid ? 1 : 0, hg.alpha, delay);
        if (sbHidden) {
            __weak UIView *weakHG = hg;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                UIView *s = weakHG;
                if (!s) return;
                BOOL hid2 = [s respondsToSelector:@selector(isHidden)] && ((BOOL (*)(id, SEL))objc_msgSend)(s, @selector(isHidden));
                UIView *pill = BP27_GetObjIvar(s, "_pillView");
                long long pres = [s respondsToSelector:@selector(presence)] ? ((long long (*)(id, SEL))objc_msgSend)(s, @selector(presence)) : -1;
                BP27_Log("homebar", @"after1.8s %p hid=%d a=%.2f vwH=%d pres=%lld pillA=%.2f",
                         s, hid2 ? 1 : 0, s.alpha, s.hidden ? 1 : 0, pres, pill ? pill.alpha : -1.0);
            });
        }
    }
}

static void bp27_sync_home_grabbers_for_vc(UIViewController *vc, BOOL sbHidden) {
    if (!vc || !vc.isViewLoaded || !vc.view.window) return;
    if (!BP27_SwitchEnabled("top_affordance") || BP27_CurrentLiveMode() == BP27WindowingModeOff) return;
    id sh = bp27_scene_handle_for_vc(vc);
    BOOL appReq = NO;
    SEL reqSel = NSSelectorFromString(@"isAutoHideEnabledForHomeAffordance");
    if (sh && [sh respondsToSelector:reqSel]) {
        appReq = ((BOOL (*)(id, SEL))objc_msgSend)(sh, reqSel);
    }
    SEL hgSel = @selector(homeGrabberView);
    NSMutableSet<UIView *> *found = [NSMutableSet set];
    if (gLiveHomeGrabbers) {
        for (UIView *hg in gLiveHomeGrabbers.allObjects) {
            if (hg && hg.window == vc.view.window) [found addObject:hg];
        }
    }
    id del = [vc respondsToSelector:@selector(delegate)] ? ((id (*)(id, SEL))objc_msgSend)(vc, @selector(delegate)) : nil;
    if (del && [del respondsToSelector:hgSel]) {
        UIView *hg = ((id (*)(id, SEL))objc_msgSend)(del, hgSel);
        if (hg) { bp27_track_home_grabber(hg); [found addObject:hg]; }
    }
    if (found.count == 0) {
        // Walk vc.view.window up to 1024 views to discover SBHomeGrabberView instances.
        NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:vc.view.window];
        NSUInteger visited = 0;
        while (q.count > 0 && visited < 1024) {
            UIView *cur = q.firstObject; [q removeObjectAtIndex:0]; visited++;
            if ([NSStringFromClass(cur.class) isEqualToString:@"SBHomeGrabberView"]) {
                bp27_track_home_grabber(cur);
                [found addObject:cur];
                continue;
            }
            if ([cur isKindOfClass:[UILabel class]] || [cur isKindOfClass:[UIImageView class]]) continue;
            for (UIView *sub in cur.subviews) [q addObject:sub];
        }
        if (found.count == 0) {
            static BOOL sLogMiss;
            if (!sLogMiss) { sLogMiss = YES; BP27_Log("homebar", @"no SBHomeGrabberView found in %@ (visited=%lu)", NSStringFromClass(vc.view.window.class), (unsigned long)visited); }
        }
    }
    for (UIView *hg in found) {
        bp27_apply_2731_home_grabber_autohide(hg, sbHidden, appReq);
    }
}

static IMP gOrigSBProvClientDiff;
static IMP gOrigSBProvSettingsDiff;

static void bp27_sbprov_clientDiff(id self, SEL _cmd, id handle, id diff, id ctx) {
    if (gOrigSBProvClientDiff) ((void (*)(id, SEL, id, id, id))gOrigSBProvClientDiff)(self, _cmd, handle, diff, ctx);
    if (BP27_SwitchEnabled("top_affordance") && gLiveAffordances && gLiveAffordances.count > 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            for (UIViewController *vc in gLiveAffordances.allObjects) {
                if (vc && vc.isViewLoaded) {
                    bp27_sync_traffic_lights(vc);
                    BOOL sbH = bp27_is_system_status_bar_hidden(vc);
                    bp27_sync_home_grabbers_for_vc(vc, sbH);
                }
            }
        });
    }
}

static void bp27_sbprov_settingsDiff(id self, SEL _cmd, id handle, id diff, id prev) {
    if (gOrigSBProvSettingsDiff) ((void (*)(id, SEL, id, id, id))gOrigSBProvSettingsDiff)(self, _cmd, handle, diff, prev);
    if (BP27_SwitchEnabled("top_affordance") && gLiveAffordances && gLiveAffordances.count > 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            for (UIViewController *vc in gLiveAffordances.allObjects) {
                if (vc && vc.isViewLoaded) {
                    bp27_sync_traffic_lights(vc);
                    BOOL sbH = bp27_is_system_status_bar_hidden(vc);
                    bp27_sync_home_grabbers_for_vc(vc, sbH);
                }
            }
        });
    }
}

static IMP gOrigHGAutohideEff;
static IMP gOrigHGTurnOff;

static BOOL bp27_hg_autohideEffectivelyEnabled(UIView *self, SEL _cmd) {
    bp27_track_home_grabber(self);
    BOOL orig = gOrigHGAutohideEff ? ((BOOL (*)(id, SEL))gOrigHGAutohideEff)(self, _cmd) : NO;
    if (orig) return YES;
    if (BP27_SwitchEnabled("top_affordance") && BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        // 16.0 turnOnAutoHideWithInitialDelay: (0x1c6187110) early-returns if this is YES while
        // _autoHides is still NO; only override to YES once autoHides is actually enabled (when
        // settings.autoHideOverride == BSSettingFlagNo would otherwise suppress 27.3.1 auto-hide).
        BOOL autoHides = [self respondsToSelector:@selector(autoHides)] &&
                         ((BOOL (*)(id, SEL))objc_msgSend)(self, @selector(autoHides));
        return autoHides && bp27_is_app_scene_home_grabber(self);
    }
    return NO;
}

static void bp27_hg_turnOffAutoHide(UIView *self, SEL _cmd, double delay) {
    bp27_track_home_grabber(self);
    if (BP27_SwitchEnabled("top_affordance") && BP27_CurrentLiveMode() != BP27WindowingModeOff &&
        BP27_ActiveSceneWantsStatusBarHidden() && bp27_is_app_scene_home_grabber(self)) {
        BOOL isAH = [self respondsToSelector:@selector(autoHides)] && ((BOOL (*)(id, SEL))objc_msgSend)(self, @selector(autoHides));
        SEL sel = isAH ? NSSelectorFromString(@"resetAutoHideWithInitialDelay:")
                       : NSSelectorFromString(@"turnOnAutoHideWithInitialDelay:");
        if ([self respondsToSelector:sel]) {
            ((void (*)(id, SEL, double))objc_msgSend)(self, sel, 1.0);
            return;
        }
    }
    if (gOrigHGTurnOff) ((void (*)(id, SEL, double))gOrigHGTurnOff)(self, _cmd, delay);
}

static void bp27_ls_reallySetUILocked(id self, SEL _cmd, BOOL locked) {
    if (gOrigLSReallySetLocked) ((void (*)(id, SEL, BOOL))gOrigLSReallySetLocked)(self, _cmd, locked);
    bp27_refresh_all_affordances_soon();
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

    Class sbViewCls = objc_getClass("SBMainDisplaySceneLayoutStatusBarView");
    if (sbViewCls) {
        SEL initSel = @selector(initWithFrame:);
        if (class_getInstanceMethod(sbViewCls, initSel))
            BP27_ReplaceMethod(sbViewCls, initSel, (IMP)bp27_sbViewInitWithFrame, "@@:{CGRect={CGPoint=dd}{CGSize=dd}}", &gOrigSBViewInit);
        SEL avSel = NSSelectorFromString(@"_statusBarAvoidanceFrame");
        if (class_getInstanceMethod(sbViewCls, avSel))
            BP27_ReplaceMethod(sbViewCls, avSel, (IMP)bp27_sbViewAvoidanceFrame, "{CGRect={CGPoint=dd}{CGSize=dd}}@:", &gOrigSBViewAvoidance);
        SEL sttSel = NSSelectorFromString(@"_statusBarScrollToTop:");
        if (class_getInstanceMethod(sbViewCls, sttSel))
            BP27_ReplaceMethod(sbViewCls, sttSel, (IMP)bp27_sbViewScrollToTop, "v@:@", &gOrigSBViewScrollToTop);
        BP27_Log("topaff", @"hooked SBMainDisplaySceneLayoutStatusBarView (inline avoidance + 27.3.1 double-tap status bar zoom)");
    }
    Class devAppCls = objc_getClass("SBDeviceApplicationSceneViewController");
    if (devAppCls) {
        SEL sttSel = NSSelectorFromString(@"_statusBarScrollToTop:");
        if (class_getInstanceMethod(devAppCls, sttSel)) {
            BP27_ReplaceMethod(devAppCls, sttSel, (IMP)bp27_devAppScrollToTop, "v@:@", &gOrigDevAppScrollToTop);
            BP27_Log("topaff", @"hooked SBDeviceApplicationSceneViewController _statusBarScrollToTop: (floating window double-tap zoom)");
        }
    }

    Class ccCls = objc_getClass("SBControlCenterController");
    if (ccCls) {
        SEL ddSel = NSSelectorFromString(@"_didDismiss");
        if (class_getInstanceMethod(ccCls, ddSel))
            BP27_ReplaceMethod(ccCls, ddSel, (IMP)bp27_cc_didDismiss, "v@:", &gOrigCCDidDismiss);
        SEL detSel = NSSelectorFromString(@"_didEndTransition");
        if (class_getInstanceMethod(ccCls, detSel))
            BP27_ReplaceMethod(ccCls, detSel, (IMP)bp27_cc_didEndTransition, "v@:", &gOrigCCDidEndTransition);
        SEL wpSel = NSSelectorFromString(@"_willPresent");
        if (class_getInstanceMethod(ccCls, wpSel))
            BP27_ReplaceMethod(ccCls, wpSel, (IMP)bp27_cc_willPresent, "v@:", &gOrigCCWillPresent);
        BP27_Log("topaff", @"hooked SBControlCenterController (_didDismiss/_didEndTransition/_willPresent) for pill re-sync");
    }
    Class lsCls = objc_getClass("SBLockScreenManager");
    if (lsCls) {
        SEL rslSel = NSSelectorFromString(@"_reallySetUILocked:");
        if (class_getInstanceMethod(lsCls, rslSel)) {
            BP27_ReplaceMethod(lsCls, rslSel, (IMP)bp27_ls_reallySetUILocked, "v@:B", &gOrigLSReallySetLocked);
            BP27_Log("topaff", @"hooked SBLockScreenManager _reallySetUILocked: for pill re-sync");
        }
    }

    Class sbProvCls = objc_getClass("SBDeviceApplicationSceneStatusBarStateProvider");
    if (sbProvCls) {
        SEL cdSel = NSSelectorFromString(@"sceneHandle:didUpdateClientSettingsWithDiff:transitionContext:");
        SEL sdSel = NSSelectorFromString(@"sceneHandle:didUpdateSettingsWithDiff:previousSettings:");
        if (class_getInstanceMethod(sbProvCls, cdSel))
            BP27_ReplaceMethod(sbProvCls, cdSel, (IMP)bp27_sbprov_clientDiff, "v@:@@@", &gOrigSBProvClientDiff);
        if (class_getInstanceMethod(sbProvCls, sdSel))
            BP27_ReplaceMethod(sbProvCls, sdSel, (IMP)bp27_sbprov_settingsDiff, "v@:@@@", &gOrigSBProvSettingsDiff);
        BP27_Log("topaff", @"hooked SBDeviceApplicationSceneStatusBarStateProvider client/settings diff (live chrome/status-bar sync)");
    }

    Class hgCls = objc_getClass("SBHomeGrabberView");
    if (hgCls) {
        SEL ahEff = NSSelectorFromString(@"_autohideEffectivelyEnabled");
        SEL tOff = NSSelectorFromString(@"turnOffAutoHideWithDelay:");
        if (class_getInstanceMethod(hgCls, ahEff))
            BP27_ReplaceMethod(hgCls, ahEff, (IMP)bp27_hg_autohideEffectivelyEnabled, "B@:", &gOrigHGAutohideEff);
        if (class_getInstanceMethod(hgCls, tOff))
            BP27_ReplaceMethod(hgCls, tOff, (IMP)bp27_hg_turnOffAutoHide, "v@:d", &gOrigHGTurnOff);
        BP27_Log("homebar", @"hooked SBHomeGrabberView (27.3.1 wantsAutoHideAlwaysEnabled + sbHidden auto-hide)");
    }

    int tok = 0;
    notify_register_dispatch("com.infernowolf19.backport27.windowing_mode_changed", &tok, dispatch_get_main_queue(), ^(int token) {
        (void)token;
        bp27_refresh_all_affordances();
    });

    BP27_Log("topaff", @"registered live SBTopAffordanceViewController slice (10+4 hooks + inline status-bar overlay + 27.3.1 double-tap zoom)");
}
