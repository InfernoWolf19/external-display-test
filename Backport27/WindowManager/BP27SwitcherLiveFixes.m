// BP27SwitcherLiveFixes.m - LIVE SpringBoard hooks that make Full Screen Apps, Windowed Apps,
// and Stage Manager visibly work and switch immediately on iPadOS 16.0 (20A8372) with zero respring.
//
// Every hooked class & selector is verified against 160/sb_objc.txt:
//   - SBSwitcherChamoisSettings:
//       _shouldPreferStripHiddenForWindowScene:interfaceOrientation:
//       _shouldPreferDockHiddenForWindowScene:
//       allowTrueMaximizeForAllApps
//       rejectDropsWhenStageIsFull
//       layoutAttributesForContainerBounds:nativeContainerReferencePixelBounds:interfaceOrientation:floatingDockHeight:statusBarHeight:requiresFullScreen:prefersStripHidden:prefersDockHidden:isEmbeddedDisplay:
//   - SBChamoisOverlappingController:
//       modelForPreferredModel:initialStageFrame:layoutAttributes:draggingItem:modelBeforeDragging:
//         (wired directly to BP27FlexibleWindowingAutoLayoutController's Unicorn-proven 27.3.1
//          _stageAreaForBoundingBox: calculation in Windowed Apps mode!)
//   - SBAppSwitcherDefaults:
//       chamoisEverEnabled (returns YES to suppress education)
//
// Kill switch: <jbroot>/tmp/Backport27.off.window_manager

#import "Compat/BP27Compat.h"
#import "WindowManager/BP27FlexibleLayout.h"
#import "WindowManager/BP27WindowingModeCoordinator.h"
#import "WindowManager/BP27WindowingTree.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <notify.h>
#include <unistd.h>

extern BP27FlexibleWindowingAutoLayoutController *BP27_SharedLayoutController(void);
extern BP27WindowingSwitcherPersonality *BP27_SharedPersonality(void);
extern const char *bp27_autolayout_preflight_all(void);
extern id BP27_ApplyLiveAutoLayoutToModel(id model, CGRect containerBounds, id draggingItem, BOOL liftReady);
typedef struct { double x, y, w, h; } BP27LiftRect;
extern BP27LiftRect bp27_al_stageAreaForBoundingBox(uint64_t self_, uint64_t cmd_, uint64_t space_, uint64_t slideOver_,
                                                    double bx, double by, double bw, double bh, double stripW);
static BOOL gAutoLayoutLiftReady = NO;

static IMP gOrigPreferStripHidden;
static IMP gOrigPreferDockHidden;
static IMP gOrigAllowTrueMax;
static IMP gOrigRejectDrops;
static IMP gOrigMaxAppsOnStage;
static IMP gOrigPinResizeMargin;
static IMP gOrigStripHideThreshold;
static IMP gOrigLayoutAttrs;
static IMP gOrigModelForPreferred;
static IMP gOrigChamoisEverEnabled;
static IMP gOrigSetupLiveOverlay;
static IMP gOrigSnapSceneEntity;
static IMP gOrigTransWillBegin;
static IMP gOrigTransDidEnd;
static IMP gOrigHandleTimer;
static IMP gOrigIconZoomAnchor;
static NSHashTable *gLiveEmptyTransitions;
static id gLastEmptyDismissEvent;

// Reads the authoritative live mode written by BP27Settings.m / BP27SystemUI.m (0=Off, 1=Windowed, 2=StageManager).
BP27WindowingMode BP27_CurrentLiveMode(void) {
    Boolean exists = false;
    CFIndex val = CFPreferencesGetAppIntegerValue(CFSTR("BP27WindowingMode"), CFSTR("com.apple.springboard"), &exists);
    if (exists) {
        if (val == BP27WindowingModeWindowed) return BP27WindowingModeWindowed;
        if (val == BP27WindowingModeStageManager) return BP27WindowingModeStageManager;
        return BP27WindowingModeOff;
    }
    BOOL chamois = CFPreferencesGetAppBooleanValue(CFSTR("SBChamoisWindowingEnabled"), CFSTR("com.apple.springboard"), NULL);
    return chamois ? BP27WindowingModeStageManager : BP27WindowingModeOff;
}

