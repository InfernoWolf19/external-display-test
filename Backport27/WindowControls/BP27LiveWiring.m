// BP27LiveWiring.m - Connects Backport27's WindowControls (traffic lights + tiling menu),
// MenuBar (per-scene top-edge bar), and FlexibleWindowing layout engine to live SpringBoard windows.
// Verified against 20A8372 SpringBoard.framework:
//   - SBFluidSwitcherItemContainer (layoutSubviews, _delegate, appLayout)
//   - SBFluidSwitcherItemContainerDelegate (killContainer:forReason:, didSelectContainer:)
//   - UISceneDidActivateNotification (attaches BP27MenuBarWindow lazily on main queue)
// Zero SpringBoard singletons touched inside constructors.

#import "Compat/BP27Compat.h"
#import "WindowManager/BP27FlexibleLayout.h"
#import "WindowControls/BP27WindowControls.h"
#import "WindowControls/BP27MenuBar.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

static char kControlsWrapperKey;
static char kControlsVCKey;
static char kMenuBarWindowKey;
static char kMenuBarGestureKey;

static IMP gOrigContainerLayoutSubviews;
static BP27FlexibleWindowingAutoLayoutController *gLayoutController;
static __weak UIView *gLastActiveContainer;

static BP27FlexibleWindowingAutoLayoutController *bp27_layout_ctl(void) {
    if (!gLayoutController) gLayoutController = [BP27FlexibleWindowingAutoLayoutController new];
    return gLayoutController;
}

static NSString *bp27_app_name_for_container(UIView *container) {
    if (!container) return nil;
    id appLayout = BP27_GetObjIvar(container, "_appLayout");
    if (!appLayout) return nil;
    SEL selItem = NSSelectorFromString(@"itemForLayoutRole:");
    if (![appLayout respondsToSelector:selItem]) return nil;
    id item = ((id (*)(id, SEL, NSInteger))objc_msgSend)(appLayout, selItem, 1); // SBLayoutRolePrimary = 1
    if (!item) return nil;
    NSString *bid = [item respondsToSelector:@selector(bundleIdentifier)]
        ? ((id (*)(id, SEL))objc_msgSend)(item, @selector(bundleIdentifier))
        : nil;
    if (!bid.length) return nil;
    NSString *last = [bid componentsSeparatedByString:@"."].lastObject;
    return last.length ? last.capitalizedString : bid;
}

static void bp27_apply_tiling_zone_to_container(UIView *container, BP27TilingZone zone) {
    UIView *superview = container.superview;
    if (!container || !superview) return;
    CGRect bounds = superview.bounds;
    if (CGRectIsEmpty(bounds)) return;
    double scale = container.window.screen.scale > 0.0 ? container.window.screen.scale : 2.0;
    BP27WindowingConfig *cfg = [BP27WindowingConfig defaultConfigForContainerBounds:bounds screenScale:scale];
    CGRect stage = (zone == BP27TilingZoneFullScreen)
        ? bounds
        : [bp27_layout_ctl() stageAreaForBoundingBox:CGRectZero configuration:cfg effectiveStripWidth:0.0 slideOverItem:nil];
    CGRect target = [bp27_layout_ctl() frameForTilingZone:zone inStageArea:stage configuration:cfg];
    if (CGRectIsEmpty(target)) return;
    [UIView animateWithDuration:0.25 delay:0.0 usingSpringWithDamping:0.88 initialSpringVelocity:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
        container.frame = target;
    } completion:nil];
    BP27_DebugLog("live", @"tiled container %@ to zone %ld -> %@", container, (long)zone, NSStringFromCGRect(target));
}

// ------------------------------------------------------------------ WindowControls Delegate

@interface BP27ControlsBridge : NSObject <BP27WindowControlsViewControllerDelegate>
@property (nonatomic, weak) UIView *container;
@end

@implementation BP27ControlsBridge

- (void)windowControlsViewControllerDidTapClose:(BP27WindowControlsViewController *)controller {
    (void)controller;
    UIView *c = _container;
    if (!c) return;
    id delegate = BP27_GetObjIvar(c, "_delegate");
    SEL selKill = NSSelectorFromString(@"killContainer:forReason:");
    if (delegate && [delegate respondsToSelector:selKill]) {
        ((void (*)(id, SEL, id, NSInteger))objc_msgSend)(delegate, selKill, c, 0);
        BP27_DebugLog("live", @"close button invoked killContainer:forReason: on %@", c);
    }
}

