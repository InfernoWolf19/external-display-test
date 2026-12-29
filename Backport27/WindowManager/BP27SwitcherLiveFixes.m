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
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <notify.h>
#include <unistd.h>

extern BP27FlexibleWindowingAutoLayoutController *BP27_SharedLayoutController(void);
extern BP27WindowingSwitcherPersonality *BP27_SharedPersonality(void);
extern const char *bp27_autolayout_preflight_all(void);
extern id BP27_ApplyLiveAutoLayoutToModel(id model, CGRect containerBounds, id draggingItem, BOOL liftReady);
extern BOOL BP27_HasActiveTiledZone(void);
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
static IMP gOrigIconZoomBlur;
static Class gIconZoomSuper;
static IMP gOrigHorizCenterModel;
static IMP gOrigFlexGridHeights;
static IMP gOrigFlexGridWidths;
static IMP gOrigWindowDeleteDidEnd;
static Class gWindowDeleteSuperClass;
static IMP gOrigContainerPrepareReuse;
static IMP gOrigHomeGestureLayoutSettings;
static IMP gOrigHomeToGridOpacity;
static IMP gOrigHomeToGridBlur;
static Class gHomeToGridSuper;
static IMP gOrigCERootTransMod;
static IMP gOrigCETapOutside;
static Class gCETapOutsideSuper;
static IMP gOrigCEDistLead;
static IMP gOrigSwModHandleEvent;
static IMP gOrigRootUpdateFloor;
static IMP gOrigSceneHandleDestroyed;
static IMP gOrigContainerSetMaskView;
static Class gContainerSuperClass;
static IMP gOrigVCLayoutAppLayout;
static IMP gOrigMedusaHandleAction;
static IMP gOrigCtxSetReqAttrs;
static const void *kBP27ZoomMaskActiveKey = &kBP27ZoomMaskActiveKey;
static const void *kBP27ZoomMaskGenKey = &kBP27ZoomMaskGenKey;
static __thread double tBP27ZoomSyncUntil;
static __thread void *tBP27ZoomSyncSceneVC;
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
            // Threshold semantics (16.0 0x1c64138a0): strip hides when stageWidth >= threshold.
            // Returning 0.0 forced the strip to ALWAYS hide! Return bounds.size.width - 2.0 so
            // any stage-sized window keeps Recent Apps visible while maximized full-screen hides it.
            return MAX(0.0, bounds.size.width - 2.0);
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
    BP27WindowingMode mode = BP27_CurrentLiveMode();
    if (BP27_SwitchEnabled("window_manager")) {
        if (mode == BP27WindowingModeWindowed) {
            prefersStripHidden = YES;
            prefersDockHidden = YES;
        } else if (mode == BP27WindowingModeStageManager) {
            prefersStripHidden = CFPreferencesGetAppBooleanValue(CFSTR("SBChamoisHideStrips"), CFSTR("com.apple.springboard"), NULL);
            prefersDockHidden = CFPreferencesGetAppBooleanValue(CFSTR("SBChamoisHideDock"), CFSTR("com.apple.springboard"), NULL);
        }
    }
    id attrs = ((id (*)(id, SEL, CGRect, CGRect, long long, double, double, BOOL, BOOL, BOOL, BOOL))gOrigLayoutAttrs)(
        self, _cmd, bounds, nativePixelBounds, orientation, dockHeight,
        statusBarHeight, requiresFullScreen, prefersStripHidden, prefersDockHidden, isEmbeddedDisplay);
    // Fix 16.0 defaultWindowSize bug (AUDIT-REOPEN-0.6.7 / 16.2+ & 27.3.1 behavior):
    // Stock 16.0 returns an almost full-screen defaultWindowSize, covering the Recent Apps strip
    // and Dock in Stage Manager and hiding overlapping window chrome in Windowed Apps.
    if (attrs && BP27_SwitchEnabled("window_manager") && !requiresFullScreen &&
        mode != BP27WindowingModeOff && bounds.size.width > 400.0 && bounds.size.height > 400.0 &&
        [attrs respondsToSelector:@selector(defaultWindowSize)] &&
        [attrs respondsToSelector:@selector(setDefaultWindowSize:)]) {
        CGSize minDef = [attrs respondsToSelector:@selector(minimumDefaultWindowSize)]
            ? ((CGSize (*)(id, SEL))objc_msgSend)(attrs, @selector(minimumDefaultWindowSize))
            : CGSizeMake(320.0, 400.0);
        CGSize target = CGSizeZero;
        double topPad = MAX(statusBarHeight, 24.0) + 12.0;
        if (mode == BP27WindowingModeStageManager) {
            // Leave room beside Recent Apps strip (when shown) and above Dock (when shown).
            double stripPad = prefersStripHidden ? 24.0 : 148.0;
            double botPad = prefersDockHidden ? 24.0 : MAX(dockHeight + 18.0, 108.0);
            target = CGSizeMake(floor(bounds.size.width - stripPad - 24.0),
                                floor(bounds.size.height - topPad - botPad));
        } else if (mode == BP27WindowingModeWindowed) {
            // Centered free-form overlapping window (~88% x 84% of container, strip/dock hidden).
            target = CGSizeMake(floor(bounds.size.width * 0.88),
                                floor(bounds.size.height * 0.84));
        }
        if (isfinite(target.width) && isfinite(target.height) && target.width > 0.0 && target.height > 0.0) {
            target.width = MIN(bounds.size.width - 16.0, MAX(minDef.width, target.width));
            target.height = MIN(bounds.size.height - topPad, MAX(minDef.height, target.height));
            CGSize cur = ((CGSize (*)(id, SEL))objc_msgSend)(attrs, @selector(defaultWindowSize));
            if (target.width < cur.width - 8.0 || target.height < cur.height - 8.0) {
                ((void (*)(id, SEL, CGSize))objc_msgSend)(attrs, @selector(setDefaultWindowSize:), target);
                static NSString *sLastDefSig;
                NSString *defSig = [NSString stringWithFormat:@"%ld|%.0fx%.0f|%d|%d|%.0fx%.0f",
                                    (long)mode, bounds.size.width, bounds.size.height,
                                    prefersStripHidden ? 1 : 0, prefersDockHidden ? 1 : 0,
                                    target.width, target.height];
                if (![defSig isEqualToString:sLastDefSig]) {
                    sLastDefSig = defSig;
                    BP27_Log("livewm", @"defaultWindowSize %.0fx%.0f -> %.0fx%.0f (mode=%ld bounds=%.0fx%.0f hs=%d hd=%d)",
                             cur.width, cur.height, target.width, target.height,
                             (long)mode, bounds.size.width, bounds.size.height,
                             prefersStripHidden ? 1 : 0, prefersDockHidden ? 1 : 0);
                }
            }
        }
    }
    return attrs;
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