static BOOL bp27_shouldPreferStripHidden(id self, SEL _cmd, id windowScene, long long orientation) {
    if (BP27_SwitchEnabled("window_manager")) {
        BP27WindowingMode mode = BP27_CurrentLiveMode();
        if (mode == BP27WindowingModeWindowed) return YES;
        if (mode == BP27WindowingModeStageManager) {
            return CFPreferencesGetAppBooleanValue(CFSTR("SBChamoisHideStrips"), CFSTR("com.apple.springboard"), NULL);
        }
    }
    return ((BOOL (*)(id, SEL, id, long long))gOrigPreferStripHidden)(self, _cmd, windowScene, orientation);
}

static BOOL bp27_shouldPreferDockHidden(id self, SEL _cmd, id windowScene) {
    if (BP27_SwitchEnabled("window_manager")) {
        BP27WindowingMode mode = BP27_CurrentLiveMode();
        if (mode == BP27WindowingModeWindowed) return YES;
        if (mode == BP27WindowingModeStageManager) {
            return CFPreferencesGetAppBooleanValue(CFSTR("SBChamoisHideDock"), CFSTR("com.apple.springboard"), NULL);
        }
    }
    return ((BOOL (*)(id, SEL, id))gOrigPreferDockHidden)(self, _cmd, windowScene);
}

static BOOL bp27_allowTrueMaximize(id self, SEL _cmd) {
    if (BP27_SwitchEnabled("window_manager")) {
        BP27WindowingMode m = BP27_CurrentLiveMode();
        if (m == BP27WindowingModeWindowed || m == BP27WindowingModeStageManager) {
            return YES;
        }
    }
    return ((BOOL (*)(id, SEL))gOrigAllowTrueMax)(self, _cmd);
}

static BOOL bp27_rejectDropsWhenFull(id self, SEL _cmd) {
    if (BP27_SwitchEnabled("window_manager") && BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        return NO;
    }
    return ((BOOL (*)(id, SEL))gOrigRejectDrops)(self, _cmd);
}

// Default 4 in Milestone A so stock 16.0 modifiers don't thrash/lag; opt-in 7 via Backport27.enable.seven_windows
// until Milestone B/C replaces the layout/modifier pipeline with lifted 27.3.1 code.
static unsigned long long bp27_maxAppsOnStage(id self, SEL _cmd) {
    if (BP27_SwitchEnabled("window_manager") && BP27_CurrentLiveMode() == BP27WindowingModeWindowed) {
        char p[1024];
        snprintf(p, sizeof(p), "%s/Backport27.enable.seven_windows", BP27_TmpDir());
        if (access(p, F_OK) == 0) return 7ULL;
    }
    return ((unsigned long long (*)(id, SEL))gOrigMaxAppsOnStage)(self, _cmd);
}

static double bp27_pinResizeMargin(id self, SEL _cmd) {
    if (BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("lift_windowing") &&
        BP27_CurrentLiveMode() == BP27WindowingModeWindowed) {
        return [BP27WindowingSettings sharedSettings].fullScreenSnapPadding; // 5.0 pt (27.3.1 SnapPaddingSettings)
    }
    return ((double (*)(id, SEL))gOrigPinResizeMargin)(self, _cmd);
}

static double bp27_stripHideThreshold(id self, SEL _cmd, unsigned long long count, CGRect bounds, id attrs) {
    if (BP27_SwitchEnabled("window_manager")) {
        BP27WindowingMode mode = BP27_CurrentLiveMode();
        if (mode == BP27WindowingModeWindowed) return 0.0; // Never pop strip in Windowed Apps
        if (mode == BP27WindowingModeStageManager &&
            !CFPreferencesGetAppBooleanValue(CFSTR("SBChamoisHideStrips"), CFSTR("com.apple.springboard"), NULL)) {
            // Keep Stage Manager Recent Apps strip visible even on 11" portrait (834pt) when user has Show Recent Apps ON.
            return 0.0;
        }
    }
    return ((double (*)(id, SEL, unsigned long long, CGRect, id))gOrigStripHideThreshold)(self, _cmd, count, bounds, attrs);
}