- (void)windowControlsViewControllerDidTapMinimize:(BP27WindowControlsViewController *)controller {
    (void)controller;
    UIView *c = _container;
    if (!c) return;
    Class wsCls = objc_getClass("SBMainWorkspace");
    id ws = wsCls && [wsCls respondsToSelector:@selector(sharedInstanceIfExists)]
        ? ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(sharedInstanceIfExists))
        : nil;
    SEL selReq = NSSelectorFromString(@"requestTransitionWithBuilder:");
    if (ws && [ws respondsToSelector:selReq]) {
        BP27_DebugLog("live", @"minimize requested for container %@", c);
        [UIView animateWithDuration:0.22 animations:^{
            c.alpha = 0.0;
            c.transform = CGAffineTransformMakeScale(0.85, 0.85);
        } completion:^(BOOL finished) {
            (void)finished;
            c.transform = CGAffineTransformIdentity;
            c.alpha = 1.0;
            c.hidden = YES;
        }];
    }
}

- (void)windowControlsViewController:(BP27WindowControlsViewController *)controller didSelectTilingZone:(BP27TilingZone)zone {
    (void)controller;
    bp27_apply_tiling_zone_to_container(_container, zone);
}

@end

// ------------------------------------------------------------------ MenuBar Delegate & Gesture

@interface BP27MenuBarCoordinator : NSObject <BP27MenuBarViewControllerDelegate>
@property (nonatomic, weak) BP27MenuBarWindow *menuBarWindow;
@property (nonatomic, weak) BP27MenuBarViewController *menuBarVC;
@property (nonatomic, weak) UIWindowScene *windowScene;
- (void)handleTopEdgePan:(UIScreenEdgePanGestureRecognizer *)gr;
@end

@implementation BP27MenuBarCoordinator

- (void)handleTopEdgePan:(UIScreenEdgePanGestureRecognizer *)gr {
    if (!BP27_SwitchEnabled("menu_bar")) {
        [_menuBarVC setBarRevealed:NO animated:NO];
        return;
    }
    if (gr.state == UIGestureRecognizerStateBegan) {
        NSString *name = bp27_app_name_for_container(gLastActiveContainer);
        if (name.length) _menuBarVC.activeApplicationName = name;
        BOOL next = !_menuBarVC.isBarRevealed;
        [_menuBarVC setBarRevealed:next animated:YES];
        _menuBarWindow.hidden = NO;
    }
}

- (void)menuBarViewController:(BP27MenuBarViewController *)controller didSelectTilingZone:(BP27TilingZone)zone {
    [controller setBarRevealed:NO animated:YES];
    if (gLastActiveContainer) {
        bp27_apply_tiling_zone_to_container(gLastActiveContainer, zone);
    }
}

- (void)menuBarViewController:(BP27MenuBarViewController *)controller didSelectCommandIdentifier:(NSString *)identifier {
    [controller setBarRevealed:NO animated:YES];
    UIView *c = gLastActiveContainer;
    if ([identifier isEqualToString:@"file.close"] && c) {
        id delegate = BP27_GetObjIvar(c, "_delegate");
        SEL selKill = NSSelectorFromString(@"killContainer:forReason:");
        if (delegate && [delegate respondsToSelector:selKill]) {
            ((void (*)(id, SEL, id, NSInteger))objc_msgSend)(delegate, selKill, c, 0);
        }
    }
    BP27_DebugLog("live", @"menu bar command: %@", identifier);
}

@end

// ------------------------------------------------------------------ SBFluidSwitcherItemContainer Hook