// Fixes 1-frame unblurred Home Screen flash on Yellow Minimize (v2_ymin_zoom #08 @ 299.5ms):
// SBFullScreenToHomeIconZoomSwitcherModifier inherits homeScreenBackdropBlurProgress, which briefly
// reports 0.0 during prepare phase before the icon zoom shrink commits.
static double bp27_iconZoomBackdropBlur(id self, SEL _cmd) {
    double orig = 0.0;
    if (gOrigIconZoomBlur) {
        orig = ((double (*)(id, SEL))gOrigIconZoomBlur)(self, _cmd);
    } else if (gIconZoomSuper) {
        struct objc_super sup = { self, gIconZoomSuper };
        orig = ((double (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, _cmd);
    }
    if (BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("switcher_animations") &&
        BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        SEL phSel = @selector(transitionPhase);
        if ([self respondsToSelector:phSel]) {
            unsigned long long phase = ((unsigned long long (*)(id, SEL))objc_msgSend)(self, phSel);
            if (phase <= 1) return 1.0;
        }
    }
    return orig;
}

// Fixes 16.0 forcibly re-centering tiled windows (Right Half stayed centered at x=328) and lets
// Windowed Apps keep free-form horizontal placement like iPadOS 27.3.1.
static void bp27_horizontallyCenterModel(id self, SEL _cmd, id model) {
    if (BP27_SwitchEnabled("window_manager") &&
        (BP27_HasActiveTiledZone() || BP27_CurrentLiveMode() == BP27WindowingModeWindowed)) {
        return;
    }
    ((void (*)(id, SEL, id))gOrigHorizCenterModel)(self, _cmd, model);
}

// Matches iPadOS 27.3.1 free-height / half / third tiling (SBSwitcherWindowingSettings minimumWindowHeight = 0.0):
// 16.0's _SBDisplayItemFlexibleGrid clamps heights above ~640pt in Landscape, preventing Top Half,
// Bottom Half, and Quarters from resizing down to ~393-417pt.
static void bp27_insert_desc_unique(NSMutableArray<NSNumber *> *arr, double val) {
    if (!isfinite(val) || val < 200.0) return;
    double rounded = floor(val * 2.0) * 0.5;
    for (NSNumber *n in arr) {
        if (fabs(n.doubleValue - rounded) < 1.5) return;
    }
    NSUInteger ins = arr.count;
    for (NSUInteger i = 0; i < arr.count; i++) {
        if (rounded > arr[i].doubleValue) { ins = i; break; }
    }
    [arr insertObject:@(rounded) atIndex:ins];
}

static id bp27_flexGridHeights(id self, SEL _cmd, double safeHeight, double minimumHeight) {
    if (BP27_SwitchEnabled("window_manager") && BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        double loweredMin = MIN(minimumHeight, 260.0);
        id res = ((id (*)(id, SEL, double, double))gOrigFlexGridHeights)(self, _cmd, safeHeight, loweredMin);
        if ([res isKindOfClass:[NSArray class]] && safeHeight >= 520.0) {
            NSMutableArray<NSNumber *> *mut = [res isKindOfClass:[NSMutableArray class]] ? res : [res mutableCopy];
            double spacing = 16.0;
            id attrs = BP27_GetObjIvar(self, "_chamoisLayoutAttributes");
            if (attrs && [attrs respondsToSelector:@selector(stageInterItemSpacing)]) {
                double s = ((double (*)(id, SEL))objc_msgSend)(attrs, @selector(stageInterItemSpacing));
                if (isfinite(s) && s >= 0.0 && s <= 64.0) spacing = s;
            }
            bp27_insert_desc_unique(mut, (safeHeight - spacing) * 0.5);
            return mut;
        }
        return res;
    }
    return ((id (*)(id, SEL, double, double))gOrigFlexGridHeights)(self, _cmd, safeHeight, minimumHeight);
}

static id bp27_flexGridWidths(id self, SEL _cmd, double safeWidth, double minimumWidth) {
    if (BP27_SwitchEnabled("window_manager") && BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        double loweredMin = MIN(minimumWidth, 260.0);
        id res = ((id (*)(id, SEL, double, double))gOrigFlexGridWidths)(self, _cmd, safeWidth, loweredMin);
        if ([res isKindOfClass:[NSArray class]] && safeWidth >= 600.0) {
            NSMutableArray<NSNumber *> *mut = [res isKindOfClass:[NSMutableArray class]] ? res : [res mutableCopy];
            double spacing = 16.0;
            id attrs = BP27_GetObjIvar(self, "_chamoisLayoutAttributes");
            if (attrs && [attrs respondsToSelector:@selector(stageInterItemSpacing)]) {
                double s = ((double (*)(id, SEL))objc_msgSend)(attrs, @selector(stageInterItemSpacing));
                if (isfinite(s) && s >= 0.0 && s <= 64.0) spacing = s;
            }
            bp27_insert_desc_unique(mut, (safeWidth - spacing) * 0.5);
            bp27_insert_desc_unique(mut, (safeWidth - spacing * 2.0) / 3.0);
            return mut;
        }
        return res;
    }
    return ((id (*)(id, SEL, double, double))gOrigFlexGridWidths)(self, _cmd, safeWidth, minimumWidth);
}

// Fixes 16.0 stuck whole-window blur after Close + reopen (AUDIT-BLUR-0.6.3):
// 16.0 SBWindowDeleteSwitcherModifier emits SBBlurItemContainerSwitcherEventResponse(shouldBlur=YES)
// in transitionWillUpdate, but lacks -transitionDidEnd to emit shouldBlur=NO (added in 16.2+/27.3.1).
static id bp27_windowDeleteTransitionDidEnd(id self, SEL _cmd) {
    id resp = nil;
    if (gOrigWindowDeleteDidEnd) {
        resp = ((id (*)(id, SEL))gOrigWindowDeleteDidEnd)(self, _cmd);
    } else if (gWindowDeleteSuperClass) {
        struct objc_super sup = { self, gWindowDeleteSuperClass };
        resp = ((id (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, _cmd);
    }
    if (!BP27_SwitchEnabled("window_manager")) return resp;
    id appLayout = BP27_GetObjIvar(self, "_centerWindowAppLayout");
    Class blurCls = objc_getClass("SBBlurItemContainerSwitcherEventResponse");
    Class chainCls = objc_getClass("SBSwitcherModifierEventResponse");
    SEL initSel = NSSelectorFromString(@"initWithAppLayout:shouldBlur:animationUpdateMode:");
    SEL appendSel = NSSelectorFromString(@"responseByAppendingResponse:toResponse:");
    if (appLayout && blurCls && chainCls && [chainCls respondsToSelector:appendSel]) {
        id unblur = [blurCls alloc];
        if ([unblur respondsToSelector:initSel]) {
            unblur = ((id (*)(id, SEL, id, BOOL, long long))objc_msgSend)(unblur, initSel, appLayout, NO, 2LL);
            if (unblur) {
                resp = ((id (*)(id, SEL, id, id))objc_msgSend)(chainCls, appendSel, unblur, resp);
                BP27_DebugLog("livewm", @"emitted SBWindowDeleteSwitcherModifier transitionDidEnd unblur for %@", appLayout);
            }
        }
    }
    return resp;
}

// Safety net for AUDIT-BLUR-0.6.3: recycled SBFluidSwitcherItemContainer must not retain
// a stale gaussianBlur CAFilter, shouldRasterize=YES, or orphaned zoom maskView.
static void bp27_containerPrepareForReuse(id self, SEL _cmd) {
    if (gOrigContainerPrepareReuse) {
        ((void (*)(id, SEL))gOrigContainerPrepareReuse)(self, _cmd);
    }
    if (!BP27_SwitchEnabled("window_manager") || ![self isKindOfClass:[UIView class]]) return;
    UIView *v = (UIView *)self;
    NSArray *filters = v.layer.filters;
    if (filters.count > 0) {
        for (id f in filters) {
            NSString *name = [f respondsToSelector:@selector(name)] ? ((id (*)(id, SEL))objc_msgSend)(f, @selector(name)) : nil;
            if ([name isKindOfClass:[NSString class]] && [name isEqualToString:@"gaussianBlur"]) {
                v.layer.filters = nil;
                v.layer.shouldRasterize = NO;
                break;
            }
        }
    }
    if (v.maskView) {
        v.maskView = nil;
    }
}

// Fixes 16.0 abrupt frame-1 jump when closing via home swipe (CLOSE-SMOOTH-0.7.5):
// Copies trackingResponse/trackingDampingRatio from default layoutSettings when the fresh
// settings object returned during a mode-3 gesture has trackingResponse == 0.
static id bp27_homeGestureLayoutSettings(id self, SEL _cmd, id appLayout, id settings) {
    id res = ((id (*)(id, SEL, id, id))gOrigHomeGestureLayoutSettings)(self, _cmd, appLayout, settings);
    if (!BP27_SwitchEnabled("window_manager") || !BP27_SwitchEnabled("switcher_animations")) return res;
    if (!res || res == settings || !settings) return res;
    Ivar ivStart = class_getInstanceVariable(object_getClass(self), "_startingEnvironmentMode");
    if (!ivStart) ivStart = class_getInstanceVariable(objc_getClass("SBHomeGestureSwitcherModifier"), "_startingEnvironmentMode");
    if (!ivStart) return res;
    ptrdiff_t offS = ivar_getOffset(ivStart);
    long long startMode = *(const long long *)((const uint8_t *)(__bridge const void *)self + offS);
    if (startMode != 3) return res;
    unsigned long long phase = [self respondsToSelector:@selector(gesturePhase)]
        ? ((unsigned long long (*)(id, SEL))objc_msgSend)(self, @selector(gesturePhase))
        : 0ULL;
    if (phase != 1 && phase != 2) return res;
    SEL getTR = NSSelectorFromString(@"trackingResponse");
    SEL setTR = NSSelectorFromString(@"setTrackingResponse:");
    SEL getTD = NSSelectorFromString(@"trackingDampingRatio");
    SEL setTD = NSSelectorFromString(@"setTrackingDampingRatio:");
    if ([res respondsToSelector:getTR] && [res respondsToSelector:setTR] &&
        [settings respondsToSelector:getTR]) {
        double curTR = ((double (*)(id, SEL))objc_msgSend)(res, getTR);
        double defTR = ((double (*)(id, SEL))objc_msgSend)(settings, getTR);
        if (curTR == 0.0 && isfinite(defTR) && defTR > 0.0) {
            ((void (*)(id, SEL, double))objc_msgSend)(res, setTR, defTR);
            if ([res respondsToSelector:setTD] && [settings respondsToSelector:getTD]) {
                double defTD = ((double (*)(id, SEL))objc_msgSend)(settings, getTD);
                if (isfinite(defTD) && defTD > 0.0) {
                    ((void (*)(id, SEL, double))objc_msgSend)(res, setTD, defTD);
                }
            }
        }
    }
    return res;
}

// Fixes 16.0 leftover app card flash on left edge after dismissing App Switcher (AUDIT-HOMEFLASH-0.6.8):
// Compute the slide distance against ALL cards' rendered right edges (not just the visible chain
// starting at count-1), so every card glides smoothly completely off the left edge instead of
// vanishing on frame 1 or stopping stuck at x=0..360.
static double bp27_ceDistanceToLeadingEdge(id self, SEL _cmd, NSUInteger idx) {
    double orig = gOrigCEDistLead
        ? ((double (*)(id, SEL, NSUInteger))gOrigCEDistLead)(self, _cmd, idx)
        : 0.0;
    if (!BP27_SwitchEnabled("window_manager") || !BP27_SwitchEnabled("switcher_animations") ||
        BP27_CurrentLiveMode() == BP27WindowingModeOff) {
        return orig;
    }
    SEL fSel = @selector(frameForIndex:);
    SEL sSel = @selector(scaleForIndex:);
    SEL alSel = @selector(appLayouts);
    SEL vbSel = NSSelectorFromString(@"switcherViewBounds");
    SEL rtlSel = NSSelectorFromString(@"isRTLEnabled");
    SEL hsSel = NSSelectorFromString(@"_horizontalSpacing");
    if (![self respondsToSelector:fSel] || ![self respondsToSelector:sSel] || ![self respondsToSelector:alSel]) {
        return orig;
    }
    NSArray *layouts = ((NSArray *(*)(id, SEL))objc_msgSend)(self, alSel);
    NSUInteger count = [layouts isKindOfClass:[NSArray class]] ? layouts.count : 0;
    if (count == 0) return orig;
    CGRect bounds = [self respondsToSelector:vbSel]
        ? ((CGRect (*)(id, SEL))objc_msgSend)(self, vbSel)
        : CGRectMake(0, 0, 1194, 834);
    BOOL rtl = [self respondsToSelector:rtlSel] && ((BOOL (*)(id, SEL))objc_msgSend)(self, rtlSel);
    double gap = [self respondsToSelector:hsSel]
        ? ((double (*)(id, SEL))objc_msgSend)(self, hsSel)
        : 48.0;
    if (!isfinite(gap) || gap < 0.0) gap = 48.0;
    double best = orig;
    for (NSUInteger i = 0; i < count; i++) {
        CGRect f = ((CGRect (*)(id, SEL, NSUInteger))objc_msgSend)(self, fSel, i);
        double sc = ((double (*)(id, SEL, NSUInteger))objc_msgSend)(self, sSel, i);
        if (!isfinite(f.origin.x) || !isfinite(f.size.width) || !isfinite(sc) || sc <= 0.0) continue;
        double cx = CGRectGetMidX(f);
        double halfW = f.size.width * sc * 0.5;
        double edge = rtl ? (bounds.size.width - (cx - halfW)) : (cx + halfW);
        double d = edge + gap;
        if (isfinite(d) && d > best) best = d;
    }
    return best;
}

// Fixes 1-frame unblurred Home Screen flash on 2->1 switcher dismiss (1a_tapout60 #16 @ 406.3ms):
// Keep backdrop fully blurred (1.0) during SBHomeToGridSwitcherModifier dir=0 prepare phase (phase<=1),
// then release to 0.0 during transitionWillUpdate (phase>=2) so the blur fades down smoothly from 1->0.
static double bp27_homeToGridBackdropBlur(id self, SEL _cmd) {
    double orig = 0.0;
    if (gOrigHomeToGridBlur) {
        orig = ((double (*)(id, SEL))gOrigHomeToGridBlur)(self, _cmd);
    } else if (gHomeToGridSuper) {
        struct objc_super sup = { self, gHomeToGridSuper };
        orig = ((double (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, _cmd);
    }
    if (BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("switcher_animations") &&
        BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        SEL dirSel = @selector(direction);
        SEL phSel = @selector(transitionPhase);
        if ([self respondsToSelector:dirSel] && [self respondsToSelector:phSel]) {
            long long dir = ((long long (*)(id, SEL))objc_msgSend)(self, dirSel);
            unsigned long long phase = ((unsigned long long (*)(id, SEL))objc_msgSend)(self, phSel);
            if (dir == 0 && phase <= 1) return 1.0;
            if (dir == 0 && phase >= 2) return 0.0;
            if (dir == 1 && phase <= 1) return 0.0;
            if (dir == 1 && phase >= 2) return 1.0;
        }
    }
    return orig;
}

static double bp27_homeToGridOpacity(id self, SEL _cmd, long long role, id appLayout, NSUInteger index) {
    double orig = ((double (*)(id, SEL, long long, id, NSUInteger))gOrigHomeToGridOpacity)(self, _cmd, role, appLayout, index);
    if (orig > 0.0 && BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("switcher_animations") &&
        BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        SEL dirSel = @selector(direction);
        SEL effSel = NSSelectorFromString(@"isEffectivelyHome");
        SEL mulSel = NSSelectorFromString(@"multitaskingModifier");
        SEL fSel = @selector(frameForIndex:);
        SEL sSel = @selector(scaleForIndex:);
        SEL vbSel = NSSelectorFromString(@"switcherViewBounds");
        if ([self respondsToSelector:dirSel] && [self respondsToSelector:effSel] && [self respondsToSelector:mulSel]) {
            long long dir = ((long long (*)(id, SEL))objc_msgSend)(self, dirSel);
            BOOL effHome = ((BOOL (*)(id, SEL))objc_msgSend)(self, effSel);
            id multi = ((id (*)(id, SEL))objc_msgSend)(self, mulSel);
            Class ceMulti = objc_getClass("SBAppSwitcherContinuousExposeSwitcherModifier");
            if (dir == 0 && effHome && ceMulti && [multi isKindOfClass:ceMulti]) {
                // Only suppress opacity as a safety net if the slid frame would still sit on screen.
                if ([self respondsToSelector:fSel] && [self respondsToSelector:sSel] && [self respondsToSelector:vbSel]) {
                    CGRect f = ((CGRect (*)(id, SEL, NSUInteger))objc_msgSend)(self, fSel, index);
                    double sc = ((double (*)(id, SEL, NSUInteger))objc_msgSend)(self, sSel, index);
                    CGRect bounds = ((CGRect (*)(id, SEL))objc_msgSend)(self, vbSel);
                    if (isfinite(f.origin.x) && isfinite(f.size.width) && isfinite(sc) && sc > 0.0) {
                        double w = f.size.width * sc, h = f.size.height * sc;
                        CGRect rendered = CGRectMake(CGRectGetMidX(f) - w * 0.5, CGRectGetMidY(f) - h * 0.5, w, h);
                        if (!CGRectIntersectsRect(rendered, bounds)) {
                            return orig; // Already slid fully off-screen: keep visible so it slides smoothly!
                        }
                    }
                }
                return 0.0;
            }
        }
    }
    return orig;
}

// Fixes stock 16.0 lack of animation when dismissing App Switcher via empty-space tap or
// empty-switcher dismiss (SBContinuousExposeRootSwitcherModifier returns nil for animated
// non-gesture 2->1 and 1->2 transitions — 16.2+/27.3.1 fill with HomeToGrid / ToHome).
static id bp27_ceRootTransitionModifier(id self, SEL _cmd, id event) {
    id orig = gOrigCERootTransMod
        ? ((id (*)(id, SEL, id))gOrigCERootTransMod)(self, _cmd, event)
        : nil;
    if (orig || !BP27_SwitchEnabled("window_manager") || !BP27_SwitchEnabled("switcher_animations") ||
        !event || BP27_CurrentLiveMode() == BP27WindowingModeOff) {
        return orig;
    }
    SEL hSel = @selector(isHandled);
    SEL gSel = @selector(isGestureInitiated);
    SEL aSel = @selector(isAnimated);
    if (([event respondsToSelector:hSel] && ((BOOL (*)(id, SEL))objc_msgSend)(event, hSel)) ||
        ([event respondsToSelector:gSel] && ((BOOL (*)(id, SEL))objc_msgSend)(event, gSel)) ||
        ([event respondsToSelector:aSel] && !((BOOL (*)(id, SEL))objc_msgSend)(event, aSel))) {
        return nil;
    }
    long long fromM = [event respondsToSelector:@selector(fromEnvironmentMode)]
        ? ((long long (*)(id, SEL))objc_msgSend)(event, @selector(fromEnvironmentMode)) : 0;
    long long toM = [event respondsToSelector:@selector(toEnvironmentMode)]
        ? ((long long (*)(id, SEL))objc_msgSend)(event, @selector(toEnvironmentMode)) : 0;
    if (!((fromM == 2 && toM == 1) || (fromM == 1 && toM == 2))) {
        return nil;
    }
    id tid = [event respondsToSelector:@selector(transitionID)]
        ? ((id (*)(id, SEL))objc_msgSend)(event, @selector(transitionID)) : nil;
    SEL mmSel = NSSelectorFromString(@"multitaskingModifierForEvent:");
    id mm = [self respondsToSelector:mmSel]
        ? ((id (*)(id, SEL, id))objc_msgSend)(self, mmSel, event) : nil;
    if (!mm) mm = BP27_GetObjIvar(self, "_multitaskingModifier");
    id mmCopy = (mm && [mm respondsToSelector:@selector(copy)]) ? [mm copy] : mm;
    Class h2gCls = objc_getClass("SBHomeToGridSwitcherModifier");
    SEL initSel = NSSelectorFromString(@"initWithTransitionID:direction:multitaskingModifier:");
    if (tid && mmCopy && h2gCls) {
        id obj = [h2gCls alloc];
        if ([obj respondsToSelector:initSel]) {
            long long dir = (toM == 2) ? 1LL : 0LL;
            id mod = ((id (*)(id, SEL, id, long long, id))objc_msgSend)(obj, initSel, tid, dir, mmCopy);
            if (mod) {
                BP27_DebugLog("livewm", @"filled nil CE root %lld->%lld transition with SBHomeToGridSwitcherModifier (dir=%lld)",
                              fromM, toM, dir);
                return mod;
            }
        }
    }
    return nil;
}

// Fixes stock 16.0 SBAppSwitcherContinuousExposeSwitcherModifier inheriting SBSwitcherModifier's
// no-op handleTapOutsideToDismissEvent: (mirrors SBGridSwitcherModifier 0x1c640b358 so tapping
// empty space triggers an animated 2->1 home screen transition instead of a hard cut).
static id bp27_ceTapOutsideToDismiss(id self, SEL _cmd, id event) {
    id resp = nil;
    if (gOrigCETapOutside) {
        resp = ((id (*)(id, SEL, id))gOrigCETapOutside)(self, _cmd, event);
    } else if (gCETapOutsideSuper) {
        struct objc_super sup = { self, gCETapOutsideSuper };
        resp = ((id (*)(struct objc_super *, SEL, id))objc_msgSendSuper)(&sup, _cmd, event);
    }
    if (!BP27_SwitchEnabled("window_manager") || !BP27_SwitchEnabled("switcher_animations") ||
        BP27_CurrentLiveMode() == BP27WindowingModeOff) {
        return resp;
    }
    if (event && [event respondsToSelector:@selector(isHandled)] &&
        ((BOOL (*)(id, SEL))objc_msgSend)(event, @selector(isHandled))) {
        return resp;
    }
    Class reqCls = objc_getClass("SBSwitcherTransitionRequest");
    Class prCls = objc_getClass("SBPerformTransitionSwitcherEventResponse");
    Class chainCls = objc_getClass("SBSwitcherModifierEventResponse");
    SEL reqSel = NSSelectorFromString(@"requestForActivatingHomeScreen");
    SEL initSel = NSSelectorFromString(@"initWithTransitionRequest:gestureInitiated:");
    SEL appSel = NSSelectorFromString(@"responseByAppendingResponse:toResponse:");
    if (reqCls && prCls && chainCls && [reqCls respondsToSelector:reqSel] && [chainCls respondsToSelector:appSel]) {
        id req = ((id (*)(id, SEL))objc_msgSend)(reqCls, reqSel);
        id pr = [prCls alloc];
        if (req && [pr respondsToSelector:initSel]) {
            pr = ((id (*)(id, SEL, id, BOOL))objc_msgSend)(pr, initSel, req, NO);
            if (pr) {
                BP27_DebugLog("livewm", @"CE switcher tap-outside -> animated home dismiss");
                return ((id (*)(id, SEL, id, id))objc_msgSend)(chainCls, appSel, pr, resp);
            }
        }
    }
    return resp;
}

// Fixes 16.0 over-release crash on event types > 35 (AUDIT-RETAIN-CRASH-0.7.3):
// -[SBSwitcherModifier _handleEvent:] returns unretained self via objc_autoreleaseReturnValue
// in its default branch (types > 35), causing SIGSEGV in objc_retain on a freed modifier.
static id bp27_swModHandleEvent(id self, SEL _cmd, id event) {
    SEL typeSel = @selector(type);
    if (event && [event respondsToSelector:typeSel]) {
        long long t = ((long long (*)(id, SEL))objc_msgSend)(event, typeSel);
        if (t > 35) {
            SEL hSel = nil;
            if (t == 36) hSel = NSSelectorFromString(@"handleContinuousExposeStripEdgeProtectTongueEvent:");
            else if (t == 37) hSel = NSSelectorFromString(@"handleTapAppLayoutHeaderEvent:");
            else if (t == 38) hSel = NSSelectorFromString(@"handlePointerCrossedDisplayBoundaryEvent:");
            if (hSel && [self respondsToSelector:hSel]) {
                return ((id (*)(id, SEL, id))objc_msgSend)(self, hSel, event);
            }
            return nil;
        }
    }
    return gOrigSwModHandleEvent ? ((id (*)(id, SEL, id))gOrigSwModHandleEvent)(self, _cmd, event) : nil;
}

// Guards 16.0 NSInternalInconsistencyException "A floor modifier is required" on stale transition
// end events during rapid app switches / empty-switcher dismissal (CORE-LEFTOVERS-0.7.9 §6).
static void bp27_rootUpdateFloor(id self, SEL _cmd, id event) {
    if (BP27_SwitchEnabled("window_manager") && event) {
        SEL fSel = NSSelectorFromString(@"floorModifierForTransitionEvent:");
        if ([self respondsToSelector:fSel]) {
            id candidate = ((id (*)(id, SEL, id))objc_msgSend)(self, fSel, event);
            if (!candidate) {
                BP27_Anomaly("livewm", @"kept current floor (floorModifierForTransitionEvent: nil on %@)",
                             NSStringFromClass(object_getClass(self)));
                return;
            }
        }
    }
    if (gOrigRootUpdateFloor) {
        ((void (*)(id, SEL, id))gOrigRootUpdateFloor)(self, _cmd, event);
    }
}

// Guards 16.0 SBSceneHandle.m:0x120 assertion & live _scene wipe when a stale scene destroy
// notification reaches a handle already tracking a newer FBScene (FINDINGS-DRAG-LOOP-0.7.9 P6).
static void bp27_sceneHandleDestroyed(id self, SEL _cmd, id destroyed) {
    id tracked = BP27_GetObjIvar(self, "_scene");
    if (tracked != destroyed) {
        BP27_Anomaly("livewm", @"ignored mismatched _noteSceneDestroyed: (handle=%p tracked=%p destroyed=%p)",
                     self, tracked, destroyed);
        return;
    }
    if (gOrigSceneHandleDestroyed) {
        ((void (*)(id, SEL, id))gOrigSceneHandleDestroyed)(self, _cmd, destroyed);
    }
}

// Smooth drop-shadow fade-in when an icon-zoom crop mask releases (OPEN-DIM-0.7.7 / g2h_maskshadow).
static void bp27_fade_shadow_layers(CALayer *layer, NSUInteger depth) {
    if (!layer || depth > 8) return;
    if (layer.shadowRadius > 3.0 && layer.shadowOpacity > 0.01f) {
        CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"shadowOpacity"];
        anim.fromValue = @(0.0f);
        anim.toValue = @(layer.shadowOpacity);
        anim.duration = 0.28;
        anim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [layer removeAnimationForKey:@"bp27.shadowfade"];
        [layer addAnimation:anim forKey:@"bp27.shadowfade"];
    }
    for (CALayer *sub in layer.sublayers) {
        bp27_fade_shadow_layers(sub, depth + 1);
    }
}

static void bp27_containerSetMaskView(UIView *self, SEL _cmd, UIView *maskView) {
    UIView *oldMask = self.maskView;
    if (gOrigContainerSetMaskView) {
        ((void (*)(id, SEL, id))gOrigContainerSetMaskView)(self, _cmd, maskView);
    } else if (gContainerSuperClass) {
        struct objc_super sup = { self, gContainerSuperClass };
        ((void (*)(struct objc_super *, SEL, id))objc_msgSendSuper)(&sup, _cmd, maskView);
    }
    if (BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("switcher_animations") &&
        oldMask != nil && maskView == nil && self.window != nil && !self.hidden && self.alpha > 0.01) {
        bp27_fade_shadow_layers(self.layer, 0);
    }
}

// Synchronized rounded card mask during single-window icon-zoom open/close (CLOSE-CROP-0.7.6 / g2f_closecrop).
// Eliminates the nested outer-window-aspect rectangle popping behind the narrower icon crossfade overlay.
static void bp27_vcLayoutAppLayout(id self, SEL _cmd, id appLayout, unsigned long long roleMask, void (^completion)(void)) {
    if (gOrigVCLayoutAppLayout) {
        ((void (*)(id, SEL, id, unsigned long long, void (^)(void)))gOrigVCLayoutAppLayout)(self, _cmd, appLayout, roleMask, completion);
    }
    if (!appLayout || !BP27_SwitchEnabled("window_manager") || !BP27_SwitchEnabled("switcher_animations")) return;
    if (BP27_CurrentLiveMode() == BP27WindowingModeOff) return;
    SEL leavesSel = @selector(leafAppLayouts);
    if (![appLayout respondsToSelector:leavesSel]) return;
    NSArray *leaves = ((NSArray *(*)(id, SEL))objc_msgSend)(appLayout, leavesSel);
    if (![leaves isKindOfClass:[NSArray class]] || leaves.count != 1) return;

    SEL contSel = NSSelectorFromString(@"_itemContainerForAppLayoutIfExists:");
    if (![self respondsToSelector:contSel]) return;
    UIView *container = ((id (*)(id, SEL, id))objc_msgSend)(self, contSel, appLayout);
    if (![container isKindOfClass:[UIView class]]) return;

    id root = BP27_GetObjIvar(self, "_rootModifier");
    SEL layoutsSel = @selector(appLayouts);
    SEL fSel = @selector(frameForIndex:);
    SEL fpSel = NSSelectorFromString(@"fullyPresentedFrameForIndex:frame:");
    SEL aSel = NSSelectorFromString(@"anchorPointForIndex:");
    if (!root || ![root respondsToSelector:layoutsSel] || ![root respondsToSelector:fSel] ||
        ![root respondsToSelector:fpSel] || ![root respondsToSelector:aSel]) return;

    NSArray *all = ((NSArray *(*)(id, SEL))objc_msgSend)(root, layoutsSel);
    if (![all isKindOfClass:[NSArray class]]) return;
    NSUInteger idx = [all indexOfObject:appLayout];
    if (idx == NSNotFound) return;

    CGRect frame = ((CGRect (*)(id, SEL, NSUInteger))objc_msgSend)(root, fSel, idx);
    CGRect full = ((CGRect (*)(id, SEL, NSUInteger, CGRect))objc_msgSend)(root, fpSel, idx, frame);
    CGRect cBounds = container.bounds;
    if (!isfinite(frame.size.width) || !isfinite(frame.size.height) ||
        !isfinite(cBounds.size.width) || !isfinite(cBounds.size.height) ||
        cBounds.size.width < 10.0 || cBounds.size.height < 10.0) return;

    BOOL isZoom = (fabs(frame.size.width - full.size.width) > 4.0 ||
                   fabs(frame.size.height - full.size.height) > 4.0);
    CGFloat bw = MIN(frame.size.width, cBounds.size.width);
    CGFloat bh = MIN(frame.size.height, cBounds.size.height);
    BOOL needsCrop = isZoom && (bw < cBounds.size.width - 4.0 || bh < cBounds.size.height - 4.0);
    BOOL hadMask = [objc_getAssociatedObject(container, kBP27ZoomMaskActiveKey) boolValue];

    if (needsCrop) {
        UIView *mask = container.maskView;
        if (!mask) {
            mask = [[UIView alloc] initWithFrame:cBounds];
            mask.backgroundColor = [UIColor blackColor];
            mask.layer.cornerCurve = kCACornerCurveContinuous;
            CGFloat startR = container.layer.presentationLayer ? container.layer.presentationLayer.cornerRadius : 20.0;
            mask.layer.cornerRadius = (startR > 0.0) ? startR : 20.0;
            container.maskView = mask;
        }
        objc_setAssociatedObject(container, kBP27ZoomMaskActiveKey, @YES, OBJC_ASSOCIATION_COPY_NONATOMIC);
        NSUInteger gen = [objc_getAssociatedObject(container, kBP27ZoomMaskGenKey) unsignedIntegerValue] + 1;
        objc_setAssociatedObject(container, kBP27ZoomMaskGenKey, @(gen), OBJC_ASSOCIATION_COPY_NONATOMIC);

        double resp = 0.375, damp = 1.10;
        SEL attrSel = NSSelectorFromString(@"animationAttributesForLayoutElement:");
        if ([root respondsToSelector:attrSel]) {
            id attrs = ((id (*)(id, SEL, id))objc_msgSend)(root, attrSel, appLayout);
            SEL lsSel = NSSelectorFromString(@"layoutSettings");
            id ls = (attrs && [attrs respondsToSelector:lsSel]) ? ((id (*)(id, SEL))objc_msgSend)(attrs, lsSel) : nil;
            if (ls && [ls respondsToSelector:@selector(response)] && [ls respondsToSelector:@selector(dampingRatio)]) {
                double r = ((double (*)(id, SEL))objc_msgSend)(ls, @selector(response));
                double d = ((double (*)(id, SEL))objc_msgSend)(ls, @selector(dampingRatio));
                if (isfinite(r) && r > 0.05 && r < 2.0) resp = r;
                if (isfinite(d) && d > 0.2 && d < 3.0) damp = d;
            }
        }
        CGRect targetBounds = CGRectMake(0.0, 0.0, MAX(1.0, bw), MAX(1.0, bh));
        CGPoint targetCenter = CGPointMake(CGRectGetMidX(cBounds), CGRectGetMidY(cBounds));
        [UIView animateWithDuration:resp delay:0.0 usingSpringWithDamping:damp initialSpringVelocity:0.0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            mask.bounds = targetBounds;
            mask.center = targetCenter;
            mask.layer.cornerRadius = MAX(20.0, MIN(bw, bh) * 0.22);
        } completion:nil];
    } else if (hadMask && container.maskView) {
        UIView *mask = container.maskView;
        objc_setAssociatedObject(container, kBP27ZoomMaskActiveKey, @NO, OBJC_ASSOCIATION_COPY_NONATOMIC);
        NSUInteger gen = [objc_getAssociatedObject(container, kBP27ZoomMaskGenKey) unsignedIntegerValue] + 1;
        objc_setAssociatedObject(container, kBP27ZoomMaskGenKey, @(gen), OBJC_ASSOCIATION_COPY_NONATOMIC);
        __weak UIView *weakContainer = container;
        [UIView animateWithDuration:0.375 delay:0.0 usingSpringWithDamping:1.0 initialSpringVelocity:0.0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            mask.bounds = cBounds;
            mask.center = CGPointMake(CGRectGetMidX(cBounds), CGRectGetMidY(cBounds));
            mask.layer.cornerRadius = 20.0;
        } completion:^(BOOL finished) {
            (void)finished;
            UIView *sc = weakContainer;
            if (!sc) return;
            NSUInteger curGen = [objc_getAssociatedObject(sc, kBP27ZoomMaskGenKey) unsignedIntegerValue];
            if (curGen == gen && ![objc_getAssociatedObject(sc, kBP27ZoomMaskActiveKey) boolValue]) {
                sc.maskView = nil; // triggers bp27_containerSetMaskView smooth shadow fade-in
            }
        }];
    }
}

// Multi-window Zoom stage sync (ZOOM-MULTIWINDOW-0.7.8 / g3c_stagesync):
// Updates the shared interned SBAppLayout map so Zoom on a multi-window stage doesn't
// center first and zoom ~1s later.
static void bp27_medusaHandleAction(id self, SEL _cmd, id affordanceVC, long long actionType, unsigned long long source) {
    double prevUntil = tBP27ZoomSyncUntil;
    void *prevVC = tBP27ZoomSyncSceneVC;
    if (BP27_SwitchEnabled("window_manager") && actionType == 9) {
        tBP27ZoomSyncUntil = CFAbsoluteTimeGetCurrent() + 1.5;
        tBP27ZoomSyncSceneVC = (__bridge void *)self;
    }
    @try {
        if (gOrigMedusaHandleAction) {
            ((void (*)(id, SEL, id, long long, unsigned long long))gOrigMedusaHandleAction)(self, _cmd, affordanceVC, actionType, source);
        }
    } @finally {
        tBP27ZoomSyncUntil = prevUntil;
        tBP27ZoomSyncSceneVC = prevVC;
    }
}

static void bp27_ctxSetReqAttrs(id self, SEL _cmd, id attrs, id entity) {
    if (gOrigCtxSetReqAttrs) {
        ((void (*)(id, SEL, id, id))gOrigCtxSetReqAttrs)(self, _cmd, attrs, entity);
    }
    if (!BP27_SwitchEnabled("window_manager") || !attrs || !entity) return;
    if (CFAbsoluteTimeGetCurrent() > tBP27ZoomSyncUntil || !tBP27ZoomSyncSceneVC) return;
    tBP27ZoomSyncUntil = 0.0;
    id svc = (__bridge id)tBP27ZoomSyncSceneVC;
    tBP27ZoomSyncSceneVC = NULL;
    SEL wsSel = NSSelectorFromString(@"_windowScene");
    SEL scSel = @selector(switcherController);
    SEL lsSel = @selector(layoutState);
    SEL alSel = @selector(appLayout);
    SEL shSel = @selector(sceneHandle);
    SEL diSel = NSSelectorFromString(@"displayItemRepresentation");
    SEL modSel = NSSelectorFromString(@"appLayoutByModifyingLayoutAttributes:forItem:");
    if (![svc respondsToSelector:wsSel] || ![entity respondsToSelector:shSel]) return;
    id ws = ((id (*)(id, SEL))objc_msgSend)(svc, wsSel);
    id sc = (ws && [ws respondsToSelector:scSel]) ? ((id (*)(id, SEL))objc_msgSend)(ws, scSel) : nil;
    id ls = (sc && [sc respondsToSelector:lsSel]) ? ((id (*)(id, SEL))objc_msgSend)(sc, lsSel) : nil;
    id shown = (ls && [ls respondsToSelector:alSel]) ? ((id (*)(id, SEL))objc_msgSend)(ls, alSel) : nil;
    if (!shown || ![shown respondsToSelector:@selector(leafAppLayouts)] || ![shown respondsToSelector:modSel]) return;
    NSArray *leaves = ((NSArray *(*)(id, SEL))objc_msgSend)(shown, @selector(leafAppLayouts));
    if (![leaves isKindOfClass:[NSArray class]] || leaves.count <= 1) return;
    id sh = ((id (*)(id, SEL))objc_msgSend)(entity, shSel);
    id di = (sh && [sh respondsToSelector:diSel]) ? ((id (*)(id, SEL))objc_msgSend)(sh, diSel) : nil;
    if (di) {
        (void)((id (*)(id, SEL, id, id))objc_msgSend)(shown, modSel, attrs, di);
        BP27_DebugLog("livewm", @"synced multi-window Zoom attrs into shown stage layout (%lu windows)", (unsigned long)leaves.count);
    }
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
        SEL sHCenter = NSSelectorFromString(@"_horizontallyCenterModel:");
        if (class_getInstanceMethod(overlapCls, sHCenter)) {
            BP27_ReplaceMethod(overlapCls, sHCenter, (IMP)bp27_horizontallyCenterModel, "v@:@", &gOrigHorizCenterModel);
            BP27_Log("livewm", @"hooked SBChamoisOverlappingController _horizontallyCenterModel: (tiled/Windowed pin fix)");
        }
    }

    Class flexGrid = objc_getClass("_SBDisplayItemFlexibleGrid");
    if (flexGrid) {
        SEL sH = NSSelectorFromString(@"_gridHeightsForSafeHeight:minimumHeight:");
        SEL sW = NSSelectorFromString(@"_gridWidthsForSafeWidth:minimumWidth:");
        if (class_getInstanceMethod(flexGrid, sH)) {
            BP27_ReplaceMethod(flexGrid, sH, (IMP)bp27_flexGridHeights, "@@:dd", &gOrigFlexGridHeights);
        }
        if (class_getInstanceMethod(flexGrid, sW)) {
            BP27_ReplaceMethod(flexGrid, sW, (IMP)bp27_flexGridWidths, "@@:dd", &gOrigFlexGridWidths);
        }
        BP27_Log("livewm", @"hooked _SBDisplayItemFlexibleGrid heights/widths (27.3.1 half/third/quarter tiling)");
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
        SEL sBlur = NSSelectorFromString(@"homeScreenBackdropBlurProgress");
        unsigned int mCount = 0;
        Method *mlist = class_copyMethodList(iconZoom, &mCount);
        BOOL ownBlur = NO;
        if (mlist) {
            for (unsigned int i = 0; i < mCount; i++) {
                if (sel_isEqual(method_getName(mlist[i]), sBlur)) { ownBlur = YES; break; }
            }
            free(mlist);
        }
        if (ownBlur) {
            BP27_ReplaceMethod(iconZoom, sBlur, (IMP)bp27_iconZoomBackdropBlur, "d@:", &gOrigIconZoomBlur);
        } else {
            gIconZoomSuper = class_getSuperclass(iconZoom);
            class_addMethod(iconZoom, sBlur, (IMP)bp27_iconZoomBackdropBlur, "d@:");
        }
        BP27_Log("livewm", @"hooked SBFullScreenToHomeIconZoomSwitcherModifier homeScreenBackdropBlurProgress (Yellow Minimize flash fix)");
    }

    Class winDel = objc_getClass("SBWindowDeleteSwitcherModifier");
    if (winDel) {
        SEL sEnd = @selector(transitionDidEnd);
        unsigned int mCount = 0;
        Method *mlist = class_copyMethodList(winDel, &mCount);
        BOOL ownImpl = NO;
        if (mlist) {
            for (unsigned int i = 0; i < mCount; i++) {
                if (sel_isEqual(method_getName(mlist[i]), sEnd)) { ownImpl = YES; break; }
            }
            free(mlist);
        }
        if (ownImpl) {
            BP27_ReplaceMethod(winDel, sEnd, (IMP)bp27_windowDeleteTransitionDidEnd, "@@:", &gOrigWindowDeleteDidEnd);
        } else {
            gWindowDeleteSuperClass = class_getSuperclass(winDel);
            class_addMethod(winDel, sEnd, (IMP)bp27_windowDeleteTransitionDidEnd, "@@:");
        }
        BP27_Log("livewm", @"hooked SBWindowDeleteSwitcherModifier transitionDidEnd (close+reopen blur leak fix)");
    }

    Class icCls = objc_getClass("SBFluidSwitcherItemContainer");
    if (icCls) {
        SEL sReuse = @selector(prepareForReuse);
        if (class_getInstanceMethod(icCls, sReuse)) {
            BP27_ReplaceMethod(icCls, sReuse, (IMP)bp27_containerPrepareForReuse, "v@:", &gOrigContainerPrepareReuse);
            BP27_Log("livewm", @"hooked SBFluidSwitcherItemContainer prepareForReuse (stale gaussianBlur/mask cleanup)");
        }
        SEL sMask = @selector(setMaskView:);
        unsigned int mCount = 0;
        Method *mlist = class_copyMethodList(icCls, &mCount);
        BOOL ownMask = NO;
        if (mlist) {
            for (unsigned int i = 0; i < mCount; i++) {
                if (sel_isEqual(method_getName(mlist[i]), sMask)) { ownMask = YES; break; }
            }
            free(mlist);
        }
        if (ownMask) {
            BP27_ReplaceMethod(icCls, sMask, (IMP)bp27_containerSetMaskView, "v@:@", &gOrigContainerSetMaskView);
        } else {
            gContainerSuperClass = class_getSuperclass(icCls);
            class_addMethod(icCls, sMask, (IMP)bp27_containerSetMaskView, "v@:@");
        }
        BP27_Log("livewm", @"hooked SBFluidSwitcherItemContainer setMaskView: (smooth open shadow fade-in)");
    }

    if (swMod) {
        SEL sHE = NSSelectorFromString(@"_handleEvent:");
        if (class_getInstanceMethod(swMod, sHE)) {
            BP27_ReplaceMethod(swMod, sHE, (IMP)bp27_swModHandleEvent, "@@:@", &gOrigSwModHandleEvent);
            BP27_Log("livewm", @"hooked SBSwitcherModifier _handleEvent: (type > 35 over-release crash fix)");
        }
    }

    Class rootMod = objc_getClass("SBFluidSwitcherRootSwitcherModifier");
    if (rootMod) {
        SEL sUF = NSSelectorFromString(@"_updateFloorModifierWithTransitionEvent:");
        if (class_getInstanceMethod(rootMod, sUF)) {
            BP27_ReplaceMethod(rootMod, sUF, (IMP)bp27_rootUpdateFloor, "v@:@", &gOrigRootUpdateFloor);
            BP27_Log("livewm", @"hooked SBFluidSwitcherRootSwitcherModifier _updateFloorModifierWithTransitionEvent: (nil-floor guard)");
        }
    }

    Class shCls = objc_getClass("SBSceneHandle");
    if (shCls) {
        SEL sND = NSSelectorFromString(@"_noteSceneDestroyed:");
        if (class_getInstanceMethod(shCls, sND)) {
            BP27_ReplaceMethod(shCls, sND, (IMP)bp27_sceneHandleDestroyed, "v@:@", &gOrigSceneHandleDestroyed);
            BP27_Log("livewm", @"hooked SBSceneHandle _noteSceneDestroyed: (mismatched destroy wipe guard)");
        }
    }

    if (fsvc) {
        SEL sLay = NSSelectorFromString(@"_layoutAppLayout:roleMask:completion:");
        if (class_getInstanceMethod(fsvc, sLay)) {
            BP27_ReplaceMethod(fsvc, sLay, (IMP)bp27_vcLayoutAppLayout, "v@:@Q@?", &gOrigVCLayoutAppLayout);
            BP27_Log("livewm", @"hooked SBFluidSwitcherViewController _layoutAppLayout:roleMask:completion: (icon-zoom close crop)");
        }
    }

    Class medVC = objc_getClass("SBMedusaDecoratedDeviceApplicationSceneViewController");
    if (medVC) {
        SEL sHA = NSSelectorFromString(@"_topAffordanceViewController:handleActionType:transitionSource:");
        if (class_getInstanceMethod(medVC, sHA)) {
            BP27_ReplaceMethod(medVC, sHA, (IMP)bp27_medusaHandleAction, "v@:@qQ", &gOrigMedusaHandleAction);
        }
    }
    Class ctxCls = objc_getClass("SBWorkspaceApplicationSceneTransitionContext");
    if (ctxCls) {
        SEL sRA = NSSelectorFromString(@"setRequestedLayoutAttributes:forEntity:");
        if (class_getInstanceMethod(ctxCls, sRA)) {
            BP27_ReplaceMethod(ctxCls, sRA, (IMP)bp27_ctxSetReqAttrs, "v@:@@", &gOrigCtxSetReqAttrs);
            BP27_Log("livewm", @"hooked Zoom multi-window stage sync (g3c_stagesync)");
        }
    }

    Class hgMod = objc_getClass("SBHomeGestureSwitcherModifier");
    if (hgMod) {
        SEL sLS = NSSelectorFromString(@"_layoutSettingsForAppLayout:layoutSettings:");
        if (class_getInstanceMethod(hgMod, sLS)) {
            BP27_ReplaceMethod(hgMod, sLS, (IMP)bp27_homeGestureLayoutSettings, "@@:@@", &gOrigHomeGestureLayoutSettings);
            BP27_Log("livewm", @"hooked SBHomeGestureSwitcherModifier _layoutSettingsForAppLayout: (smooth close tracking hand-off)");
        }
    }

    Class h2g = objc_getClass("SBHomeToGridSwitcherModifier");
    if (h2g) {
        SEL sOp = NSSelectorFromString(@"opacityForLayoutRole:inAppLayout:atIndex:");
        if (class_getInstanceMethod(h2g, sOp)) {
            BP27_ReplaceMethod(h2g, sOp, (IMP)bp27_homeToGridOpacity, "d@:q@Q", &gOrigHomeToGridOpacity);
            BP27_Log("livewm", @"hooked SBHomeToGridSwitcherModifier opacityForLayoutRole: (dismiss card flash fix)");
        }
        SEL sBlur = NSSelectorFromString(@"homeScreenBackdropBlurProgress");
        unsigned int mCount = 0;
        Method *mlist = class_copyMethodList(h2g, &mCount);
        BOOL ownBlur = NO;
        if (mlist) {
            for (unsigned int i = 0; i < mCount; i++) {
                if (sel_isEqual(method_getName(mlist[i]), sBlur)) { ownBlur = YES; break; }
            }
            free(mlist);
        }
        if (ownBlur) {
            BP27_ReplaceMethod(h2g, sBlur, (IMP)bp27_homeToGridBackdropBlur, "d@:", &gOrigHomeToGridBlur);
        } else {
            gHomeToGridSuper = class_getSuperclass(h2g);
            class_addMethod(h2g, sBlur, (IMP)bp27_homeToGridBackdropBlur, "d@:");
        }
        BP27_Log("livewm", @"hooked SBHomeToGridSwitcherModifier homeScreenBackdropBlurProgress (1-frame Home flash fix)");
    }

    Class ceRoot = objc_getClass("SBContinuousExposeRootSwitcherModifier");
    if (ceRoot) {
        SEL sTM = NSSelectorFromString(@"transitionModifierForMainTransitionEvent:");
        if (class_getInstanceMethod(ceRoot, sTM)) {
            BP27_ReplaceMethod(ceRoot, sTM, (IMP)bp27_ceRootTransitionModifier, "@@:@", &gOrigCERootTransMod);
            BP27_Log("livewm", @"hooked SBContinuousExposeRootSwitcherModifier transitionModifierForMainTransitionEvent: (animated 2->1 / 1->2 dismiss fix)");
        }
    }

    Class ceSw = objc_getClass("SBAppSwitcherContinuousExposeSwitcherModifier");
    if (ceSw) {
        SEL sTap = NSSelectorFromString(@"handleTapOutsideToDismissEvent:");
        unsigned int mCount = 0;
        Method *mlist = class_copyMethodList(ceSw, &mCount);
        BOOL ownTap = NO;
        if (mlist) {
            for (unsigned int i = 0; i < mCount; i++) {
                if (sel_isEqual(method_getName(mlist[i]), sTap)) { ownTap = YES; break; }
            }
            free(mlist);
        }
        if (ownTap) {
            BP27_ReplaceMethod(ceSw, sTap, (IMP)bp27_ceTapOutsideToDismiss, "@@:@", &gOrigCETapOutside);
        } else {
            gCETapOutsideSuper = class_getSuperclass(ceSw);
            class_addMethod(ceSw, sTap, (IMP)bp27_ceTapOutsideToDismiss, "@@:@");
        }
        BP27_Log("livewm", @"hooked SBAppSwitcherContinuousExposeSwitcherModifier handleTapOutsideToDismissEvent: (tap-empty animated dismiss)");
        SEL sDist = NSSelectorFromString(@"distanceToLeadingEdgeOfLeadingCardFromTrailingEdgeOfScreenWithVisibleIndexToStartSearch:");
        if (class_getInstanceMethod(ceSw, sDist)) {
            BP27_ReplaceMethod(ceSw, sDist, (IMP)bp27_ceDistanceToLeadingEdge, "d@:Q", &gOrigCEDistLead);
            BP27_Log("livewm", @"hooked SBAppSwitcherContinuousExposeSwitcherModifier distanceToLeadingEdge... (smooth off-screen slide-out)");
        }
    }

    int tok = 0;
    notify_register_dispatch("com.infernowolf19.backport27.windowing_mode_changed", &tok, dispatch_get_main_queue(), ^(int token) {
        (void)token;
        bp27_poke_switcher_defaults();
    });
}