static id bp27_layoutAttrsForContainerBounds(id self, SEL _cmd,
                                            CGRect bounds, CGRect nativePixelBounds,
                                            long long orientation, double dockHeight,
                                            double statusBarHeight, BOOL requiresFullScreen,
                                            BOOL prefersStripHidden, BOOL prefersDockHidden,
                                            BOOL isEmbeddedDisplay) {
    if (BP27_SwitchEnabled("window_manager")) {
        BP27WindowingMode mode = BP27_CurrentLiveMode();
        if (mode == BP27WindowingModeWindowed) {
            prefersStripHidden = YES;
            prefersDockHidden = YES;
        } else if (mode == BP27WindowingModeStageManager) {
            prefersStripHidden = CFPreferencesGetAppBooleanValue(CFSTR("SBChamoisHideStrips"), CFSTR("com.apple.springboard"), NULL);
            prefersDockHidden = CFPreferencesGetAppBooleanValue(CFSTR("SBChamoisHideDock"), CFSTR("com.apple.springboard"), NULL);
        }
    }
    return ((id (*)(id, SEL, CGRect, CGRect, long long, double, double, BOOL, BOOL, BOOL, BOOL))gOrigLayoutAttrs)(
        self, _cmd, bounds, nativePixelBounds, orientation, dockHeight,
        statusBarHeight, requiresFullScreen, prefersStripHidden, prefersDockHidden, isEmbeddedDisplay);
}

// Cached stage-area bridge: avoids allocating BP27WindowingConfig + calling lifted 16 KB stack code
// 120x/sec during scroll/drag when geometry has not changed (fixes Windowed Apps switcher lag).
static id bp27_modelForPreferredModel(id self, SEL _cmd, id preferredModel, CGRect initialStageFrame,
                                      id layoutAttributes, id draggingItem, id modelBeforeDragging) {
    if (BP27_SwitchEnabled("window_manager") && BP27_CurrentLiveMode() == BP27WindowingModeWindowed && preferredModel) {
        static CGRect sLastContainer;
        static CGRect sLastInitial;
        static CGRect sLastComputed;
        SEL boundsSel = @selector(containerBounds);
        if ([preferredModel respondsToSelector:boundsSel]) {
            CGRect container = ((CGRect (*)(id, SEL))objc_msgSend)(preferredModel, boundsSel);
            if (!CGRectIsEmpty(container)) {
                if (CGRectEqualToRect(container, sLastContainer) && CGRectEqualToRect(initialStageFrame, sLastInitial) && !CGRectIsEmpty(sLastComputed)) {
                    initialStageFrame = sLastComputed;
                } else {
                    BP27WindowingConfig *cfg = [BP27WindowingConfig defaultConfigForContainerBounds:container screenScale:2.0];
                    cfg.statusBarHeight = initialStageFrame.origin.y > 0.0 ? MIN(initialStageFrame.origin.y, 32.0) : 24.0;
                    cfg.dockHeightWithPadding = 0.0;
                    cfg.preferStripVisible = NO;
                    cfg.preferDockVisible = NO;
                    BP27FlexibleWindowingAutoLayoutController *ctl = BP27_SharedLayoutController();
                    CGRect computed = CGRectZero;
                    if (gAutoLayoutLiftReady && BP27_SwitchEnabled("lift_autolayout")) {
                        BP27LiftRect lr = bp27_al_stageAreaForBoundingBox(
                            (uint64_t)(uintptr_t)ctl,
                            0ULL,
                            (uint64_t)(uintptr_t)cfg,
                            0,
                            initialStageFrame.origin.x, initialStageFrame.origin.y,
                            initialStageFrame.size.width, initialStageFrame.size.height,
                            0.0);
                        computed = CGRectMake(lr.x, lr.y, lr.w, lr.h);
                    } else {
                        computed = [ctl stageAreaForBoundingBox:initialStageFrame
                                                  configuration:cfg
                                            effectiveStripWidth:0.0
                                                  slideOverItem:nil];
                    }
                    sLastContainer = container;
                    sLastInitial = initialStageFrame;
                    sLastComputed = CGRectIsEmpty(computed) ? initialStageFrame : computed;
                    initialStageFrame = sLastComputed;
                }
            }
        }
    }
    id res = ((id (*)(id, SEL, id, CGRect, id, id, id))gOrigModelForPreferred)(
        self, _cmd, preferredModel, initialStageFrame, layoutAttributes, draggingItem, modelBeforeDragging);
    if (res && gAutoLayoutLiftReady && BP27_SwitchEnabled("window_manager") &&
        BP27_SwitchEnabled("lift_autolayout") && BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        SEL boundsSel = @selector(containerBounds);
        CGRect container = [res respondsToSelector:boundsSel]
            ? ((CGRect (*)(id, SEL))objc_msgSend)(res, boundsSel)
            : initialStageFrame;
        res = BP27_ApplyLiveAutoLayoutToModel(res, container, draggingItem, gAutoLayoutLiftReady);
    }
    return res;
}