static void bp27_ensure_controls_on_container(UIView *container) {
    BP27WindowControlsWrapperView *wrapper = objc_getAssociatedObject(container, &kControlsWrapperKey);
    BOOL enabled = BP27_SwitchEnabled("window_controls");
    BOOL eligible = enabled && container.bounds.size.width >= 240.0 && container.bounds.size.height >= 180.0 &&
                    BP27_GetObjIvar(container, "_appLayout") != nil;
    if (!eligible) {
        if (wrapper) wrapper.hidden = YES;
        return;
    }
    if (!wrapper) {
        BP27WindowControlsViewController *vc = [[BP27WindowControlsViewController alloc] initWithElements:BP27WindowControlElementAll];
        BP27ControlsBridge *bridge = [BP27ControlsBridge new];
        bridge.container = container;
        vc.delegate = bridge;
        // Retain bridge strongly via associated object on vc so delegate stays alive.
        objc_setAssociatedObject(vc, @selector(delegate), bridge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        wrapper = [[BP27WindowControlsWrapperView alloc] initWithWindowControlsView:vc.view];
        objc_setAssociatedObject(container, &kControlsVCKey, vc, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(container, &kControlsWrapperKey, wrapper, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [container addSubview:wrapper];
    }
    wrapper.hidden = NO;
    wrapper.frame = CGRectMake(8.0, 8.0, 96.0, 44.0);
    [container bringSubviewToFront:wrapper];
    gLastActiveContainer = container;
}

static void bp27_hook_container_layoutSubviews(id self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigContainerLayoutSubviews)(self, _cmd);
    if (![self isKindOfClass:[UIView class]]) return;
    bp27_ensure_controls_on_container((UIView *)self);
}

// ------------------------------------------------------------------ MenuBar Scene Attachment

static void bp27_attach_menubar_to_scene(UIWindowScene *ws) {
    if (!ws || ![ws isKindOfClass:[UIWindowScene class]]) return;
    Class sbWS = objc_getClass("SBWindowScene");
    if (sbWS && ![ws isKindOfClass:sbWS]) return;
    if (!ws.screen || ws.windows.count == 0) return;
    if (!BP27_SwitchEnabled("menu_bar")) return;
    if (objc_getAssociatedObject(ws, &kMenuBarWindowKey)) return;

    @try {
        BP27MenuBarWindow *win = [[BP27MenuBarWindow alloc] initWithWindowScene:ws];
        BP27MenuBarViewController *vc = [[BP27MenuBarViewController alloc] init];
        BP27MenuBarCoordinator *coord = [BP27MenuBarCoordinator new];
        coord.menuBarWindow = win;
        coord.menuBarVC = vc;
        coord.windowScene = ws;
        vc.delegate = coord;
        objc_setAssociatedObject(vc, @selector(delegate), coord, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        win.rootViewController = vc;
        win.hidden = NO;
        objc_setAssociatedObject(ws, &kMenuBarWindowKey, win, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        UIWindow *hostWin = ws.windows.firstObject;
        if (hostWin && !objc_getAssociatedObject(hostWin, &kMenuBarGestureKey)) {
            UIScreenEdgePanGestureRecognizer *pan = [[UIScreenEdgePanGestureRecognizer alloc]
                initWithTarget:coord action:@selector(handleTopEdgePan:)];
            pan.edges = UIRectEdgeTop;
            pan.cancelsTouchesInView = NO;
            [hostWin addGestureRecognizer:pan];
            objc_setAssociatedObject(hostWin, &kMenuBarGestureKey, pan, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        BP27_DebugLog("live", @"attached BP27MenuBarWindow to scene %@", ws);
    } @catch (NSException *ex) {
        BP27_Anomaly("live", @"exception attaching menu bar to scene %@: %@", ws, ex);
    }
}

void BP27_RegisterLiveWiring(void) {
    // Safety gate: stand-in overlay wiring is disabled unless explicitly opted in via Backport27.enable.live_overlay.
    // The real Backport27 window controls and menu bar will attach directly inside the lifted 27.3.1 windowing modifiers.
    NSString *optIn = [NSString stringWithFormat:@"%s/Backport27.enable.live_overlay", BP27_TmpDir()];
    if (![[NSFileManager defaultManager] fileExistsAtPath:optIn]) {
        BP27_Log("live", @"stand-in overlay wiring disabled by default (awaiting faithful 27.3.1 windowing modifier port)");
        return;
    }

    Class containerCls = objc_getClass("SBFluidSwitcherItemContainer");
    if (containerCls) {
        BP27_ReplaceMethod(containerCls, @selector(layoutSubviews),
                           (IMP)bp27_hook_container_layoutSubviews, "v@:", &gOrigContainerLayoutSubviews);
    } else {
        BP27_Anomaly("live", @"SBFluidSwitcherItemContainer missing");
    }

    [[NSNotificationCenter defaultCenter] addObserverForName:UISceneDidActivateNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        if ([note.object isKindOfClass:[UIWindowScene class]]) {
            bp27_attach_menubar_to_scene((UIWindowScene *)note.object);
        }
    }];
    BP27_Log("live", @"opt-in live overlay wiring registered");
}