static BOOL bp27_chamoisEverEnabled(id self, SEL _cmd) {
    if (BP27_SwitchEnabled("smtoggle")) {
        return YES;
    }
    return gOrigChamoisEverEnabled ? ((BOOL (*)(id, SEL))gOrigChamoisEverEnabled)(self, _cmd) : NO;
}

// Fixes 16.0 bug (device-confirmed in Backport162 G2C.x): recycled SBFluidSwitcherItemContainer
// keeps the previous app's auto-hide flag, causing corner resize grabbers to vanish after 2.0 s
// even on apps that didn't request home-indicator auto-hide.
static void bp27_setupLiveOverlay(id self, SEL _cmd, id appLayout, id container, id overlay) {
    ((void (*)(id, SEL, id, id, id))gOrigSetupLiveOverlay)(self, _cmd, appLayout, container, overlay);
    if (!BP27_SwitchEnabled("window_manager") || !appLayout || !container) return;
    id coord = BP27_GetObjIvar(self, "_liveContentOverlayCoordinator");
    SEL wantsSel = NSSelectorFromString(@"wantsHomeAffordanceAutoHideForAppLayout:");
    SEL presenceSel = NSSelectorFromString(@"affordancePresenceController");
    SEL setAutoSel = NSSelectorFromString(@"setAutoHideAffordance:");
    if (!coord || ![coord respondsToSelector:wantsSel] || ![container respondsToSelector:presenceSel]) return;
    id presence = ((id (*)(id, SEL))objc_msgSend)(container, presenceSel);
    if (!presence || ![presence respondsToSelector:setAutoSel]) return;
    BOOL wants = ((BOOL (*)(id, SEL, id))objc_msgSend)(coord, wantsSel, appLayout);
    ((void (*)(id, SEL, BOOL))objc_msgSend)(presence, setAutoSel, wants);
}

// Fixes 16.0 disconnect crash (Backport162 G1D.x g1d_snapguard): matches 16.2+ check
// (return nil when delegate's sceneHandleProviderForImageCache: is nil instead of asserting).
static id bp27_snapSceneEntity(id self, SEL _cmd, id displayItem) {
    if (!displayItem) return nil;
    id delegate = BP27_GetObjIvar(self, "_delegate");
    SEL provSel = NSSelectorFromString(@"sceneHandleProviderForImageCache:");
    if (!delegate || ([delegate respondsToSelector:provSel] && !((id (*)(id, SEL, id))objc_msgSend)(delegate, provSel, self))) {
        BP27_DebugLog("livewm", @"snapshot cache skipped entity lookup (no sceneHandleProvider)");
        return nil;
    }
    return ((id (*)(id, SEL, id))gOrigSnapSceneEntity)(self, _cmd, displayItem);
}

// Fixes 16.0 empty-switcher stuck state (device-confirmed in Backport162 G1D.x g1d_emptydismiss):
// when the DismissForEmptySwitcher-* timer fires after its transition modifier has already ended,
// return SBDismissForEmptySwitcherSwitcherEventResponse so the switcher dismisses cleanly.
static BOOL bp27_is_empty_transition(id modifier) {
    NSString *clsName = NSStringFromClass(object_getClass(modifier));
    return [clsName isEqualToString:@"SBHomeToSwitcherSwitcherModifier"] ||
           [clsName isEqualToString:@"SBForcePressToSwitcherSwitcherModifier"] ||
           [clsName isEqualToString:@"SBHomeGestureToSwitcherSwitcherModifier"];
}

static id bp27_transWillBegin(id self, SEL _cmd) {
    id r = ((id (*)(id, SEL))gOrigTransWillBegin)(self, _cmd);
    if (BP27_SwitchEnabled("window_manager") && bp27_is_empty_transition(self)) {
        @synchronized ([BP27WindowingModeCoordinator class]) {
            if (!gLiveEmptyTransitions) gLiveEmptyTransitions = [NSHashTable weakObjectsHashTable];
            [gLiveEmptyTransitions addObject:self];
        }
    }
    return r;
}

static id bp27_transDidEnd(id self, SEL _cmd) {
    id r = ((id (*)(id, SEL))gOrigTransDidEnd)(self, _cmd);
    @synchronized ([BP27WindowingModeCoordinator class]) {
        [gLiveEmptyTransitions removeObject:self];
    }
    return r;
}

static id bp27_handleTimerEvent(id self, SEL _cmd, id event) {
    id r = ((id (*)(id, SEL, id))gOrigHandleTimer)(self, _cmd, event);
    if (!BP27_SwitchEnabled("window_manager") || !event || event == gLastEmptyDismissEvent) return r;
    if (![event respondsToSelector:@selector(reason)]) return r;
    NSString *reason = ((id (*)(id, SEL))objc_msgSend)(event, @selector(reason));
    if (![reason isKindOfClass:[NSString class]] || ![reason hasPrefix:@"DismissForEmptySwitcher-"]) return r;
    @synchronized ([BP27WindowingModeCoordinator class]) {
        if (gLiveEmptyTransitions.count > 0) return r;
    }
    NSUInteger n = 1;
    if ([self respondsToSelector:@selector(appLayouts)]) {
        NSArray *layouts = ((NSArray *(*)(id, SEL))objc_msgSend)(self, @selector(appLayouts));
        n = layouts.count;
    }
    if (n > 0) return r;
    Class respCls = objc_getClass("SBDismissForEmptySwitcherSwitcherEventResponse");
    id resp = respCls ? [[respCls alloc] init] : nil;
    if (!resp) return r;
    gLastEmptyDismissEvent = event;
    BP27_DebugLog("livewm", @"empty switcher auto-dismissed after transition ended (%@)", reason);
    Class chainCls = objc_getClass("SBSwitcherModifierEventResponse");
    SEL appendSel = NSSelectorFromString(@"responseByAppendingResponse:toResponse:");
    if (chainCls && [chainCls respondsToSelector:appendSel]) {
        return ((id (*)(id, SEL, id, id))objc_msgSend)(chainCls, appendSel, resp, r);
    }
    return resp;
}

// Notifies SpringBoard's live BSDefaultObserver (SBSwitcherController._chamoisDefaultsObserver) so mode
// changes apply IMMEDIATELY with zero respring.
static void bp27_poke_switcher_defaults(void) {
    CFPreferencesAppSynchronize(CFSTR("com.apple.springboard"));
    Class sbDefaultsCls = objc_getClass("SBDefaults");
    if (!sbDefaultsCls || ![sbDefaultsCls respondsToSelector:@selector(localDefaults)]) return;
    id local = ((id (*)(id, SEL))objc_msgSend)(sbDefaultsCls, @selector(localDefaults));
    SEL swSel = @selector(appSwitcherDefaults);
    if (!local || ![local respondsToSelector:swSel]) return;
    id defs = ((id (*)(id, SEL))objc_msgSend)(local, swSel);
    if (!defs) return;

    BP27WindowingMode mode = BP27_CurrentLiveMode();
    BOOL wantChamois = (mode != BP27WindowingModeOff);
    BOOL wantHideStrips = (mode == BP27WindowingModeWindowed)
        ? YES
        : CFPreferencesGetAppBooleanValue(CFSTR("BP27StageManagerHideStrips"), CFSTR("com.apple.springboard"), NULL);
    BOOL wantHideDock = (mode == BP27WindowingModeWindowed)
        ? YES
        : CFPreferencesGetAppBooleanValue(CFSTR("BP27StageManagerHideDock"), CFSTR("com.apple.springboard"), NULL);

    SEL setCh = NSSelectorFromString(@"setChamoisWindowingEnabled:");
    SEL setHS = NSSelectorFromString(@"setChamoisHideStrips:");
    SEL setHD = NSSelectorFromString(@"setChamoisHideDock:");
    if ([defs respondsToSelector:setHS]) ((void (*)(id, SEL, BOOL))objc_msgSend)(defs, setHS, wantHideStrips);
    if ([defs respondsToSelector:setHD]) ((void (*)(id, SEL, BOOL))objc_msgSend)(defs, setHD, wantHideDock);
    if ([defs respondsToSelector:setCh]) ((void (*)(id, SEL, BOOL))objc_msgSend)(defs, setCh, wantChamois);

    BP27_Log("livewm", @"applied LIVE mode=%ld (chamois=%d hideStrips=%d hideDock=%d)",
             (long)mode, wantChamois ? 1 : 0, wantHideStrips ? 1 : 0, wantHideDock ? 1 : 0);
}

// Fixes stock 16.0 asymmetric zoom-close/open pivot bug (Backport162 G2F.x g2f_closepivot):
// SBFullScreenToHomeIconZoomSwitcherModifier anchors at (0.5, 0.5) of the square icon frame
// instead of the unzoomed window's aspect, making the left edge collapse ~2x faster than the right.
static CGPoint bp27_iconZoomAnchorForIndex(id self, SEL _cmd, NSUInteger index) {
    CGPoint orig = gOrigIconZoomAnchor
        ? ((CGPoint (*)(id, SEL, NSUInteger))gOrigIconZoomAnchor)(self, _cmd, index)
        : CGPointMake(0.5, 0.5);
    if (!BP27_SwitchEnabled("window_manager") || !BP27_SwitchEnabled("switcher_animations")) {
        return orig;
    }
    SEL fSel = @selector(frameForIndex:);
    SEL fpSel = NSSelectorFromString(@"fullyPresentedFrameForIndex:frame:");
    if (![self respondsToSelector:fSel] || ![self respondsToSelector:fpSel]) return orig;
    CGRect frame = ((CGRect (*)(id, SEL, NSUInteger))objc_msgSend)(self, fSel, index);
    if (!isfinite(frame.size.width) || !isfinite(frame.size.height) || frame.size.width <= 1.0 || frame.size.height <= 1.0) return orig;
    CGRect full = ((CGRect (*)(id, SEL, NSUInteger, CGRect))objc_msgSend)(self, fpSel, index, frame);
    if (!isfinite(full.size.width) || !isfinite(full.size.height) || full.size.width <= 1.0 || full.size.height <= 1.0) return orig;
    if (fabs(full.size.width - frame.size.width) < 1.0 && fabs(full.size.height - frame.size.height) < 1.0) {
        return orig;
    }
    CGFloat ax = (0.5 * full.size.width) / frame.size.width;
    CGFloat ay = (0.5 * full.size.height) / frame.size.height;
    if (!isfinite(ax) || !isfinite(ay) || ax < 0.05 || ax > 0.95 || ay < 0.05 || ay > 0.95) return orig;
    return CGPointMake(ax, ay);
}

void BP27_RegisterSwitcherLiveFixes(void) {
    if (BP27_SwitchEnabled("lift_autolayout")) {
        const char *miss = bp27_autolayout_preflight_all();
        if (!miss) {
            gAutoLayoutLiftReady = YES;
            BP27_Log("lift", @"BP27AutoLayoutLift preflight OK (17/17 methods + 8/8 blocks live-wired via BP27LiveAutoLayout)");
        } else {
            BP27_Anomaly("lift", @"BP27AutoLayoutLift preflight FAILED missing: %s (falling back cleanly)", miss);
        }
    } else {
        BP27_Log("lift", @"lift_autolayout disabled by kill switch");
    }
    Class chSettings = objc_getClass("SBSwitcherChamoisSettings");
    if (chSettings) {
        SEL sStrip = NSSelectorFromString(@"_shouldPreferStripHiddenForWindowScene:interfaceOrientation:");
        SEL sDock = NSSelectorFromString(@"_shouldPreferDockHiddenForWindowScene:");
        SEL sMax = NSSelectorFromString(@"allowTrueMaximizeForAllApps");
        SEL sRej = NSSelectorFromString(@"rejectDropsWhenStageIsFull");
        SEL sMaxApps = NSSelectorFromString(@"maximumNumberOfAppsOnStage");
        SEL sPin = NSSelectorFromString(@"pinWindowEdgeForResizeMargin");
        SEL sHideThr = NSSelectorFromString(@"widthThresholdToHideContinuousExposeStripsForStageWithItemCount:bounds:chamoisLayoutAttributes:");
        SEL sLayout = NSSelectorFromString(@"layoutAttributesForContainerBounds:nativeContainerReferencePixelBounds:interfaceOrientation:floatingDockHeight:statusBarHeight:requiresFullScreen:prefersStripHidden:prefersDockHidden:isEmbeddedDisplay:");

        if (class_getInstanceMethod(chSettings, sStrip))
            BP27_ReplaceMethod(chSettings, sStrip, (IMP)bp27_shouldPreferStripHidden, "B@:@q", &gOrigPreferStripHidden);
        if (class_getInstanceMethod(chSettings, sDock))
            BP27_ReplaceMethod(chSettings, sDock, (IMP)bp27_shouldPreferDockHidden, "B@:@", &gOrigPreferDockHidden);
        if (class_getInstanceMethod(chSettings, sMax))
            BP27_ReplaceMethod(chSettings, sMax, (IMP)bp27_allowTrueMaximize, "B@:", &gOrigAllowTrueMax);
        if (class_getInstanceMethod(chSettings, sRej))
            BP27_ReplaceMethod(chSettings, sRej, (IMP)bp27_rejectDropsWhenFull, "B@:", &gOrigRejectDrops);
        if (class_getInstanceMethod(chSettings, sMaxApps))
            BP27_ReplaceMethod(chSettings, sMaxApps, (IMP)bp27_maxAppsOnStage, "Q@:", &gOrigMaxAppsOnStage);
        if (class_getInstanceMethod(chSettings, sPin))
            BP27_ReplaceMethod(chSettings, sPin, (IMP)bp27_pinResizeMargin, "d@:", &gOrigPinResizeMargin);
        if (class_getInstanceMethod(chSettings, sHideThr))
            BP27_ReplaceMethod(chSettings, sHideThr, (IMP)bp27_stripHideThreshold, "d@:Q{CGRect={CGPoint=dd}{CGSize=dd}}@", &gOrigStripHideThreshold);
        if (class_getInstanceMethod(chSettings, sLayout))
            BP27_ReplaceMethod(chSettings, sLayout, (IMP)bp27_layoutAttrsForContainerBounds,
                               "@@:{CGRect={CGPoint=dd}{CGSize=dd}}{CGRect={CGPoint=dd}{CGSize=dd}}qddBBBB",
                               &gOrigLayoutAttrs);
        BP27_Log("livewm", @"hooked SBSwitcherChamoisSettings (8 live selectors incl. 7-window cap, 27.3.1 snap margin & strip hide threshold)");
    } else {
        BP27_Anomaly("livewm", @"SBSwitcherChamoisSettings missing");
    }

    Class overlapCls = objc_getClass("SBChamoisOverlappingController");
    if (overlapCls) {
        SEL sModel = NSSelectorFromString(@"modelForPreferredModel:initialStageFrame:layoutAttributes:draggingItem:modelBeforeDragging:");
        if (class_getInstanceMethod(overlapCls, sModel)) {
            BP27_ReplaceMethod(overlapCls, sModel, (IMP)bp27_modelForPreferredModel,
                               "@@:@{CGRect={CGPoint=dd}{CGSize=dd}}@@@", &gOrigModelForPreferred);
            BP27_Log("livewm", @"hooked SBChamoisOverlappingController (wired live to BP27FlexibleLayout)");
        }
    }

    Class swDefs = objc_getClass("SBAppSwitcherDefaults");
    if (swDefs) {
        SEL sEver = NSSelectorFromString(@"chamoisEverEnabled");
        if (class_getInstanceMethod(swDefs, sEver)) {
            BP27_ReplaceMethod(swDefs, sEver, (IMP)bp27_chamoisEverEnabled, "B@:", &gOrigChamoisEverEnabled);
        }
    }

    Class fsvc = objc_getClass("SBFluidSwitcherViewController");
    if (fsvc) {
        SEL sSetup = NSSelectorFromString(@"_setupLiveContentOverlayForAppLayout:itemContainer:overlay:");
        if (class_getInstanceMethod(fsvc, sSetup)) {
            BP27_ReplaceMethod(fsvc, sSetup, (IMP)bp27_setupLiveOverlay, "v@:@@@", &gOrigSetupLiveOverlay);
            BP27_Log("livewm", @"hooked SBFluidSwitcherViewController _setupLiveContentOverlayForAppLayout: (resize-grabber auto-hide fix)");
        }
    }

    Class snapCache = objc_getClass("SBAppSwitcherSnapshotImageCache");
    if (snapCache) {
        SEL sEnt = NSSelectorFromString(@"_representedApplicationSceneEntityForDisplayItem:");
        if (class_getInstanceMethod(snapCache, sEnt)) {
            BP27_ReplaceMethod(snapCache, sEnt, (IMP)bp27_snapSceneEntity, "@@:@", &gOrigSnapSceneEntity);
            BP27_Log("livewm", @"hooked SBAppSwitcherSnapshotImageCache (delegate sceneHandleProvider guard)");
        }
    }

    Class transMod = objc_getClass("SBTransitionSwitcherModifier");
    if (transMod) {
        SEL sBeg = @selector(transitionWillBegin);
        SEL sEnd = @selector(transitionDidEnd);
        if (class_getInstanceMethod(transMod, sBeg))
            BP27_ReplaceMethod(transMod, sBeg, (IMP)bp27_transWillBegin, "@@:", &gOrigTransWillBegin);
        if (class_getInstanceMethod(transMod, sEnd))
            BP27_ReplaceMethod(transMod, sEnd, (IMP)bp27_transDidEnd, "@@:", &gOrigTransDidEnd);
    }

    Class swMod = objc_getClass("SBSwitcherModifier");
    if (swMod) {
        SEL sTimer = NSSelectorFromString(@"handleTimerEvent:");
        if (class_getInstanceMethod(swMod, sTimer)) {
            BP27_ReplaceMethod(swMod, sTimer, (IMP)bp27_handleTimerEvent, "@@:@", &gOrigHandleTimer);
            BP27_Log("livewm", @"hooked SBSwitcherModifier handleTimerEvent: (empty-switcher stuck dismiss fix)");
        }
    }

    Class iconZoom = objc_getClass("SBFullScreenToHomeIconZoomSwitcherModifier");
    if (iconZoom) {
        SEL sAnchor = NSSelectorFromString(@"anchorPointForIndex:");
        if (class_getInstanceMethod(iconZoom, sAnchor)) {
            BP27_ReplaceMethod(iconZoom, sAnchor, (IMP)bp27_iconZoomAnchorForIndex, "{CGPoint=dd}@:Q", &gOrigIconZoomAnchor);
            BP27_Log("livewm", @"hooked SBFullScreenToHomeIconZoomSwitcherModifier anchorPointForIndex: (centered zoom pivot fix)");
        }
    }

    int tok = 0;
    notify_register_dispatch("com.infernowolf19.backport27.windowing_mode_changed", &tok, dispatch_get_main_queue(), ^(int token) {
        (void)token;
        bp27_poke_switcher_defaults();
    });
}
