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
#include <dlfcn.h>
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
static IMP gOrigFSVCPrefersStripHidden;
static IMP gOrigModelForPreferred;
static IMP gOrigChamoisEverEnabled;
static IMP gOrigModelByModifyingBlock;
static __thread const void *tLastTiledModel;
static __thread double tSkipModifyUntil;
static IMP gOrigSetupLiveOverlay;
static IMP gOrigSnapSceneEntity;
static IMP gOrigTransWillBegin;
static IMP gOrigTransDidEnd;
static IMP gOrigHandleTimer;
static IMP gOrigIconZoomAnchor;
static IMP gOrigIconZoomBlur;
static IMP gOrigIconZoomOpacity;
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
static __thread BOOL tBP27ZoomForceUnzoom;
static NSMutableDictionary<NSString *, NSValue *> *gSavedFloatingNormRects;
static NSHashTable *gLiveEmptyTransitions;
static id gLastEmptyDismissEvent;

// Reads the authoritative live mode written by BP27Settings.m / BP27SystemUI.m (0=Off, 1=Windowed, 2=StageManager).
extern BOOL BP27_ActiveSceneWantsStatusBarHidden(void);
extern void BP27_RegisterLiveUIStatusBar(UIView *sb);
static const void *kBP27RestoredPartsKey = &kBP27RestoredPartsKey;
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

static BOOL bp27_fsvcPrefersStripHidden(id self, SEL _cmd) {
    if (BP27_SwitchEnabled("window_manager")) {
        BP27WindowingMode mode = BP27_CurrentLiveMode();
        if (mode == BP27WindowingModeWindowed) return YES;
        if (mode == BP27WindowingModeStageManager) {
            return CFPreferencesGetAppBooleanValue(CFSTR("SBChamoisHideStrips"), CFSTR("com.apple.springboard"), NULL);
        }
    }
    return gOrigFSVCPrefersStripHidden
        ? ((BOOL (*)(id, SEL))gOrigFSVCPrefersStripHidden)(self, _cmd)
        : NO;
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

// Stabilizes transient 2–6ms SBFloatingDock icon-swap height spikes (e.g. 104pt -> 112pt -> 104pt
// seen in dockdiag on app launch) so layoutAttributes/maximumWindowHeightWithDock/FBScene never
// oscillate by 8pt and leave an 8.0pt pure-black bottom sliver in Books/YouTube/Reminders/Safari.
// A genuinely taller Dock (still taller after 250ms) is adopted cleanly with no hardcoded height.
static double bp27_stabilized_dock_height(double incomingDockH, BOOL isEmbedded) {
    if (!isEmbedded || !isfinite(incomingDockH) || incomingDockH <= 1.0) return incomingDockH;
    static double sStableDockH;
    static double sPendingDockH;
    static CFAbsoluteTime sPendingSince;
    static CFAbsoluteTime sLastPendingSeen;
    if (sStableDockH <= 1.0) {
        sStableDockH = incomingDockH;
        sPendingDockH = 0.0;
        return incomingDockH;
    }
    if (incomingDockH <= sStableDockH + 0.5) {
        // Equal or shorter: accept immediately (if shorter by >2pt, adopt as new steady baseline).
        if (incomingDockH < sStableDockH - 2.0) sStableDockH = incomingDockH;
        sPendingDockH = 0.0;
        sLastPendingSeen = 0.0;
        return sStableDockH;
    }
    double delta = incomingDockH - sStableDockH;
    if (delta > 24.0) {
        // Large deliberate change (not an 8pt icon-swap bounce): accept immediately.
        sStableDockH = incomingDockH;
        sPendingDockH = 0.0;
        sLastPendingSeen = 0.0;
        return incomingDockH;
    }
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (fabs(incomingDockH - sPendingDockH) > 0.5 || (sLastPendingSeen > 0.0 && (now - sLastPendingSeen) > 0.15)) {
        sPendingDockH = incomingDockH;
        sPendingSince = now;
        sLastPendingSeen = now;
        BP27_DebugLog("dockdiag", @"suppressed transient dockH spike %.1f -> %.1f (holding %.1f)",
                      sStableDockH, incomingDockH, sStableDockH);
        return sStableDockH;
    }
    sLastPendingSeen = now;
    if (now - sPendingSince >= 0.25) {
        BP27_DebugLog("dockdiag", @"adopted sustained dockH %.1f -> %.1f after %.0fms",
                      sStableDockH, incomingDockH, (now - sPendingSince) * 1000.0);
        sStableDockH = incomingDockH;
        sPendingDockH = 0.0;
        sLastPendingSeen = 0.0;
        return incomingDockH;
    }
    return sStableDockH;
}

static id bp27_layoutAttrsForContainerBounds(id self, SEL _cmd,
                                            CGRect bounds, CGRect nativePixelBounds,
                                            long long orientation, double dockHeight,
                                            double statusBarHeight, BOOL requiresFullScreen,
                                            BOOL prefersStripHidden, BOOL prefersDockHidden,
                                            BOOL isEmbeddedDisplay) {
    BP27WindowingMode mode = BP27_CurrentLiveMode();
    if (BP27_SwitchEnabled("window_manager")) {
        if (mode != BP27WindowingModeOff) {
            dockHeight = bp27_stabilized_dock_height(dockHeight, isEmbeddedDisplay);
        }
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
                double maxH = [attrs respondsToSelector:@selector(maximumWindowHeightWithDock)]
                    ? ((double (*)(id, SEL))objc_msgSend)(attrs, @selector(maximumWindowHeightWithDock)) : -1.0;
                static NSString *sLastDefSig;
                NSString *defSig = [NSString stringWithFormat:@"%ld|%.0fx%.0f|%d|%d|%.0fx%.0f|%.1f|%.1f",
                                    (long)mode, bounds.size.width, bounds.size.height,
                                    prefersStripHidden ? 1 : 0, prefersDockHidden ? 1 : 0,
                                    target.width, target.height, dockHeight, statusBarHeight];
                if (![defSig isEqualToString:sLastDefSig]) {
                    sLastDefSig = defSig;
                    BP27_Log("livewm", @"defaultWindowSize %.0fx%.0f -> %.0fx%.0f (mode=%ld bounds=%.0fx%.0f hs=%d hd=%d dockH=%.1f sbH=%.1f maxH=%.1f)",
                             cur.width, cur.height, target.width, target.height,
                             (long)mode, bounds.size.width, bounds.size.height,
                             prefersStripHidden ? 1 : 0, prefersDockHidden ? 1 : 0,
                             dockHeight, statusBarHeight, maxH);
                }
            }
        }
    }
    return attrs;
}

// Cached stage-area bridge: avoids allocating BP27WindowingConfig + calling lifted 16 KB stack code
// 120x/sec during scroll/drag when geometry has not changed (fixes Windowed Apps switcher lag).
static BOOL bp27_class_has_own_sel(Class cls, SEL sel) {
    unsigned int mCount = 0;
    Method *mlist = class_copyMethodList(cls, &mCount);
    BOOL own = NO;
    if (mlist) {
        for (unsigned int i = 0; i < mCount; i++) {
            if (sel_isEqual(method_getName(mlist[i]), sel)) { own = YES; break; }
        }
        free(mlist);
    }
    return own;
}

static double gCE2HDir0ActiveUntil;
static double gCE2HBlurFadeActiveUntil;
static NSUInteger gCE2HBlurTypeGen;
static NSUInteger gCE2HBlurHoldGen;
static IMP gOrigCoordSetHSBlur;
static IMP gOrigCoordSetHSBlurType;
static IMP gOrigDragAnchorPoint;
static IMP gOrigDragFrame;
static IMP gOrigFSHiddenSBParts;
static IMP gOrigSBValidParts;
static IMP gOrigUISBSetEnabledParts;
static int gSBFixLogs;
static __thread BOOL tInDragFrame;
static int gDragFixLogs;
static int gSBEmptyPartLogs;

static BOOL bp27_global_sb_is_faded_out(void) {
    Class mgrCls = objc_getClass("SBWindowSceneStatusBarManager");
    SEL sharedSel = NSSelectorFromString(@"windowSceneStatusBarManagerForEmbeddedDisplay");
    id mgr = (mgrCls && [mgrCls respondsToSelector:sharedSel]) ? ((id (*)(id, SEL))objc_msgSend)(mgrCls, sharedSel) : nil;
    UIWindow *gWin = (mgr && [mgr respondsToSelector:@selector(statusBarWindow)]) ? ((id (*)(id, SEL))objc_msgSend)(mgr, @selector(statusBarWindow)) : nil;
    if (!gWin) return YES;
    if (gWin.hidden || gWin.alpha < 0.05) return YES;
    for (UIView *sub in gWin.subviews) {
        if ([NSStringFromClass(sub.class) containsString:@"UIStatusBar"]) {
            if (!sub.hidden && sub.alpha >= 0.05) return NO;
        }
    }
    return YES;
}

static void bp27_apply_parts_policy(UIView *sb, NSArray *incomingParts, BOOL useIncoming) {
    if (!sb || !gOrigUISBSetEnabledParts) return;
    if (!BP27_SwitchEnabled("window_manager") || !BP27_SwitchEnabled("top_affordance") ||
        BP27_CurrentLiveMode() == BP27WindowingModeOff) {
        if (useIncoming) ((void (*)(id, SEL, id))gOrigUISBSetEnabledParts)(sb, @selector(setEnabledPartIdentifiers:), incomingParts);
        return;
    }
    if (!sb.window || ![NSStringFromClass(sb.window.class) isEqualToString:@"SBMainSwitcherWindow"] ||
        sb.bounds.size.width < 200.0 || sb.bounds.size.height > 40.0) {
        if (useIncoming) ((void (*)(id, SEL, id))gOrigUISBSetEnabledParts)(sb, @selector(setEnabledPartIdentifiers:), incomingParts);
        return;
    }
    CGRect inWin = [sb convertRect:sb.bounds toView:sb.window];
    BOOL isFullWidthTop = (inWin.origin.y <= 4.0 && inWin.size.width >= sb.window.bounds.size.width - 10.0);
    BOOL wantRestoreNil = isFullWidthTop && bp27_global_sb_is_faded_out() && !BP27_ActiveSceneWantsStatusBarHidden();
    BOOL didRestore = [objc_getAssociatedObject(sb, kBP27RestoredPartsKey) boolValue];

    if (useIncoming) {
        NSArray *eff = incomingParts;
        if (incomingParts != nil && [incomingParts isKindOfClass:[NSArray class]] && incomingParts.count == 0) {
            if (wantRestoreNil) {
                eff = nil;
                objc_setAssociatedObject(sb, kBP27RestoredPartsKey, @YES, OBJC_ASSOCIATION_COPY_NONATOMIC);
                if (gSBFixLogs < 8) {
                    gSBFixLogs++;
                    BP27_Log("sbfix", @"restored empty enabledPartIdentifiers -> nil on full-width scene _UIStatusBar (%.0fx%.0f)",
                             inWin.size.width, inWin.size.height);
                }
            } else {
                objc_setAssociatedObject(sb, kBP27RestoredPartsKey, @NO, OBJC_ASSOCIATION_COPY_NONATOMIC);
            }
        } else if (incomingParts == nil && !isFullWidthTop && didRestore) {
            eff = @[];
            objc_setAssociatedObject(sb, kBP27RestoredPartsKey, @NO, OBJC_ASSOCIATION_COPY_NONATOMIC);
        } else if (didRestore) {
            objc_setAssociatedObject(sb, kBP27RestoredPartsKey, @NO, OBJC_ASSOCIATION_COPY_NONATOMIC);
        }
        ((void (*)(id, SEL, id))gOrigUISBSetEnabledParts)(sb, @selector(setEnabledPartIdentifiers:), eff);
        return;
    }

    // Reconcile pass triggered on layout / resize / mode / foreground transitions:
    SEL epSel = @selector(enabledPartIdentifiers);
    if (![sb respondsToSelector:epSel]) return;
    NSArray *cur = ((id (*)(id, SEL))objc_msgSend)(sb, epSel);
    if (wantRestoreNil && cur != nil && [cur isKindOfClass:[NSArray class]] && cur.count == 0) {
        objc_setAssociatedObject(sb, kBP27RestoredPartsKey, @YES, OBJC_ASSOCIATION_COPY_NONATOMIC);
        ((void (*)(id, SEL, id))gOrigUISBSetEnabledParts)(sb, @selector(setEnabledPartIdentifiers:), nil);
        BP27_DebugLog("sbfix", @"reconciled full-width scene _UIStatusBar @[] -> nil (%.0fx%.0f)",
                      inWin.size.width, inWin.size.height);
    } else if (!isFullWidthTop && didRestore && cur == nil) {
        objc_setAssociatedObject(sb, kBP27RestoredPartsKey, @NO, OBJC_ASSOCIATION_COPY_NONATOMIC);
        ((void (*)(id, SEL, id))gOrigUISBSetEnabledParts)(sb, @selector(setEnabledPartIdentifiers:), @[]);
        BP27_DebugLog("sbfix", @"reconciled floating scene _UIStatusBar nil -> @[] (%.0fx%.0f)",
                      inWin.size.width, inWin.size.height);
    }
}

void BP27_ReconcileSceneStatusBar(UIView *sb) {
    bp27_apply_parts_policy(sb, nil, NO);
}

// Fixes stock 16.0 blank status bar on full-screen Settings (p22_stock_set_fs.png, p32/p34_set_fs.png)
// AND prevents leaking restored parts onto a floating window when it shrinks (p39_clk_lthird.png).
static void bp27_uisb_setEnabledParts(UIView *self, SEL _cmd, NSArray *parts) {
    (void)_cmd;
    BP27_RegisterLiveUIStatusBar(self);
    bp27_apply_parts_policy(self, parts, YES);
}

static void bp27_coord_setHSBlur(id self, SEL _cmd, id cc, double prog, long long mode, id comp) {
    if (BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("switcher_animations")) {
        double now = CACurrentMediaTime();
        if (prog <= 0.01 && mode == 3 && now <= gCE2HDir0ActiveUntil) {
            // Defer blurType=1 during the animated blur-out while letting setBlur(0.0, mode=3)
            // run immediately on the pre-warmed live backdrop (type=3); holding it for 36ms
            // introduced a mid-fade re-blur dip at p46_sm_ce2h #049..#054.
            gCE2HBlurFadeActiveUntil = now + 0.48;
            gCE2HBlurHoldGen++;
        } else if (prog <= 0.01 && mode == 1 && now < gCE2HBlurFadeActiveUntil) {
            if (comp) ((void (^)(BOOL, BOOL))comp)(YES, NO);
            return;
        } else if (prog > 0.01) {
            gCE2HBlurTypeGen++;
            gCE2HBlurHoldGen++;
            gCE2HBlurFadeActiveUntil = 0.0;
        }
    }
    if (gOrigCoordSetHSBlur) ((void (*)(id, SEL, id, double, long long, id))gOrigCoordSetHSBlur)(self, _cmd, cc, prog, mode, comp);
}

// Fixes CE2H dir==0 sharp Home flash (#046) + 96.8ms CABackdropLayer rebuild stall:
// 16.0's _SBHomeScreenFloorSwitcherModifier returns homeScreenBackdropBlurType=1 (None),
// which tears down the blurType=2 backdrop layer immediately after setBlur(0, mode=3).
// Defer applying type=1 until the 0.48s animated blur-out finishes (canceled on re-blur or other type).
static void bp27_coord_setHSBlurType(id self, SEL _cmd, id cc, long long type) {
    if (type != 1) {
        gCE2HBlurTypeGen++;
        if (gOrigCoordSetHSBlurType) ((void (*)(id, SEL, id, long long))gOrigCoordSetHSBlurType)(self, _cmd, cc, type);
        return;
    }
    double now = CACurrentMediaTime();
    if (BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("switcher_animations") &&
        now < gCE2HBlurFadeActiveUntil && self && cc && gOrigCoordSetHSBlurType) {
        double delay = MAX(0.05, gCE2HBlurFadeActiveUntil - now);
        NSUInteger gen = ++gCE2HBlurTypeGen;
        __weak id weakSelf = self;
        __weak id weakCC = cc;
        static int sDeferLogs;
        if (sDeferLogs < 8) {
            sDeferLogs++;
            BP27_DebugLog("ce2h", @"deferred HSBlurType=1 by %.0fms during CE2H blur-out fade", delay * 1000.0);
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            id strongSelf = weakSelf;
            id strongCC = weakCC;
            if (gen == gCE2HBlurTypeGen && strongSelf && strongCC && gOrigCoordSetHSBlurType) {
                gCE2HBlurFadeActiveUntil = 0.0;
                ((void (*)(id, SEL, id, long long))gOrigCoordSetHSBlurType)(strongSelf, _cmd, strongCC, 1LL);
            }
        });
        return;
    }
    gCE2HBlurTypeGen++;
    if (gOrigCoordSetHSBlurType) ((void (*)(id, SEL, id, long long))gOrigCoordSetHSBlurType)(self, _cmd, cc, type);
}

static BOOL bp27_drag_is_selected_index(id self, NSUInteger index) {
    id selectedItem = BP27_GetObjIvar(self, "_selectedDisplayItem");
    if (!selectedItem || ![self respondsToSelector:@selector(appLayouts)]) return NO;
    NSArray *layouts = ((NSArray *(*)(id, SEL))objc_msgSend)(self, @selector(appLayouts));
    if (![layouts isKindOfClass:[NSArray class]] || index >= layouts.count) return NO;
    id al = layouts[index];
    SEL containsSel = NSSelectorFromString(@"containsItem:");
    return al && [al respondsToSelector:containsSel] &&
           ((BOOL (*)(id, SEL, id))objc_msgSend)(al, containsSel, selectedItem);
}

static double bp27_drag_scale_for_index(id self, NSUInteger index) {
    SEL sSel = @selector(scaleForIndex:);
    if (![self respondsToSelector:sSel]) return 1.0;
    tInDragFrame = YES;
    double scale = ((double (*)(id, SEL, NSUInteger))objc_msgSend)(self, sSel, index);
    tInDragFrame = NO;
    return isfinite(scale) ? scale : 1.0;
}

static BOOL bp27_drag_is_stage_item(id self, NSUInteger index) {
    if (!bp27_drag_is_selected_index(self, index)) return NO;
    // Leave Recent Apps strip drag-in tiles (scale ~0.14) on native 16.0 anchor/perspective math
    // so dragging out of the strip doesn't flash an oversized upright card (p41_3win_dragin #052).
    double scale = bp27_drag_scale_for_index(self, index);
    return scale >= 0.30;
}

// Fixes 1-2 frame upward jump on window drag release (p20 #087, p21_ab #093, p33 #095..#096).
// 1:1 port of 27.3.1 SBFlexibleWindowingWindowDragSwitcherModifier _draggingItemScreenCenterForSize:scale: (0x22aaf80e4):
// keep anchorPoint at (0.5, 0.5) and bake the grab-offset into frameForIndex: so resetting
// anchorPoint at drag handoff can never teleport the window center to the finger endpoint.
static BOOL bp27_idx_in_bounds(id self, NSUInteger index, const char *who);

static CGPoint bp27_drag_anchorPointForIndex(id self, SEL _cmd, NSUInteger index) {
    if (!bp27_idx_in_bounds(self, index, "ceDrag.anchorPoint")) return CGPointMake(0.5, 0.5);
    CGPoint orig = gOrigDragAnchorPoint
        ? ((CGPoint (*)(id, SEL, NSUInteger))gOrigDragAnchorPoint)(self, _cmd, index)
        : CGPointMake(0.5, 0.5);
    if (!tInDragFrame && BP27_SwitchEnabled("window_manager") && BP27_CurrentLiveMode() != BP27WindowingModeOff &&
        bp27_drag_is_stage_item(self, index)) {
        return CGPointMake(0.5, 0.5);
    }
    return orig;
}

static CGRect bp27_drag_frameForIndex(id self, SEL _cmd, NSUInteger index) {
    if (!bp27_idx_in_bounds(self, index, "ceDrag.frame")) return CGRectZero;
    CGRect orig = gOrigDragFrame
        ? ((CGRect (*)(id, SEL, NSUInteger))gOrigDragFrame)(self, _cmd, index)
        : CGRectZero;
    if (tInDragFrame || !BP27_SwitchEnabled("window_manager") || BP27_CurrentLiveMode() == BP27WindowingModeOff ||
        !gOrigDragAnchorPoint || !bp27_drag_is_stage_item(self, index)) {
        return orig;
    }
    CGPoint origAnchor = ((CGPoint (*)(id, SEL, NSUInteger))gOrigDragAnchorPoint)(self, @selector(anchorPointForIndex:), index);
    if (!isfinite(origAnchor.x) || !isfinite(origAnchor.y) ||
        origAnchor.x < 0.0 || origAnchor.x > 1.0 || origAnchor.y < 0.0 || origAnchor.y > 1.0) {
        return orig;
    }
    if (fabs(origAnchor.x - 0.5) <= 1e-4 && fabs(origAnchor.y - 0.5) <= 1e-4) {
        return orig;
    }
    double scale = bp27_drag_scale_for_index(self, index);
    if (!isfinite(scale) || scale < 0.1 || scale > 2.0) scale = 1.0;
    CGRect shifted = orig;
    shifted.origin.x += orig.size.width * (0.5 - origAnchor.x) * scale;
    shifted.origin.y += orig.size.height * (0.5 - origAnchor.y) * scale;
    if (gDragFixLogs < 8) {
        gDragFixLogs++;
        BP27_DebugLog("dragfix", @"anchor=(%.2f,%.2f) sc=%.2f orig=(%.0f,%.0f %.0fx%.0f) -> (%.0f,%.0f %.0fx%.0f)",
                      origAnchor.x, origAnchor.y, scale,
                      orig.origin.x, orig.origin.y, orig.size.width, orig.size.height,
                      shifted.origin.x, shifted.origin.y, shifted.size.width, shifted.size.height);
    }
    return shifted;
}

typedef struct { double a, b, c, d; } BP27CornerRadii;
typedef struct { double a, b; } BP27WallpaperGradAttrs;

static IMP gOrigFSCEAnchorPoint;
static IMP gOrigFSCEFrame;
static IMP gOrigFSCEScale;
static IMP gOrigFSCECornerRadii;
static IMP gOrigFSCEWallpaperGrad;
static IMP gOrigFSCEWallpaperDim;
static IMP gOrigFSCETitleIconOpacity;
static IMP gOrigCECrossblurAnchorPoint;
static IMP gOrigCECrossblurFrame;
static IMP gOrigCECrossblurScale;
static IMP gOrigCECrossblurCornerRadii;
static IMP gOrigCECrossblurTitleIconOpacity;
static int gOOBGuardLogs;

static BOOL bp27_idx_in_bounds(id self, NSUInteger index, const char *who) {
    if ([self respondsToSelector:@selector(appLayouts)]) {
        NSArray *layouts = ((NSArray *(*)(id, SEL))objc_msgSend)(self, @selector(appLayouts));
        if (![layouts isKindOfClass:[NSArray class]] || index >= layouts.count) {
            if (gOOBGuardLogs < 8) {
                gOOBGuardLogs++;
                BP27_DebugLog("livewm", @"guarded OOB %s index=%lu count=%lu",
                              who, (unsigned long)index,
                              [layouts isKindOfClass:[NSArray class]] ? (unsigned long)layouts.count : 0UL);
            }
            return NO;
        }
    }
    return YES;
}

// Fixes 16.0 SIGABRT crash family (SpringBoard-2026-12-30-120404.ips / 121609.ips):
// SBContinuousExposeCrossblurModifier forwards an out-of-bounds / NSNotFound index
// (from _indexOfFromAppLayout during concurrent tile + app-launch transitions) into
// SBFullScreenContinuousExposeSwitcherModifier, and all 12 methods across both classes
// call [self.appLayouts objectAtIndex:index] with zero bounds checking.
static CGPoint bp27_fsCE_anchorPointForIndex(id self, SEL _cmd, NSUInteger index) {
    if (!bp27_idx_in_bounds(self, index, "fsCE.anchorPoint")) return CGPointMake(0.5, 0.5);
    return gOrigFSCEAnchorPoint
        ? ((CGPoint (*)(id, SEL, NSUInteger))gOrigFSCEAnchorPoint)(self, _cmd, index)
        : CGPointMake(0.5, 0.5);
}

static CGRect bp27_fsCE_frameForIndex(id self, SEL _cmd, NSUInteger index) {
    if (!bp27_idx_in_bounds(self, index, "fsCE.frame")) return CGRectZero;
    return gOrigFSCEFrame
        ? ((CGRect (*)(id, SEL, NSUInteger))gOrigFSCEFrame)(self, _cmd, index)
        : CGRectZero;
}

static double bp27_fsCE_scaleForIndex(id self, SEL _cmd, NSUInteger index) {
    if (!bp27_idx_in_bounds(self, index, "fsCE.scale")) return 1.0;
    return gOrigFSCEScale
        ? ((double (*)(id, SEL, NSUInteger))gOrigFSCEScale)(self, _cmd, index)
        : 1.0;
}

static BP27CornerRadii bp27_fsCE_cornerRadiiForIndex(id self, SEL _cmd, NSUInteger index) {
    BP27CornerRadii z = {0.0, 0.0, 0.0, 0.0};
    if (!bp27_idx_in_bounds(self, index, "fsCE.cornerRadii")) return z;
    return gOrigFSCECornerRadii
        ? ((BP27CornerRadii (*)(id, SEL, NSUInteger))gOrigFSCECornerRadii)(self, _cmd, index)
        : z;
}

static BP27WallpaperGradAttrs bp27_fsCE_wallpaperGradForIndex(id self, SEL _cmd, NSUInteger index) {
    BP27WallpaperGradAttrs z = {0.0, 0.0};
    if (!bp27_idx_in_bounds(self, index, "fsCE.wallpaperGrad")) return z;
    return gOrigFSCEWallpaperGrad
        ? ((BP27WallpaperGradAttrs (*)(id, SEL, NSUInteger))gOrigFSCEWallpaperGrad)(self, _cmd, index)
        : z;
}

static double bp27_fsCE_wallpaperDimForIndex(id self, SEL _cmd, NSUInteger index) {
    if (!bp27_idx_in_bounds(self, index, "fsCE.wallpaperDim")) return 0.0;
    return gOrigFSCEWallpaperDim
        ? ((double (*)(id, SEL, NSUInteger))gOrigFSCEWallpaperDim)(self, _cmd, index)
        : 0.0;
}

static double bp27_fsCE_titleIconOpacityForIndex(id self, SEL _cmd, NSUInteger index) {
    if (!bp27_idx_in_bounds(self, index, "fsCE.titleIconOpacity")) return 0.0;
    return gOrigFSCETitleIconOpacity
        ? ((double (*)(id, SEL, NSUInteger))gOrigFSCETitleIconOpacity)(self, _cmd, index)
        : 0.0;
}

static CGPoint bp27_ceCrossblur_anchorPointForIndex(id self, SEL _cmd, NSUInteger index) {
    if (!bp27_idx_in_bounds(self, index, "ceCB.anchorPoint")) return CGPointMake(0.5, 0.5);
    return gOrigCECrossblurAnchorPoint
        ? ((CGPoint (*)(id, SEL, NSUInteger))gOrigCECrossblurAnchorPoint)(self, _cmd, index)
        : CGPointMake(0.5, 0.5);
}

static CGRect bp27_ceCrossblur_frameForIndex(id self, SEL _cmd, NSUInteger index) {
    if (!bp27_idx_in_bounds(self, index, "ceCB.frame")) return CGRectZero;
    return gOrigCECrossblurFrame
        ? ((CGRect (*)(id, SEL, NSUInteger))gOrigCECrossblurFrame)(self, _cmd, index)
        : CGRectZero;
}

static double bp27_ceCrossblur_scaleForIndex(id self, SEL _cmd, NSUInteger index) {
    if (!bp27_idx_in_bounds(self, index, "ceCB.scale")) return 1.0;
    return gOrigCECrossblurScale
        ? ((double (*)(id, SEL, NSUInteger))gOrigCECrossblurScale)(self, _cmd, index)
        : 1.0;
}

static BP27CornerRadii bp27_ceCrossblur_cornerRadiiForIndex(id self, SEL _cmd, NSUInteger index) {
    BP27CornerRadii z = {0.0, 0.0, 0.0, 0.0};
    if (!bp27_idx_in_bounds(self, index, "ceCB.cornerRadii")) return z;
    return gOrigCECrossblurCornerRadii
        ? ((BP27CornerRadii (*)(id, SEL, NSUInteger))gOrigCECrossblurCornerRadii)(self, _cmd, index)
        : z;
}

static double bp27_ceCrossblur_titleIconOpacityForIndex(id self, SEL _cmd, NSUInteger index) {
    if (!bp27_idx_in_bounds(self, index, "ceCB.titleIconOpacity")) return 0.0;
    return gOrigCECrossblurTitleIconOpacity
        ? ((double (*)(id, SEL, NSUInteger))gOrigCECrossblurTitleIconOpacity)(self, _cmd, index)
        : 0.0;
}

// Matches 27.3.1 (which removed 16.0's hiddenContentStatusBarPartsForLayoutRole:inAppLayout: override
// at 0x1c613f898 that returned 0xa whenever !isHomeAffordanceSupportedForAppLayout:).
static unsigned long long bp27_fs_hiddenContentStatusBarParts(id self, SEL _cmd, long long role, id appLayout) {
    if (BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("top_affordance") &&
        BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        return 0ULL;
    }
    return gOrigFSHiddenSBParts
        ? ((unsigned long long (*)(id, SEL, long long, id))gOrigFSHiddenSBParts)(self, _cmd, role, appLayout)
        : 0ULL;
}

static id bp27_sbValidPartIdentifiers(id self, SEL _cmd, NSString *sceneID) {
    id res = gOrigSBValidParts
        ? ((id (*)(id, SEL, id))gOrigSBValidParts)(self, _cmd, sceneID)
        : nil;
    if ([res isKindOfClass:[NSArray class]] && ((NSArray *)res).count == 0 && gSBEmptyPartLogs < 8) {
        gSBEmptyPartLogs++;
        id ds = BP27_GetObjIvar(self, "_dataSource");
        SEL pSel = NSSelectorFromString(@"statusBarPartsForSceneWithIdentifier:");
        unsigned long long dsParts = (ds && [ds respondsToSelector:pSel])
            ? ((unsigned long long (*)(id, SEL, id))objc_msgSend)(ds, pSel, sceneID) : 0xdeadULL;
        BP27_DebugLog("sbparts", @"EMPTY validParts scene=%@ ds=%@ dsParts=0x%llx",
                      sceneID ?: @"nil", ds ? NSStringFromClass(object_getClass(ds)) : @"nil", dsParts);
    }
    return res;
}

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
        if (BP27_HasActiveTiledZone() || BP27_CurrentLiveMode() == BP27WindowingModeWindowed) {
            tLastTiledModel = (__bridge const void *)res;
            tSkipModifyUntil = CACurrentMediaTime() + 0.05;
        }
    }
    return res;
}

// Fixes 16.0 SBDisplayItemLayoutAttributesCalculator block 0x1c611b61c (0x1c611b6ec fmin d8,d1,#0.0)
// shifting boundingBox and every item left back to x=211 (horizontal center) whenever a window
// is tiled/placed on the right half, right third, Top Right, or Bottom Right.
static id bp27_modelByModifyingModelWithBlock(id self, SEL _cmd, id block) {
    if (tLastTiledModel == (__bridge const void *)self && CACurrentMediaTime() <= tSkipModifyUntil) {
        tLastTiledModel = NULL;
        tSkipModifyUntil = 0.0;
        if (BP27_SwitchEnabled("window_manager") &&
            (BP27_HasActiveTiledZone() || BP27_CurrentLiveMode() == BP27WindowingModeWindowed)) {
            return self;
        }
    }
    return ((id (*)(id, SEL, id))gOrigModelByModifyingBlock)(self, _cmd, block);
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

// Fixes 1-frame unblurred Home Screen flash on Yellow Minimize (close/minimize) AND fixes the
// 1-frame full-size app flash + premature blur on app OPEN (d1_open_settings #27, d2_open_clock #29,
// d3_open_safari #29 — all logged iconZoom phase=1 dir=0 orig=0.00!).
// In 16.0 SBFullScreenToHomeIconZoomSwitcherModifier: _direction == 0 is OPEN (Home -> App) in
// our live Windowed/StageManager logs; _direction == 1 is CLOSE/MINIMIZE (App -> Home).
static double gLastIconZoomStart;
static int gIconZoomOpLogs;
static int gIconZoomBlurLogs;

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
            Ivar ivDir = class_getInstanceVariable(objc_getClass("SBFullScreenToHomeIconZoomSwitcherModifier"), "_direction");
            unsigned long long dir = ivDir ? *(const unsigned long long *)((const uint8_t *)(__bridge const void *)self + ivar_getOffset(ivDir)) : 0ULL;
            if (phase <= 1) {
                gLastIconZoomStart = CFAbsoluteTimeGetCurrent();
                gIconZoomOpLogs = 0;
                gIconZoomBlurLogs = 0;
            }
            if (gIconZoomBlurLogs < 12) {
                gIconZoomBlurLogs++;
                BP27_DebugLog("izdiag", @"blur phase=%llu dir=%llu orig=%.2f ret=%.2f",
                         phase, dir, orig, (phase <= 1) ? ((dir == 1) ? 1.0 : 0.0) : orig);
            }
            if (phase <= 1) {
                return (dir == 1) ? 1.0 : 0.0;
            }
        }
    }
    return orig;
}

static double bp27_iconZoomOpacity(id self, SEL _cmd, long long role, id appLayout, NSUInteger index) {
    double orig = gOrigIconZoomOpacity
        ? ((double (*)(id, SEL, long long, id, NSUInteger))gOrigIconZoomOpacity)(self, _cmd, role, appLayout, index)
        : 1.0;
    if (BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("switcher_animations") &&
        BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        SEL phSel = @selector(transitionPhase);
        SEL izSel = NSSelectorFromString(@"_isIndexZoomAppLayout:");
        if ([self respondsToSelector:phSel] && [self respondsToSelector:izSel]) {
            unsigned long long phase = ((unsigned long long (*)(id, SEL))objc_msgSend)(self, phSel);
            Ivar ivDir = class_getInstanceVariable(objc_getClass("SBFullScreenToHomeIconZoomSwitcherModifier"), "_direction");
            unsigned long long dir = ivDir ? *(const unsigned long long *)((const uint8_t *)(__bridge const void *)self + ivar_getOffset(ivDir)) : 0ULL;
            BOOL isZoom = ((BOOL (*)(id, SEL, NSUInteger))objc_msgSend)(self, izSel, index);
            double ret = (phase <= 1 && dir == 0 && isZoom) ? 0.0 : orig;
            if (gIconZoomOpLogs < 20 && isZoom) {
                gIconZoomOpLogs++;
                BP27_DebugLog("izdiag", @"op phase=%llu dir=%llu role=%lld idx=%lu isZ=%d orig=%.2f ret=%.2f",
                         phase, dir, role, (unsigned long)index, isZoom ? 1 : 0, orig, ret);
            }
            return ret;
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
            bp27_insert_desc_unique(mut, safeHeight - 36.0);
            bp27_insert_desc_unique(mut, safeHeight - 48.0);
            return mut;
        }
        return res;
    }
    return ((id (*)(id, SEL, double, double))gOrigFlexGridHeights)(self, _cmd, safeHeight, minimumHeight);
}

static id bp27_flexGridWidths(id self, SEL _cmd, double safeWidth, double minimumWidth) {
    if (BP27_SwitchEnabled("window_manager") && BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        // Match iPadOS 27.3.1 SBSwitcherWindowingSettings minimumWindowWidthDuringPairResize = 300.0
        // so narrow 1/3 windows never crowd inline traffic lights against navbars (both raising <300
        // inputs and capping >300 inputs so 1/3 tiles remain selectable).
        double effectiveMin = (safeWidth >= 300.0) ? 300.0 : minimumWidth;
        id res = ((id (*)(id, SEL, double, double))gOrigFlexGridWidths)(self, _cmd, safeWidth, effectiveMin);
        if ([res isKindOfClass:[NSArray class]]) {
            NSMutableArray<NSNumber *> *mut = [NSMutableArray array];
            for (NSNumber *n in (NSArray *)res) {
                if ([n isKindOfClass:[NSNumber class]] && isfinite(n.doubleValue)) {
                    if (safeWidth < 300.0 || n.doubleValue >= 300.0 - 0.5) {
                        [mut addObject:n];
                    }
                }
            }
            if (safeWidth >= 600.0) {
                double spacing = 16.0;
                id attrs = BP27_GetObjIvar(self, "_chamoisLayoutAttributes");
                if (attrs && [attrs respondsToSelector:@selector(stageInterItemSpacing)]) {
                    double s = ((double (*)(id, SEL))objc_msgSend)(attrs, @selector(stageInterItemSpacing));
                    if (isfinite(s) && s >= 0.0 && s <= 64.0) spacing = s;
                }
                bp27_insert_desc_unique(mut, MAX(300.0, (safeWidth - spacing) * 0.5));
                double third = (safeWidth - spacing * 2.0) / 3.0;
                bp27_insert_desc_unique(mut, MAX(300.0, third));
            }
            if (mut.count == 0 && safeWidth >= 300.0) [mut addObject:@(300.0)];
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
static double gH2GStartTime;
static int gH2GLogs;
static __thread BOOL tInCEDistLead;

static double bp27_ceDistanceToLeadingEdge(id self, SEL _cmd, NSUInteger idx) {
    if (tInCEDistLead) {
        return gOrigCEDistLead ? ((double (*)(id, SEL, NSUInteger))gOrigCEDistLead)(self, _cmd, idx) : 0.0;
    }
    tInCEDistLead = YES;
    double t0 = CACurrentMediaTime();
    double orig = gOrigCEDistLead
        ? ((double (*)(id, SEL, NSUInteger))gOrigCEDistLead)(self, _cmd, idx)
        : 0.0;
    if (!BP27_SwitchEnabled("window_manager") || !BP27_SwitchEnabled("switcher_animations") ||
        BP27_CurrentLiveMode() == BP27WindowingModeOff) {
        tInCEDistLead = NO;
        return orig;
    }
    SEL fSel = @selector(frameForIndex:);
    SEL sSel = @selector(scaleForIndex:);
    SEL alSel = @selector(appLayouts);
    SEL vbSel = NSSelectorFromString(@"switcherViewBounds");
    SEL rtlSel = NSSelectorFromString(@"isRTLEnabled");
    SEL hsSel = NSSelectorFromString(@"_horizontalSpacing");
    if (![self respondsToSelector:fSel] || ![self respondsToSelector:sSel] || ![self respondsToSelector:alSel]) {
        tInCEDistLead = NO;
        return orig;
    }
    NSArray *layouts = ((NSArray *(*)(id, SEL))objc_msgSend)(self, alSel);
    NSUInteger count = [layouts isKindOfClass:[NSArray class]] ? layouts.count : 0;
    if (count == 0) {
        tInCEDistLead = NO;
        return orig;
    }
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
    tInCEDistLead = NO;
    double dtMs = (CACurrentMediaTime() - t0) * 1000.0;
    if (dtMs > 5.0 || (gH2GStartTime > 0 && gH2GLogs < 6)) {
        gH2GLogs++;
        BP27_DebugLog("h2gdiag", @"ceDistLead idx=%lu n=%lu orig=%.1f best=%.1f dt=%.1fms",
                 (unsigned long)idx, (unsigned long)count, orig, best, dtMs);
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
            if (dir == 0 && phase <= 1) {
                gH2GStartTime = CACurrentMediaTime();
                gH2GLogs = 0;
            }
            if (gH2GLogs < 10) {
                gH2GLogs++;
                BP27_DebugLog("h2gdiag", @"blur dir=%lld ph=%llu orig=%.2f dt=%.1fms",
                         dir, phase, orig, gH2GStartTime > 0 ? (CACurrentMediaTime() - gH2GStartTime) * 1000.0 : -1.0);
            }
            if (dir == 0 && phase <= 1) return 1.0;
            if (dir == 0 && phase >= 2) return 0.0;
            if (dir == 1 && phase <= 1) return 0.0;
            if (dir == 1 && phase >= 2) return 1.0;
        }
    }
    return orig;
}

static double bp27_homeToGridOpacity(id self, SEL _cmd, long long role, id appLayout, NSUInteger index) {
    // Do NOT suppress opacity for cards still intersecting screen bounds — that caused all 6 cards
    // to vanish in 1 frame on empty-space tap dismiss (m7_switcher_tap_empty_p0 #024 -> #025).
    // Let SBHomeToGridSwitcherModifier / bp27_ceDistanceToLeadingEdge slide cards smoothly off-screen.
    double r = ((double (*)(id, SEL, long long, id, NSUInteger))gOrigHomeToGridOpacity)(self, _cmd, role, appLayout, index);
    if (gH2GStartTime > 0 && gH2GLogs < 16) {
        gH2GLogs++;
        unsigned long long ph = [self respondsToSelector:@selector(transitionPhase)]
            ? ((unsigned long long (*)(id, SEL))objc_msgSend)(self, @selector(transitionPhase)) : 99ULL;
        long long dir = [self respondsToSelector:@selector(direction)]
            ? ((long long (*)(id, SEL))objc_msgSend)(self, @selector(direction)) : -1LL;
        CGRect f = [self respondsToSelector:@selector(frameForIndex:)]
            ? ((CGRect (*)(id, SEL, NSUInteger))objc_msgSend)(self, @selector(frameForIndex:), index) : CGRectZero;
        BP27_DebugLog("h2gdiag", @"op dir=%lld ph=%llu idx=%lu r=%.2f f=%.0f,%.0f %.0fx%.0f dt=%.1fms",
                 dir, ph, (unsigned long)index, r, f.origin.x, f.origin.y, f.size.width, f.size.height,
                 (CACurrentMediaTime() - gH2GStartTime) * 1000.0);
    }
    return r;
}

// Fixes stock 16.0 lack of animation when dismissing App Switcher via empty-space tap or
// empty-switcher dismiss (SBContinuousExposeRootSwitcherModifier returns nil for animated
// non-gesture 2->1 and 1->2 transitions — 16.2+/27.3.1 fill with HomeToGrid / ToHome).
// 1:1 ObjC port of iPadOS 27.3.1 SBContinuousExposeToHomeSwitcherModifier (24C101 0x22a50f580..0x22a5107c0).
// Replaces 16.0's SBHomeToGridSwitcherModifier fallback on 2->1 / 1->2 Continuous Expose transitions,
// which stalled 203-424ms and vanished all cards in 1 frame because multitaskingModifier is CE, not Grid.
static const void *kBP27CE2HDirKey     = &kBP27CE2HDirKey;
static const void *kBP27CE2HExpKey     = &kBP27CE2HExpKey;
static const void *kBP27CE2HCacheKey   = &kBP27CE2HCacheKey;
static Class gBP27CE2HClass;

static int gCE2HTraceLogs;

static BOOL bp27_ce2h_is_effectively_home(id self) {
    long long dir = [objc_getAssociatedObject(self, kBP27CE2HDirKey) longLongValue];
    BOOL prep = [self respondsToSelector:@selector(isPreparingLayout)] && ((BOOL (*)(id, SEL))objc_msgSend)(self, @selector(isPreparingLayout));
    BOOL upd  = [self respondsToSelector:@selector(isUpdatingLayout)] && ((BOOL (*)(id, SEL))objc_msgSend)(self, @selector(isUpdatingLayout));
    return (prep && dir == 1) || (upd && dir == 0);
}

static void bp27_ce2h_trace(id self, const char *what, double val) {
    if (gCE2HTraceLogs >= 20) return;
    gCE2HTraceLogs++;
    long long dir = [objc_getAssociatedObject(self, kBP27CE2HDirKey) longLongValue];
    unsigned long long ph = [self respondsToSelector:@selector(transitionPhase)]
        ? ((unsigned long long (*)(id, SEL))objc_msgSend)(self, @selector(transitionPhase)) : 99ULL;
    BOOL prep = [self respondsToSelector:@selector(isPreparingLayout)] && ((BOOL (*)(id, SEL))objc_msgSend)(self, @selector(isPreparingLayout));
    BOOL upd  = [self respondsToSelector:@selector(isUpdatingLayout)] && ((BOOL (*)(id, SEL))objc_msgSend)(self, @selector(isUpdatingLayout));
    BP27_DebugLog("ce2h", @"%s dir=%lld ph=%llu prep=%d upd=%d eff=%d val=%.2f",
             what, dir, ph, prep ? 1 : 0, upd ? 1 : 0, bp27_ce2h_is_effectively_home(self) ? 1 : 0, val);
}

static NSDictionary *bp27_ce2h_snapshot(id self) {
    NSDictionary *cached = objc_getAssociatedObject(self, kBP27CE2HCacheKey);
    if (cached) return cached;
    id exp = objc_getAssociatedObject(self, kBP27CE2HExpKey);
    __block NSSet *vis = nil;
    __block NSMutableDictionary<NSNumber *, NSValue *> *frames = [NSMutableDictionary dictionary];
    __block NSMutableDictionary<NSNumber *, NSNumber *> *scales = [NSMutableDictionary dictionary];
    __block NSMutableDictionary<NSNumber *, NSNumber *> *radii  = [NSMutableDictionary dictionary];
    __block NSMutableDictionary<NSNumber *, NSNumber *> *opacities = [NSMutableDictionary dictionary];
    NSArray *layouts = [self respondsToSelector:@selector(appLayouts)]
        ? ((NSArray *(*)(id, SEL))objc_msgSend)(self, @selector(appLayouts)) : nil;
    NSUInteger cnt = [layouts isKindOfClass:[NSArray class]] ? layouts.count : 0;
    SEL ptSel = NSSelectorFromString(@"performTransactionWithTemporaryChildModifier:usingBlock:");
    if (exp && [self respondsToSelector:ptSel]) {
        ((void (*)(id, SEL, id, void (^)(void)))objc_msgSend)(self, ptSel, exp, ^{
            if ([exp respondsToSelector:@selector(visibleAppLayouts)]) {
                vis = [((id (*)(id, SEL))objc_msgSend)(exp, @selector(visibleAppLayouts)) copy];
            }
            if ((!vis || vis.count == 0) && cnt > 0) {
                vis = [NSSet setWithArray:layouts];
            }
            SEL fSel = @selector(frameForIndex:);
            SEL sSel = @selector(scaleForIndex:);
            SEL oSel = NSSelectorFromString(@"opacityForLayoutRole:inAppLayout:atIndex:");
            for (NSUInteger i = 0; i < cnt; i++) {
                id al = layouts[i];
                if (vis && ![vis containsObject:al]) continue;
                if ([exp respondsToSelector:fSel]) {
                    CGRect f = ((CGRect (*)(id, SEL, NSUInteger))objc_msgSend)(exp, fSel, i);
                    if (isfinite(f.origin.x) && isfinite(f.origin.y) && isfinite(f.size.width) && isfinite(f.size.height)) {
                        frames[@(i)] = [NSValue valueWithCGRect:f];
                    }
                }
                if ([exp respondsToSelector:sSel]) {
                    double sc = ((double (*)(id, SEL, NSUInteger))objc_msgSend)(exp, sSel, i);
                    if (isfinite(sc) && sc > 0.0) scales[@(i)] = @(sc);
                }
                if ([exp respondsToSelector:oSel]) {
                    double op = ((double (*)(id, SEL, long long, id, NSUInteger))objc_msgSend)(exp, oSel, 1LL, al, i);
                    if (isfinite(op)) opacities[@(i)] = @(op);
                }
                radii[@(i)] = @(18.0);
            }
        });
    }
    if ((!vis || vis.count == 0) && cnt > 0) {
        vis = [NSSet setWithArray:layouts];
    }
    NSDictionary *snap = @{
        @"vis": vis ?: [NSSet set],
        @"frames": frames,
        @"scales": scales,
        @"opacities": opacities,
        @"radii": radii,
    };
    if ((vis.count > 0 && frames.count > 0) || cnt == 0) {
        objc_setAssociatedObject(self, kBP27CE2HCacheKey, snap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BP27_DebugLog("ce2h", @"snap dir=%lld n=%lu vis=%lu frames=%lu scales=%lu ops=%lu",
             [objc_getAssociatedObject(self, kBP27CE2HDirKey) longLongValue],
             (unsigned long)cnt, (unsigned long)vis.count, (unsigned long)frames.count,
             (unsigned long)scales.count, (unsigned long)opacities.count);
    return snap;
}

static id bp27_ce2h_transitionWillBegin(id self, SEL _cmd) {
    gCE2HTraceLogs = 0;
    struct objc_super sup = { self, class_getSuperclass(gBP27CE2HClass) };
    id resp = ((id (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, _cmd);
    objc_setAssociatedObject(self, kBP27CE2HCacheKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    (void)bp27_ce2h_snapshot(self);
    Class ulCls = objc_getClass("SBUpdateLayoutSwitcherEventResponse");
    Class chainCls = objc_getClass("SBSwitcherModifierEventResponse");
    SEL appSel = NSSelectorFromString(@"responseByAppendingResponse:toResponse:");
    SEL ulInit = NSSelectorFromString(@"initWithOptions:updateMode:");
    long long dir = [objc_getAssociatedObject(self, kBP27CE2HDirKey) longLongValue];
    if (dir == 0) {
        gCE2HDir0ActiveUntil = CACurrentMediaTime() + 0.8;
    }
    if (dir == 1) {
        SEL recSel = NSSelectorFromString(@"recentAppLayouts");
        SEL adjSel = NSSelectorFromString(@"adjustedAppLayoutsForAppLayouts:");
        NSArray *rec = [self respondsToSelector:recSel] ? ((id (*)(id, SEL))objc_msgSend)(self, recSel) : nil;
        if (rec && [self respondsToSelector:adjSel]) {
            rec = ((id (*)(id, SEL, id))objc_msgSend)(self, adjSel, rec);
        }
        id first = ([rec isKindOfClass:[NSArray class]] && rec.count > 0) ? rec.firstObject : nil;
        Class scCls = objc_getClass("SBScrollToAppLayoutSwitcherEventResponse");
        SEL scInit = NSSelectorFromString(@"initWithAppLayout:alignment:animated:");
        if (first && scCls && chainCls && [chainCls respondsToSelector:appSel]) {
            id scr = [scCls alloc];
            if ([scr respondsToSelector:scInit]) {
                scr = ((id (*)(id, SEL, id, long long, BOOL))objc_msgSend)(scr, scInit, first, 0LL, NO);
                if (scr) resp = ((id (*)(id, SEL, id, id))objc_msgSend)(chainCls, appSel, scr, resp);
            }
        }
    }
    if (ulCls && chainCls && [chainCls respondsToSelector:appSel]) {
        id ul = [ulCls alloc];
        if ([ul respondsToSelector:ulInit]) {
            // Use options=0x1e, um=2 for BOTH dir==1 and dir==0 (matches P5):
            // dir==0 with options=0x2 omitted backdrop/homeScreen flags and let the underlying
            // floor flash a 1-2 frame sharp unblurred Home screen (P8 #041, P6B #034..#035).
            ul = ((id (*)(id, SEL, unsigned long long, long long))objc_msgSend)(ul, ulInit, 0x1eULL, 2LL);
            if (ul) resp = ((id (*)(id, SEL, id, id))objc_msgSend)(chainCls, appSel, ul, resp);
        }
    }
    BP27_DebugLog("ce2h", @"willBegin dir=%lld resp=%@", dir, resp ? NSStringFromClass(object_getClass(resp)) : @"nil");
    return resp;
}

static id bp27_ce2h_transitionWillUpdate(id self, SEL _cmd) {
    // Match 27.3.1 SBContinuousExposeToHomeSwitcherModifier (does NOT override transitionWillUpdate);
    // emitting an extra ulInit(0x1e, 3) here re-triggered backdrop.setBlur(0, mode=3) at dt=34ms.
    struct objc_super sup = { self, class_getSuperclass(gBP27CE2HClass) };
    return ((id (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, _cmd);
}

static id bp27_ce2h_visibleAppLayouts(id self, SEL _cmd) {
    (void)_cmd;
    return bp27_ce2h_snapshot(self)[@"vis"];
}

static CGRect bp27_ce2h_frameForIndex(id self, SEL _cmd, NSUInteger idx) {
    NSValue *v = bp27_ce2h_snapshot(self)[@"frames"][@(idx)];
    if (v) return [v CGRectValue];
    struct objc_super sup = { self, class_getSuperclass(gBP27CE2HClass) };
    return ((CGRect (*)(struct objc_super *, SEL, NSUInteger))objc_msgSendSuper)(&sup, _cmd, idx);
}

static double bp27_ce2h_scaleForIndex(id self, SEL _cmd, NSUInteger idx) {
    NSNumber *n = bp27_ce2h_snapshot(self)[@"scales"][@(idx)];
    double base = n ? n.doubleValue : 1.0;
    if (!n) {
        struct objc_super sup = { self, class_getSuperclass(gBP27CE2HClass) };
        base = ((double (*)(struct objc_super *, SEL, NSUInteger))objc_msgSendSuper)(&sup, _cmd, idx);
    }
    return bp27_ce2h_is_effectively_home(self) ? (base * 0.88) : base;
}

static double bp27_ce2h_opacityForRole(id self, SEL _cmd, long long role, id appLayout, NSUInteger idx) {
    (void)_cmd; (void)role; (void)appLayout;
    double ret = 1.0;
    if (bp27_ce2h_is_effectively_home(self)) {
        ret = 0.0;
    } else {
        NSNumber *n = bp27_ce2h_snapshot(self)[@"opacities"][@(idx)];
        ret = n ? n.doubleValue : 1.0;
    }
    if (idx == 0) bp27_ce2h_trace(self, "op0", ret);
    return ret;
}

static double bp27_ce2h_titleAndIconOpacity(id self, SEL _cmd, NSUInteger idx) {
    (void)_cmd; (void)idx;
    return bp27_ce2h_is_effectively_home(self) ? 0.0 : 1.0;
}

static double bp27_ce2h_shadowOpacity(id self, SEL _cmd, long long role, NSUInteger idx) {
    (void)_cmd; (void)role; (void)idx;
    return bp27_ce2h_is_effectively_home(self) ? 0.0 : 1.0;
}

static double bp27_ce2h_titleOpacity(id self, SEL _cmd, NSUInteger idx) {
    (void)_cmd; (void)idx;
    return bp27_ce2h_is_effectively_home(self) ? 0.0 : 1.0;
}

static double bp27_ce2h_hsAlpha(id self, SEL _cmd) {
    (void)_cmd;
    double ret = bp27_ce2h_is_effectively_home(self) ? 1.0 : 0.0;
    bp27_ce2h_trace(self, "hsAlpha", ret);
    return ret;
}

static double bp27_ce2h_hsScale(id self, SEL _cmd) {
    (void)_cmd;
    long long dir = [objc_getAssociatedObject(self, kBP27CE2HDirKey) longLongValue];
    if (dir == 0) return 1.0; // Avoid shrunken Home flash on 2->1 dismiss.
    return bp27_ce2h_is_effectively_home(self) ? 1.0 : 0.90;
}

static double bp27_ce2h_hsBlur(id self, SEL _cmd) {
    (void)_cmd;
    double ret = bp27_ce2h_is_effectively_home(self) ? 0.0 : 1.0;
    bp27_ce2h_trace(self, "hsBlur", ret);
    return ret;
}

static double bp27_ce2h_hsDimming(id self, SEL _cmd) {
    (void)_cmd;
    return bp27_ce2h_is_effectively_home(self) ? 0.0 : 0.14;
}

static const void *kBP27CESwToAppIs3To2Key = &kBP27CESwToAppIs3To2Key;
static const void *kBP27CESwToAppFromALKey = &kBP27CESwToAppFromALKey;
static Class gCESwToAppSuper;
static IMP gOrigCESwToAppWillBegin;
static IMP gOrigCESwToAppFrame;
static IMP gOrigCESwToAppScale;
static IMP gOrigCESwToAppOpacity;
static IMP gOrigCESwToAppHSAlpha;
static IMP gOrigCESwToAppHSBlur;

static BOOL bp27_ceSwToApp_is3To2Phase1(id self) {
    if (!BP27_SwitchEnabled("window_manager") || !BP27_SwitchEnabled("switcher_animations") ||
        BP27_CurrentLiveMode() == BP27WindowingModeOff) return NO;
    if (![objc_getAssociatedObject(self, kBP27CESwToAppIs3To2Key) boolValue]) return NO;
    SEL phSel = @selector(transitionPhase);
    return [self respondsToSelector:phSel] &&
           ((unsigned long long (*)(id, SEL))objc_msgSend)(self, phSel) <= 1ULL;
}

static BOOL bp27_ceSwToApp_isFromIndex(id self, NSUInteger idx) {
    id fromAL = objc_getAssociatedObject(self, kBP27CESwToAppFromALKey);
    if (!fromAL || ![self respondsToSelector:@selector(appLayouts)]) return NO;
    NSArray *layouts = ((NSArray *(*)(id, SEL))objc_msgSend)(self, @selector(appLayouts));
    return [layouts isKindOfClass:[NSArray class]] && idx < layouts.count &&
           [layouts[idx] isEqual:fromAL];
}

// Matches 27.3.1 SBContinuousExposeSwitcherToAppModifier transitionWillBegin (0x22a9958f8)
// and pins phase-1 prepare layout to the foreground app so entering the switcher (3->2)
// never flashes the 6-card grid for 1 frame (p44_win_sw_open #109, p45_sm_sw_open #117, p47 #115).
static id bp27_ceSwToApp_transitionWillBegin(id self, SEL _cmd) {
    id resp = nil;
    if (gOrigCESwToAppWillBegin) {
        resp = ((id (*)(id, SEL))gOrigCESwToAppWillBegin)(self, _cmd);
    } else if (gCESwToAppSuper) {
        struct objc_super sup = { self, gCESwToAppSuper };
        resp = ((id (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, _cmd);
    }
    if (BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("switcher_animations") &&
        BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        Class ulCls = objc_getClass("SBUpdateLayoutSwitcherEventResponse");
        Class chainCls = objc_getClass("SBSwitcherModifierEventResponse");
        SEL ulInit = NSSelectorFromString(@"initWithOptions:updateMode:");
        SEL appSel = NSSelectorFromString(@"responseByAppendingResponse:toResponse:");
        if (ulCls && chainCls && [chainCls respondsToSelector:appSel]) {
            id ul = [ulCls alloc];
            if ([ul respondsToSelector:ulInit]) {
                ul = ((id (*)(id, SEL, unsigned long long, long long))objc_msgSend)(ul, ulInit, 0x1eULL, 2LL);
                if (ul) resp = ((id (*)(id, SEL, id, id))objc_msgSend)(chainCls, appSel, ul, resp);
            }
        }
    }
    return resp;
}

static CGRect bp27_ceSwToApp_frameForIndex(id self, SEL _cmd, NSUInteger idx) {
    if (bp27_ceSwToApp_is3To2Phase1(self) && bp27_ceSwToApp_isFromIndex(self, idx)) {
        SEL vbSel = NSSelectorFromString(@"containerViewBounds");
        if ([self respondsToSelector:vbSel]) {
            CGRect b = ((CGRect (*)(id, SEL))objc_msgSend)(self, vbSel);
            if (!CGRectIsEmpty(b) && isfinite(b.size.width) && isfinite(b.size.height)) return b;
        }
    }
    if (gOrigCESwToAppFrame) return ((CGRect (*)(id, SEL, NSUInteger))gOrigCESwToAppFrame)(self, _cmd, idx);
    struct objc_super sup = { self, gCESwToAppSuper };
    return ((CGRect (*)(struct objc_super *, SEL, NSUInteger))objc_msgSendSuper)(&sup, _cmd, idx);
}

static double bp27_ceSwToApp_scaleForIndex(id self, SEL _cmd, NSUInteger idx) {
    if (bp27_ceSwToApp_is3To2Phase1(self) && bp27_ceSwToApp_isFromIndex(self, idx)) return 1.0;
    if (gOrigCESwToAppScale) return ((double (*)(id, SEL, NSUInteger))gOrigCESwToAppScale)(self, _cmd, idx);
    struct objc_super sup = { self, gCESwToAppSuper };
    return ((double (*)(struct objc_super *, SEL, NSUInteger))objc_msgSendSuper)(&sup, _cmd, idx);
}

static double bp27_ceSwToApp_opacityForRole(id self, SEL _cmd, long long role, id appLayout, NSUInteger idx) {
    if (bp27_ceSwToApp_is3To2Phase1(self)) {
        id fromAL = objc_getAssociatedObject(self, kBP27CESwToAppFromALKey);
        if (fromAL) return [appLayout isEqual:fromAL] ? 1.0 : 0.0;
    }
    if (gOrigCESwToAppOpacity) return ((double (*)(id, SEL, long long, id, NSUInteger))gOrigCESwToAppOpacity)(self, _cmd, role, appLayout, idx);
    struct objc_super sup = { self, gCESwToAppSuper };
    return ((double (*)(struct objc_super *, SEL, long long, id, NSUInteger))objc_msgSendSuper)(&sup, _cmd, role, appLayout, idx);
}

static double bp27_ceSwToApp_hsAlpha(id self, SEL _cmd) {
    if (bp27_ceSwToApp_is3To2Phase1(self)) return 0.0;
    if (gOrigCESwToAppHSAlpha) return ((double (*)(id, SEL))gOrigCESwToAppHSAlpha)(self, _cmd);
    struct objc_super sup = { self, gCESwToAppSuper };
    return ((double (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, _cmd);
}

static double bp27_ceSwToApp_hsBlur(id self, SEL _cmd) {
    if (bp27_ceSwToApp_is3To2Phase1(self)) return 0.0;
    if (gOrigCESwToAppHSBlur) return ((double (*)(id, SEL))gOrigCESwToAppHSBlur)(self, _cmd);
    struct objc_super sup = { self, gCESwToAppSuper };
    return ((double (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, _cmd);
}

static int bp27_install_extra_ce_oob_guards(void) {
    enum { K_RECT = 0, K_PT = 1, K_SCALE = 2, K_ZERO = 3, K_RADII = 4, K_GRAD = 5 };
    static const struct { const char *cls; const char *sel; int kind; } kGuards[] = {
        { "SBContinuousExposeIdentifierSlideModifier",           "frameForIndex:",                       K_RECT  },
        { "SBRevealContinuousExposeStripOverflowGestureModifier","frameForIndex:",                       K_RECT  },
        { "SBRevealContinuousExposeStripOverflowGestureModifier","scaleForIndex:",                       K_SCALE },
        { "SBPeekHomeScreenContinuousExposeSwitcherModifier",    "frameForIndex:",                       K_RECT  },
        { "SBPeekHomeScreenContinuousExposeSwitcherModifier",    "scaleForIndex:",                       K_SCALE },
        { "SBPeekHomeScreenContinuousExposeSwitcherModifier",    "cornerRadiiForIndex:",                 K_RADII },
        { "SBContinuousExposeWindowDragSwitcherModifier",        "scaleForIndex:",                       K_SCALE },
        { "SBContinuousExposeWindowDragSwitcherModifier",        "cornerRadiiForIndex:",                 K_RADII },
        { "SBContinuousExposeWindowDragSwitcherModifier",        "titleAndIconOpacityForIndex:",         K_ZERO  },
        { "SBContinuousExposeWindowDragSwitcherModifier",        "wallpaperGradientAttributesForIndex:", K_GRAD  },
        { "SBInlineAppExposeContinuousExposeSwitcherModifier",   "frameForIndex:",                       K_RECT  },
        { "SBInlineAppExposeContinuousExposeSwitcherModifier",   "scaleForIndex:",                       K_SCALE },
        { "SBInlineAppExposeContinuousExposeSwitcherModifier",   "cornerRadiiForIndex:",                 K_RADII },
        { "SBHomeScreenContinuousExposeSwitcherModifier",        "frameForIndex:",                       K_RECT  },
        { "SBAppSwitcherContinuousExposeSwitcherModifier",       "anchorPointForIndex:",                 K_PT    },
        { "SBAppSwitcherContinuousExposeSwitcherModifier",       "scaleForIndex:",                       K_SCALE },
        { "SBAppSwitcherContinuousExposeSwitcherModifier",       "titleAndIconOpacityForIndex:",         K_ZERO  },
    };
    int installed = 0;
    for (size_t i = 0; i < sizeof(kGuards) / sizeof(kGuards[0]); i++) {
        Class cls = objc_getClass(kGuards[i].cls);
        SEL sel = NSSelectorFromString([NSString stringWithUTF8String:kGuards[i].sel]);
        if (!cls || !bp27_class_has_own_sel(cls, sel)) continue;
        Method m = class_getInstanceMethod(cls, sel);
        if (!m) continue;
        IMP orig = method_getImplementation(m);
        const char *tag = kGuards[i].cls;
        IMP wrap = NULL;
        const char *types = NULL;
        switch (kGuards[i].kind) {
            case K_RECT:
                types = "{CGRect={CGPoint=dd}{CGSize=dd}}@:Q";
                wrap = imp_implementationWithBlock(^CGRect(id self, NSUInteger idx) {
                    if (!bp27_idx_in_bounds(self, idx, tag)) return CGRectZero;
                    return ((CGRect (*)(id, SEL, NSUInteger))orig)(self, sel, idx);
                });
                break;
            case K_PT:
                types = "{CGPoint=dd}@:Q";
                wrap = imp_implementationWithBlock(^CGPoint(id self, NSUInteger idx) {
                    if (!bp27_idx_in_bounds(self, idx, tag)) return CGPointMake(0.5, 0.5);
                    return ((CGPoint (*)(id, SEL, NSUInteger))orig)(self, sel, idx);
                });
                break;
            case K_SCALE:
                types = "d@:Q";
                wrap = imp_implementationWithBlock(^double(id self, NSUInteger idx) {
                    if (!bp27_idx_in_bounds(self, idx, tag)) return 1.0;
                    return ((double (*)(id, SEL, NSUInteger))orig)(self, sel, idx);
                });
                break;
            case K_ZERO:
                types = "d@:Q";
                wrap = imp_implementationWithBlock(^double(id self, NSUInteger idx) {
                    if (!bp27_idx_in_bounds(self, idx, tag)) return 0.0;
                    return ((double (*)(id, SEL, NSUInteger))orig)(self, sel, idx);
                });
                break;
            case K_RADII:
                types = "{UIRectCornerRadii=dddd}@:Q";
                wrap = imp_implementationWithBlock(^BP27CornerRadii(id self, NSUInteger idx) {
                    BP27CornerRadii z = {0.0, 0.0, 0.0, 0.0};
                    if (!bp27_idx_in_bounds(self, idx, tag)) return z;
                    return ((BP27CornerRadii (*)(id, SEL, NSUInteger))orig)(self, sel, idx);
                });
                break;
            case K_GRAD:
                types = "{SBSwitcherGradientWallpaperAttributes=dd}@:Q";
                wrap = imp_implementationWithBlock(^BP27WallpaperGradAttrs(id self, NSUInteger idx) {
                    BP27WallpaperGradAttrs z = {0.0, 0.0};
                    if (!bp27_idx_in_bounds(self, idx, tag)) return z;
                    return ((BP27WallpaperGradAttrs (*)(id, SEL, NSUInteger))orig)(self, sel, idx);
                });
                break;
        }
        if (wrap && types) {
            BP27_ReplaceMethod(cls, sel, wrap, types, NULL);
            installed++;
        }
    }
    return installed;
}

static void bp27_register_extra_guards_note(void) {
    int n = bp27_install_extra_ce_oob_guards();
    BP27_Log("livewm", @"installed %d/17 extra SB*ContinuousExpose*Modifier *ForIndex: NSNotFound guards (31/31 total)", n);
}

static IMP gOrigCEApp2AppWillBegin;
// Matches our CE2H / ceSwToApp / fsPeek prepare-layout fix:
// 16.0 SBContinuousExposeAppToAppModifier (0x1c610bac0) emits options=0x2, updateMode=2,
// omitting backdrop/dock/home flags during drop/app-switch transitions (p54_strip_dragin #104).
static id bp27_ceApp2App_transitionWillBegin(id self, SEL _cmd) {
    id resp = gOrigCEApp2AppWillBegin
        ? ((id (*)(id, SEL))gOrigCEApp2AppWillBegin)(self, _cmd)
        : nil;
    if (BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("switcher_animations") &&
        BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        Class ulCls = objc_getClass("SBUpdateLayoutSwitcherEventResponse");
        Class chainCls = objc_getClass("SBSwitcherModifierEventResponse");
        SEL ulInit = NSSelectorFromString(@"initWithOptions:updateMode:");
        SEL appSel = NSSelectorFromString(@"responseByAppendingResponse:toResponse:");
        if (ulCls && chainCls && [chainCls respondsToSelector:appSel]) {
            id ul = [ulCls alloc];
            if ([ul respondsToSelector:ulInit]) {
                ul = ((id (*)(id, SEL, unsigned long long, long long))objc_msgSend)(ul, ulInit, 0x1eULL, 2LL);
                if (ul) resp = ((id (*)(id, SEL, id, id))objc_msgSend)(chainCls, appSel, ul, resp);
            }
        }
    }
    return resp;
}

static Class gFSPeekSuper;
static IMP gOrigFSPeekWillBegin;
// Fixes 1-frame sharp Home flash on Add Another Window (p45_addwin_solo #047, p56_addwin_solo #047):
// 16.0 SBFullScreenToPeekSwitcherModifier (0x1c637f464) emitted options=0x4, updateMode=4,
// skipping non-animated prepare layout and jumping straight to Home for 1 frame before sliding
// the foreground window to Peek. Call super directly (dropping um=4) and emit options=0x1e, um=2.
static id bp27_fsPeek_transitionWillBegin(id self, SEL _cmd) {
    id resp = nil;
    if (BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("switcher_animations") &&
        BP27_CurrentLiveMode() != BP27WindowingModeOff && gFSPeekSuper) {
        struct objc_super sup = { self, gFSPeekSuper };
        resp = ((id (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, _cmd);
        Class ulCls = objc_getClass("SBUpdateLayoutSwitcherEventResponse");
        Class chainCls = objc_getClass("SBSwitcherModifierEventResponse");
        SEL ulInit = NSSelectorFromString(@"initWithOptions:updateMode:");
        SEL appSel = NSSelectorFromString(@"responseByAppendingResponse:toResponse:");
        if (ulCls && chainCls && [chainCls respondsToSelector:appSel]) {
            id ul = [ulCls alloc];
            if ([ul respondsToSelector:ulInit]) {
                ul = ((id (*)(id, SEL, unsigned long long, long long))objc_msgSend)(ul, ulInit, 0x1eULL, 2LL);
                if (ul) resp = ((id (*)(id, SEL, id, id))objc_msgSend)(chainCls, appSel, ul, resp);
            }
        }
        return resp;
    }
    return gOrigFSPeekWillBegin
        ? ((id (*)(id, SEL))gOrigFSPeekWillBegin)(self, _cmd)
        : nil;
}

static IMP gOrigCEAppSwBlurType;
static long long bp27_ceAppSw_blurType(id self, SEL _cmd) {
    if (BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("switcher_animations") &&
        BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        // Keep the live backdrop active while the switcher is open so 2->1 CE2H dismiss
        // never stalls switching blurType 2->3 and flashing 1 frame of sharp Home (p41 #037).
        return 3LL;
    }
    return gOrigCEAppSwBlurType
        ? ((long long (*)(id, SEL))gOrigCEAppSwBlurType)(self, _cmd)
        : 2LL;
}

static long long bp27_ce2h_blurType(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    // Match 16.0 SBHomeToGridSwitcherModifier homeScreenBackdropBlurType (3 = live backdrop):
    // returning 2 (static snapshot) triggers updateBD(inv=1) -> mv(h=0,w=0) snap(h=1) wait=1,
    // flashing sharp Home for 2 frames (#046..#047) on 2->1 dismiss. With type=3 + deferred type=1
    // + skipped redundant mode=1 setBlur(0), _materialView fades out continuously without waiting.
    return 3LL;
}

static long long bp27_ce2h_wallpaperStyle(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    return 1LL;
}

static BOOL bp27_ce2h_yes(id self, SEL _cmd) { (void)self; (void)_cmd; return YES; }

static BOOL bp27_ce2h_swInteractive(id self, SEL _cmd) {
    (void)_cmd;
    return [objc_getAssociatedObject(self, kBP27CE2HDirKey) longLongValue] == 1;
}

static id bp27_ce2h_animAttrs(id self, SEL _cmd, id elem) {
    // Match 16.0 SBHomeToGridSwitcherModifier.animationAttributesForLayoutElement: (0x1c5f65488):
    // mutableCopy super's attributes and override layoutSettings + opacitySettings only.
    struct objc_super sup = { self, class_getSuperclass(gBP27CE2HClass) };
    id base = ((id (*)(struct objc_super *, SEL, id))objc_msgSendSuper)(&sup, _cmd, elem);
    id attrs = (base && [base respondsToSelector:@selector(mutableCopy)]) ? [base mutableCopy] : nil;
    if (!attrs) {
        Class attrCls = objc_getClass("SBMutableSwitcherAnimationAttributes");
        if (!attrCls) return nil;
        attrs = [[attrCls alloc] init];
    }
    long long dir = [objc_getAssociatedObject(self, kBP27CE2HDirKey) longLongValue];
    SEL setUM = NSSelectorFromString(@"setUpdateMode:");
    SEL setLS = NSSelectorFromString(@"setLayoutSettings:");
    SEL setOS = NSSelectorFromString(@"setOpacitySettings:");
    SEL umSel = @selector(updateMode);
    long long origUM = [attrs respondsToSelector:umSel] ? ((long long (*)(id, SEL))objc_msgSend)(attrs, umSel) : -1;
    id sw = [self respondsToSelector:@selector(switcherSettings)]
        ? ((id (*)(id, SEL))objc_msgSend)(self, @selector(switcherSettings)) : nil;
    id anim = (sw && [sw respondsToSelector:@selector(animationSettings)])
        ? ((id (*)(id, SEL))objc_msgSend)(sw, @selector(animationSettings)) : nil;
    SEL lsSel = (dir == 1) ? NSSelectorFromString(@"toggleAppSwitcherSettings")
                           : NSSelectorFromString(@"switcherToHomeSettings");
    SEL osSel = NSSelectorFromString(@"switcherToHomeOpacitySettings");
    id ls = (anim && [anim respondsToSelector:lsSel]) ? ((id (*)(id, SEL))objc_msgSend)(anim, lsSel) : nil;
    if (!ls && anim && [anim respondsToSelector:@selector(layoutSettings)]) {
        ls = ((id (*)(id, SEL))objc_msgSend)(anim, @selector(layoutSettings));
    }
    id os = (anim && [anim respondsToSelector:osSel]) ? ((id (*)(id, SEL))objc_msgSend)(anim, osSel) : nil;
    Class bsCls = objc_getClass("SBFFluidBehaviorSettings");
    double lsResp = (ls && [ls respondsToSelector:@selector(response)])
        ? ((double (*)(id, SEL))objc_msgSend)(ls, @selector(response)) : 0.0;
    if ((!ls || !isfinite(lsResp) || lsResp < 0.12) && bsCls) {
        ls = [[bsCls alloc] init];
        if ([ls respondsToSelector:@selector(setDefaultValues)]) ((void (*)(id, SEL))objc_msgSend)(ls, @selector(setDefaultValues));
        if ([ls respondsToSelector:@selector(setDampingRatio:)]) ((void (*)(id, SEL, double))objc_msgSend)(ls, @selector(setDampingRatio:), 1.0);
        if ([ls respondsToSelector:@selector(setResponse:)]) ((void (*)(id, SEL, double))objc_msgSend)(ls, @selector(setResponse:), 0.35);
    }
    double osResp = (os && [os respondsToSelector:@selector(response)])
        ? ((double (*)(id, SEL))objc_msgSend)(os, @selector(response)) : 0.0;
    if ((!os || !isfinite(osResp) || osResp < 0.12) && bsCls) {
        os = [[bsCls alloc] init];
        if ([os respondsToSelector:@selector(setDefaultValues)]) ((void (*)(id, SEL))objc_msgSend)(os, @selector(setDefaultValues));
        if ([os respondsToSelector:@selector(setDampingRatio:)]) ((void (*)(id, SEL, double))objc_msgSend)(os, @selector(setDampingRatio:), 1.0);
        if ([os respondsToSelector:@selector(setResponse:)]) ((void (*)(id, SEL, double))objc_msgSend)(os, @selector(setResponse:), 0.26);
    }
    if (origUM <= 0 && [attrs respondsToSelector:setUM]) ((void (*)(id, SEL, long long))objc_msgSend)(attrs, setUM, 3LL);
    if (ls && [attrs respondsToSelector:setLS]) ((void (*)(id, SEL, id))objc_msgSend)(attrs, setLS, ls);
    if (os && [attrs respondsToSelector:setOS]) ((void (*)(id, SEL, id))objc_msgSend)(attrs, setOS, os);
    static int sCe2hAnimLogsDir[2];
    int dIdx = (dir == 1) ? 1 : 0;
    if (sCe2hAnimLogsDir[dIdx] < 6) {
        sCe2hAnimLogsDir[dIdx]++;
        double lsR = (ls && [ls respondsToSelector:@selector(response)]) ? ((double (*)(id, SEL))objc_msgSend)(ls, @selector(response)) : -1;
        double osR = (os && [os respondsToSelector:@selector(response)]) ? ((double (*)(id, SEL))objc_msgSend)(os, @selector(response)) : -1;
        BP27_DebugLog("ce2h", @"animAttrs dir=%d elem=%@ origUM=%lld lsR=%.3f osR=%.3f",
                      dIdx, elem ? NSStringFromClass(object_getClass(elem)) : @"nil", origUM, lsR, osR);
    }
    return attrs;
}

static Class bp27_ce2h_class(void) {
    if (gBP27CE2HClass) return gBP27CE2HClass;
    Class superCls = objc_getClass("SBTransitionSwitcherModifier");
    if (!superCls) return Nil;
    Class c = objc_allocateClassPair(superCls, "BP27ContinuousExposeToHomeModifier", 0);
    if (!c) { gBP27CE2HClass = objc_getClass("BP27ContinuousExposeToHomeModifier"); return gBP27CE2HClass; }
    class_addMethod(c, @selector(transitionWillBegin), (IMP)bp27_ce2h_transitionWillBegin, "@@:");
    class_addMethod(c, @selector(transitionWillUpdate), (IMP)bp27_ce2h_transitionWillUpdate, "@@:");
    class_addMethod(c, @selector(visibleAppLayouts), (IMP)bp27_ce2h_visibleAppLayouts, "@@:");
    class_addMethod(c, @selector(frameForIndex:), (IMP)bp27_ce2h_frameForIndex, "{CGRect={CGPoint=dd}{CGSize=dd}}@:Q");
    class_addMethod(c, @selector(scaleForIndex:), (IMP)bp27_ce2h_scaleForIndex, "d@:Q");
    class_addMethod(c, NSSelectorFromString(@"opacityForLayoutRole:inAppLayout:atIndex:"), (IMP)bp27_ce2h_opacityForRole, "d@:q@Q");
    class_addMethod(c, NSSelectorFromString(@"titleAndIconOpacityForIndex:"), (IMP)bp27_ce2h_titleAndIconOpacity, "d@:Q");
    class_addMethod(c, NSSelectorFromString(@"titleOpacityForIndex:"), (IMP)bp27_ce2h_titleOpacity, "d@:Q");
    class_addMethod(c, NSSelectorFromString(@"shadowOpacityForLayoutRole:atIndex:"), (IMP)bp27_ce2h_shadowOpacity, "d@:qQ");
    class_addMethod(c, NSSelectorFromString(@"homeScreenAlpha"), (IMP)bp27_ce2h_hsAlpha, "d@:");
    class_addMethod(c, NSSelectorFromString(@"homeScreenScale"), (IMP)bp27_ce2h_hsScale, "d@:");
    class_addMethod(c, NSSelectorFromString(@"homeScreenBackdropBlurProgress"), (IMP)bp27_ce2h_hsBlur, "d@:");
    class_addMethod(c, NSSelectorFromString(@"homeScreenDimmingAlpha"), (IMP)bp27_ce2h_hsDimming, "d@:");
    class_addMethod(c, NSSelectorFromString(@"homeScreenBackdropBlurType"), (IMP)bp27_ce2h_blurType, "q@:");
    class_addMethod(c, NSSelectorFromString(@"wallpaperStyle"), (IMP)bp27_ce2h_wallpaperStyle, "q@:");
    class_addMethod(c, NSSelectorFromString(@"isHomeScreenContentRequired"), (IMP)bp27_ce2h_yes, "B@:");
    class_addMethod(c, NSSelectorFromString(@"isWallpaperRequiredForSwitcher"), (IMP)bp27_ce2h_yes, "B@:");
    class_addMethod(c, NSSelectorFromString(@"isSwitcherWindowVisible"), (IMP)bp27_ce2h_yes, "B@:");
    class_addMethod(c, NSSelectorFromString(@"isSwitcherWindowUserInteractionEnabled"), (IMP)bp27_ce2h_swInteractive, "B@:");
    class_addMethod(c, NSSelectorFromString(@"animationAttributesForLayoutElement:"), (IMP)bp27_ce2h_animAttrs, "@@:@");
    objc_registerClassPair(c);
    gBP27CE2HClass = c;
    return c;
}

static id bp27_ceRootTransitionModifier(id self, SEL _cmd, id event) {
    id orig = gOrigCERootTransMod
        ? ((id (*)(id, SEL, id))gOrigCERootTransMod)(self, _cmd, event)
        : nil;
    if (orig && BP27_SwitchEnabled("window_manager") && BP27_SwitchEnabled("switcher_animations") &&
        event && BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        long long fromM = [event respondsToSelector:@selector(fromEnvironmentMode)]
            ? ((long long (*)(id, SEL))objc_msgSend)(event, @selector(fromEnvironmentMode)) : 0;
        long long toM = [event respondsToSelector:@selector(toEnvironmentMode)]
            ? ((long long (*)(id, SEL))objc_msgSend)(event, @selector(toEnvironmentMode)) : 0;
        if (fromM == 3 && toM == 2 && [orig isKindOfClass:objc_getClass("SBContinuousExposeSwitcherToAppModifier")]) {
            id fromAL = [event respondsToSelector:@selector(fromAppLayout)]
                ? ((id (*)(id, SEL))objc_msgSend)(event, @selector(fromAppLayout)) : nil;
            if (fromAL) {
                objc_setAssociatedObject(orig, kBP27CESwToAppIs3To2Key, @YES, OBJC_ASSOCIATION_COPY_NONATOMIC);
                objc_setAssociatedObject(orig, kBP27CESwToAppFromALKey, fromAL, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }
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
    Class ce2hCls = bp27_ce2h_class();
    SEL initSel = NSSelectorFromString(@"initWithTransitionID:");
    if (tid && mmCopy && ce2hCls) {
        double t0 = CACurrentMediaTime();
        id mod = [ce2hCls alloc];
        if ([mod respondsToSelector:initSel]) {
            long long dir = (toM == 2) ? 1LL : 0LL;
            mod = ((id (*)(id, SEL, id))objc_msgSend)(mod, initSel, tid);
            if (mod) {
                objc_setAssociatedObject(mod, kBP27CE2HDirKey, @(dir), OBJC_ASSOCIATION_COPY_NONATOMIC);
                objc_setAssociatedObject(mod, kBP27CE2HExpKey, mmCopy, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                BP27_Log("livewm", @"filled nil CE root %lld->%lld with BP27ContinuousExposeToHomeModifier (dir=%lld init=%.2fms)",
                         fromM, toM, dir, (CACurrentMediaTime() - t0) * 1000.0);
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
                SEL hrSel = NSSelectorFromString(@"handleWithReason:");
                if (event && [event respondsToSelector:hrSel]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(event, hrSel, @"BP27TapOutside");
                }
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
    if (gLastIconZoomStart > 0.0 && (CFAbsoluteTimeGetCurrent() - gLastIconZoomStart) < 0.25 &&
        frame.origin.x >= -10.0 && frame.origin.x < 1200.0 && gIconZoomOpLogs < 24) {
        gIconZoomOpLogs++;
        CALayer *pres = container.layer.presentationLayer;
        double mSc = container.layer.transform.m11;
        double pSc = pres ? pres.transform.m11 : -1.0;
        double pOp = pres ? pres.opacity : -1.0;
        BP27_DebugLog("izdiag", @"vcLay dt=%.0fms a=%.2f pOp=%.2f mSc=%.2f pSc=%.2f f=%.0f,%.0f %.0fx%.0f keys=%@",
                 (CFAbsoluteTimeGetCurrent() - gLastIconZoomStart) * 1000.0,
                 container.alpha, pOp, mSc, pSc,
                 frame.origin.x, frame.origin.y, frame.size.width, frame.size.height,
                 container.layer.animationKeys ?: @[]);
    }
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

static id bp27_window_scene_for_svc(id svc) {
    if (!svc) return nil;
    if ([svc isKindOfClass:[UIViewController class]]) {
        UIViewController *vc = (UIViewController *)svc;
        if (vc.isViewLoaded && vc.view.window && vc.view.window.windowScene) {
            return vc.view.window.windowScene;
        }
    }
    SEL wsSel = NSSelectorFromString(@"_windowScene");
    return [svc respondsToSelector:wsSel] ? ((id (*)(id, SEL))objc_msgSend)(svc, wsSel) : nil;
}

static NSString *bp27_bundle_id_for_entity(id entity) {
    if (!entity || ![entity respondsToSelector:@selector(sceneHandle)]) return nil;
    id sh = ((id (*)(id, SEL))objc_msgSend)(entity, @selector(sceneHandle));
    if (!sh || ![sh respondsToSelector:@selector(application)]) return nil;
    id app = ((id (*)(id, SEL))objc_msgSend)(sh, @selector(application));
    if (!app || ![app respondsToSelector:@selector(bundleIdentifier)]) return nil;
    id bid = ((id (*)(id, SEL))objc_msgSend)(app, @selector(bundleIdentifier));
    return [bid isKindOfClass:[NSString class]] ? bid : nil;
}

static BOOL bp27_request_unzoom_rect(id svc, NSString *bid) {
    if (!svc || ![svc respondsToSelector:@selector(sceneHandle)]) return NO;
    id handle = ((id (*)(id, SEL))objc_msgSend)(svc, @selector(sceneHandle));
    Class wsCls = objc_getClass("SBWorkspace");
    Class entCls = objc_getClass("SBDeviceApplicationSceneEntity");
    if (!handle || !wsCls || !entCls || ![wsCls respondsToSelector:@selector(mainWorkspace)]) return NO;
    id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(mainWorkspace));
    SEL initEnt = NSSelectorFromString(@"initWithApplicationSceneHandle:");
    SEL reqSel = NSSelectorFromString(@"requestTransitionWithOptions:displayConfiguration:builder:validator:");
    if (!ws || ![ws respondsToSelector:reqSel]) return NO;
    id ent = [entCls alloc];
    if (![ent respondsToSelector:initEnt]) return NO;
    ent = ((id (*)(id, SEL, id))objc_msgSend)(ent, initEnt, handle);
    if (!ent) return NO;
    CGSize normSize = CGSizeMake(0.76, 0.72);
    CGPoint normCenter = CGPointMake(0.50, 0.48);
    NSValue *saved = bid ? gSavedFloatingNormRects[bid] : nil;
    if (saved) {
        CGRect r = [saved CGRectValue];
        if (r.origin.x >= 0.25 && r.origin.x <= 0.84 && r.origin.y >= 0.25 && r.origin.y <= 0.84) {
            normSize = CGSizeMake(r.origin.x, r.origin.y);
            normCenter = CGPointMake(MIN(0.85, MAX(0.15, r.size.width)),
                                     MIN(0.85, MAX(0.15, r.size.height)));
        }
    }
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
    BP27_DebugLog("zoomdiag", @"direct SBWorkspace Unzoom bid=%@ -> normSz=%.2fx%.2f ctr=%.2f,%.2f",
             bid ?: @"?", normSize.width, normSize.height, normCenter.x, normCenter.y);
    return YES;
}

// Multi-window Zoom stage sync (ZOOM-MULTIWINDOW-0.7.8 / g3c_stagesync) + symmetric
// Full Screen <-> Floating Zoom/Unzoom toggle (27.3.1 toggleFullScreenDisplayItem:).
static void bp27_medusaHandleAction(id self, SEL _cmd, id affordanceVC, long long actionType, unsigned long long source) {
    double prevUntil = tBP27ZoomSyncUntil;
    void *prevVC = tBP27ZoomSyncSceneVC;
    BOOL prevForceUnzoom = tBP27ZoomForceUnzoom;
    if (BP27_SwitchEnabled("window_manager") && actionType == 9 && BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        tBP27ZoomSyncUntil = CFAbsoluteTimeGetCurrent() + 1.5;
        tBP27ZoomSyncSceneVC = (__bridge void *)self;
        tBP27ZoomForceUnzoom = NO;
        if ([self isKindOfClass:[UIViewController class]]) {
            UIViewController *svc = (UIViewController *)self;
            if (svc.isViewLoaded && svc.view.window) {
                UIWindow *win = svc.view.window;
                CGRect cur = [svc.view convertRect:svc.view.bounds toView:win];
                CGSize ws = win.bounds.size;
                if (ws.width > 100.0 && ws.height > 100.0) {
                    BOOL isVisuallyFull = (cur.size.width >= ws.width - 10.0 && cur.size.height >= ws.height - 40.0);
                    tBP27ZoomForceUnzoom = isVisuallyFull;
                    NSString *bid = bp27_bundle_id_for_entity(self);
                    if (!isVisuallyFull && bid.length > 0 && cur.size.width >= 200.0 && cur.size.height >= 200.0) {
                        if (!gSavedFloatingNormRects) gSavedFloatingNormRects = [NSMutableDictionary dictionary];
                        CGRect norm = CGRectMake(cur.size.width / ws.width,
                                                 cur.size.height / ws.height,
                                                 CGRectGetMidX(cur) / ws.width,
                                                 CGRectGetMidY(cur) / ws.height);
                        gSavedFloatingNormRects[bid] = [NSValue valueWithCGRect:norm];
                    }
                    BP27_DebugLog("zoomdiag", @"medusaHA9 bid=%@ cur=%.0f,%.0f %.0fx%.0f win=%.0fx%.0f forceUnzoom=%d",
                             bid ?: @"?", cur.origin.x, cur.origin.y, cur.size.width, cur.size.height,
                             ws.width, ws.height, isVisuallyFull ? 1 : 0);
                    if (isVisuallyFull && bp27_request_unzoom_rect(self, bid)) {
                        tBP27ZoomSyncUntil = prevUntil;
                        tBP27ZoomSyncSceneVC = prevVC;
                        tBP27ZoomForceUnzoom = prevForceUnzoom;
                        return;
                    }
                }
            }
        }
    }
    @try {
        if (gOrigMedusaHandleAction) {
            ((void (*)(id, SEL, id, long long, unsigned long long))gOrigMedusaHandleAction)(self, _cmd, affordanceVC, actionType, source);
        }
    } @finally {
        tBP27ZoomSyncUntil = prevUntil;
        tBP27ZoomSyncSceneVC = prevVC;
        tBP27ZoomForceUnzoom = prevForceUnzoom;
    }
}

static void bp27_ctxSetReqAttrs(id self, SEL _cmd, id attrs, id entity) {
    id effAttrs = attrs;
    BOOL inZoom = (BP27_SwitchEnabled("window_manager") && attrs && entity &&
                   CFAbsoluteTimeGetCurrent() <= tBP27ZoomSyncUntil && tBP27ZoomSyncSceneVC);
    if (inZoom && BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        long long reqPol = [attrs respondsToSelector:@selector(sizingPolicy)]
            ? ((long long (*)(id, SEL))objc_msgSend)(attrs, @selector(sizingPolicy)) : -1;
        if (tBP27ZoomForceUnzoom && reqPol != 0) {
            SEL modPol = NSSelectorFromString(@"attributesByModifyingSizingPolicy:");
            SEL modSC = NSSelectorFromString(@"attributesByModifyingSize:center:");
            if ([effAttrs respondsToSelector:modPol]) {
                effAttrs = ((id (*)(id, SEL, long long))objc_msgSend)(effAttrs, modPol, 0LL);
            }
            NSString *bid = bp27_bundle_id_for_entity(entity);
            CGSize normSize = CGSizeMake(0.84, 0.80);
            CGPoint normCenter = CGPointMake(0.50, 0.50);
            NSValue *saved = bid ? gSavedFloatingNormRects[bid] : nil;
            if (saved) {
                CGRect r = [saved CGRectValue];
                if (r.origin.x >= 0.25 && r.origin.x <= 0.94 && r.origin.y >= 0.25 && r.origin.y <= 0.92) {
                    normSize = CGSizeMake(r.origin.x, r.origin.y);
                    normCenter = CGPointMake(MIN(0.85, MAX(0.15, r.size.width)),
                                             MIN(0.85, MAX(0.15, r.size.height)));
                }
            }
            if ([effAttrs respondsToSelector:modSC]) {
                effAttrs = ((id (*)(id, SEL, CGSize, CGPoint))objc_msgSend)(effAttrs, modSC, normSize, normCenter);
            }
            BP27_DebugLog("zoomdiag", @"override Zoom->Unzoom bid=%@ reqPol %lld->0 normSz=%.2fx%.2f ctr=%.2f,%.2f",
                     bid ?: @"?", reqPol, normSize.width, normSize.height, normCenter.x, normCenter.y);
        } else {
            BP27_DebugLog("zoomdiag", @"ctxSetReqAttrs reqPol=%lld forceUnzoom=%d entity=%@",
                     reqPol, tBP27ZoomForceUnzoom ? 1 : 0, NSStringFromClass(object_getClass(entity)));
        }
    }
    if (gOrigCtxSetReqAttrs) {
        ((void (*)(id, SEL, id, id))gOrigCtxSetReqAttrs)(self, _cmd, effAttrs, entity);
    }
    if (!inZoom) return;
    tBP27ZoomSyncUntil = 0.0;
    id svc = (__bridge id)tBP27ZoomSyncSceneVC;
    tBP27ZoomSyncSceneVC = NULL;
    tBP27ZoomForceUnzoom = NO;
    SEL scSel = @selector(switcherController);
    SEL lsSel = @selector(layoutState);
    SEL alSel = @selector(appLayout);
    SEL shSel = @selector(sceneHandle);
    SEL diSel = NSSelectorFromString(@"displayItemRepresentation");
    SEL modSel = NSSelectorFromString(@"appLayoutByModifyingLayoutAttributes:forItem:");
    if (![entity respondsToSelector:shSel]) return;
    id ws = bp27_window_scene_for_svc(svc);
    id sc = (ws && [ws respondsToSelector:scSel]) ? ((id (*)(id, SEL))objc_msgSend)(ws, scSel) : nil;
    id ls = (sc && [sc respondsToSelector:lsSel]) ? ((id (*)(id, SEL))objc_msgSend)(sc, lsSel) : nil;
    id shown = (ls && [ls respondsToSelector:alSel]) ? ((id (*)(id, SEL))objc_msgSend)(ls, alSel) : nil;
    if (!shown || ![shown respondsToSelector:@selector(leafAppLayouts)] || ![shown respondsToSelector:modSel]) return;
    NSArray *leaves = ((NSArray *(*)(id, SEL))objc_msgSend)(shown, @selector(leafAppLayouts));
    if (![leaves isKindOfClass:[NSArray class]] || leaves.count <= 1) return;
    id sh = ((id (*)(id, SEL))objc_msgSend)(entity, shSel);
    id di = (sh && [sh respondsToSelector:diSel]) ? ((id (*)(id, SEL))objc_msgSend)(sh, diSel) : nil;
    if (di) {
        (void)((id (*)(id, SEL, id, id))objc_msgSend)(shown, modSel, effAttrs, di);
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

    Class overlapModelCls = objc_getClass("SBChamoisOverlappingModel");
    if (overlapModelCls) {
        SEL sModBlk = NSSelectorFromString(@"modelByModifyingModelWithBlock:");
        if (class_getInstanceMethod(overlapModelCls, sModBlk)) {
            BP27_ReplaceMethod(overlapModelCls, sModBlk, (IMP)bp27_modelByModifyingModelWithBlock, "@@:@?", &gOrigModelByModifyingBlock);
            BP27_Log("livewm", @"hooked SBChamoisOverlappingModel modelByModifyingModelWithBlock: (0x1c611b6ec right-edge pin fix)");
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
        SEL sPrefStrip = NSSelectorFromString(@"prefersStripHidden");
        if (class_getInstanceMethod(fsvc, sPrefStrip)) {
            BP27_ReplaceMethod(fsvc, sPrefStrip, (IMP)bp27_fsvcPrefersStripHidden, "B@:", &gOrigFSVCPrefersStripHidden);
            BP27_Log("livewm", @"hooked SBFluidSwitcherViewController prefersStripHidden (27.3.1 Portrait strip toggle parity)");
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
        BP27_Log("livewm", @"hooked SBFullScreenToHomeIconZoomSwitcherModifier homeScreenBackdropBlurProgress (open/close blur flash fix)");
        SEL sOp = NSSelectorFromString(@"opacityForLayoutRole:inAppLayout:atIndex:");
        if (class_getInstanceMethod(iconZoom, sOp)) {
            BP27_ReplaceMethod(iconZoom, sOp, (IMP)bp27_iconZoomOpacity, "d@:q@Q", &gOrigIconZoomOpacity);
            BP27_Log("livewm", @"hooked SBFullScreenToHomeIconZoomSwitcherModifier opacityForLayoutRole: (1-frame open flash fix)");
        }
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

    Class ceSwToApp = objc_getClass("SBContinuousExposeSwitcherToAppModifier");
    if (ceSwToApp) {
        gCESwToAppSuper = class_getSuperclass(ceSwToApp);
        SEL sWB = @selector(transitionWillBegin);
        if (bp27_class_has_own_sel(ceSwToApp, sWB)) BP27_ReplaceMethod(ceSwToApp, sWB, (IMP)bp27_ceSwToApp_transitionWillBegin, "@@:", &gOrigCESwToAppWillBegin);
        else class_addMethod(ceSwToApp, sWB, (IMP)bp27_ceSwToApp_transitionWillBegin, "@@:");

        SEL sFr = @selector(frameForIndex:);
        if (bp27_class_has_own_sel(ceSwToApp, sFr)) BP27_ReplaceMethod(ceSwToApp, sFr, (IMP)bp27_ceSwToApp_frameForIndex, "{CGRect={CGPoint=dd}{CGSize=dd}}@:Q", &gOrigCESwToAppFrame);
        else class_addMethod(ceSwToApp, sFr, (IMP)bp27_ceSwToApp_frameForIndex, "{CGRect={CGPoint=dd}{CGSize=dd}}@:Q");

        SEL sSc = @selector(scaleForIndex:);
        if (bp27_class_has_own_sel(ceSwToApp, sSc)) BP27_ReplaceMethod(ceSwToApp, sSc, (IMP)bp27_ceSwToApp_scaleForIndex, "d@:Q", &gOrigCESwToAppScale);
        else class_addMethod(ceSwToApp, sSc, (IMP)bp27_ceSwToApp_scaleForIndex, "d@:Q");

        SEL sOp = NSSelectorFromString(@"opacityForLayoutRole:inAppLayout:atIndex:");
        if (bp27_class_has_own_sel(ceSwToApp, sOp)) BP27_ReplaceMethod(ceSwToApp, sOp, (IMP)bp27_ceSwToApp_opacityForRole, "d@:q@Q", &gOrigCESwToAppOpacity);
        else class_addMethod(ceSwToApp, sOp, (IMP)bp27_ceSwToApp_opacityForRole, "d@:q@Q");

        SEL sHA = NSSelectorFromString(@"homeScreenAlpha");
        if (bp27_class_has_own_sel(ceSwToApp, sHA)) BP27_ReplaceMethod(ceSwToApp, sHA, (IMP)bp27_ceSwToApp_hsAlpha, "d@:", &gOrigCESwToAppHSAlpha);
        else class_addMethod(ceSwToApp, sHA, (IMP)bp27_ceSwToApp_hsAlpha, "d@:");

        SEL sHB = NSSelectorFromString(@"homeScreenBackdropBlurProgress");
        if (bp27_class_has_own_sel(ceSwToApp, sHB)) BP27_ReplaceMethod(ceSwToApp, sHB, (IMP)bp27_ceSwToApp_hsBlur, "d@:", &gOrigCESwToAppHSBlur);
        else class_addMethod(ceSwToApp, sHB, (IMP)bp27_ceSwToApp_hsBlur, "d@:");

        BP27_Log("livewm", @"hooked SBContinuousExposeSwitcherToAppModifier phase-1 hold + transitionWillBegin (27.3.1 #109/#117 grid flash fix)");
    }

    Class ceApp2App = objc_getClass("SBContinuousExposeAppToAppModifier");
    if (ceApp2App && bp27_class_has_own_sel(ceApp2App, @selector(transitionWillBegin))) {
        BP27_ReplaceMethod(ceApp2App, @selector(transitionWillBegin), (IMP)bp27_ceApp2App_transitionWillBegin, "@@:", &gOrigCEApp2AppWillBegin);
        BP27_Log("livewm", @"hooked SBContinuousExposeAppToAppModifier transitionWillBegin (0x1e,um=2 drop flash guard)");
    }

    Class fsPeek = objc_getClass("SBFullScreenToPeekSwitcherModifier");
    if (fsPeek && bp27_class_has_own_sel(fsPeek, @selector(transitionWillBegin))) {
        gFSPeekSuper = class_getSuperclass(fsPeek);
        BP27_ReplaceMethod(fsPeek, @selector(transitionWillBegin), (IMP)bp27_fsPeek_transitionWillBegin, "@@:", &gOrigFSPeekWillBegin);
        BP27_Log("livewm", @"hooked SBFullScreenToPeekSwitcherModifier transitionWillBegin (replaced um=4 with 0x1e,um=2)");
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
        SEL sBT = NSSelectorFromString(@"homeScreenBackdropBlurType");
        if (bp27_class_has_own_sel(ceSw, sBT)) {
            BP27_ReplaceMethod(ceSw, sBT, (IMP)bp27_ceAppSw_blurType, "q@:", &gOrigCEAppSwBlurType);
            BP27_Log("livewm", @"hooked SBAppSwitcherContinuousExposeSwitcherModifier homeScreenBackdropBlurType (pre-warmed live backdrop=3)");
        }
    }

    // Fix 3: Defer homeScreenBackdropBlurType=1 during CE2H dir==0 animated blur-out (prevents #046 sharp Home flash & 96ms rebuild stall).
    Class coordCls = objc_getClass("SBMainSwitcherControllerCoordinator");
    if (coordCls) {
        SEL sHSB = NSSelectorFromString(@"switcherContentController:setHomeScreenBackdropBlurProgress:withAnimationMode:completion:");
        SEL sHST = NSSelectorFromString(@"switcherContentController:setHomeScreenBackdropBlurType:");
        if (bp27_class_has_own_sel(coordCls, sHSB))
            BP27_ReplaceMethod(coordCls, sHSB, (IMP)bp27_coord_setHSBlur, "v@:@dq@?", &gOrigCoordSetHSBlur);
        if (bp27_class_has_own_sel(coordCls, sHST))
            BP27_ReplaceMethod(coordCls, sHST, (IMP)bp27_coord_setHSBlurType, "v@:@q", &gOrigCoordSetHSBlurType);
        BP27_Log("livewm", @"hooked SBMainSwitcherControllerCoordinator backdrop blurType deferral (CE2H #046 flash fix)");
    }

    // Fix 1: 27.3.1 anchor-normalized drag frame (prevents 1-2 frame upward jump on drag release).
    Class dragCls = objc_getClass("SBContinuousExposeWindowDragSwitcherModifier");
    if (dragCls) {
        SEL sAP = NSSelectorFromString(@"anchorPointForIndex:");
        SEL sFr = NSSelectorFromString(@"frameForIndex:");
        if (bp27_class_has_own_sel(dragCls, sAP))
            BP27_ReplaceMethod(dragCls, sAP, (IMP)bp27_drag_anchorPointForIndex, "{CGPoint=dd}@:Q", &gOrigDragAnchorPoint);
        if (bp27_class_has_own_sel(dragCls, sFr))
            BP27_ReplaceMethod(dragCls, sFr, (IMP)bp27_drag_frameForIndex, "{CGRect={CGPoint=dd}{CGSize=dd}}@:Q", &gOrigDragFrame);
        BP27_Log("livewm", @"hooked SBContinuousExposeWindowDragSwitcherModifier anchorPoint/frameForIndex: (27.3.1 drag-jump fix)");
    }

    // Fix 2: Match 27.3.1 removing hiddenContentStatusBarPartsForLayoutRole:inAppLayout: (0xa override).
    Class fsCE = objc_getClass("SBFullScreenContinuousExposeSwitcherModifier");
    if (fsCE) {
        SEL sHid = NSSelectorFromString(@"hiddenContentStatusBarPartsForLayoutRole:inAppLayout:");
        if (bp27_class_has_own_sel(fsCE, sHid)) {
            BP27_ReplaceMethod(fsCE, sHid, (IMP)bp27_fs_hiddenContentStatusBarParts, "Q@:q@", &gOrigFSHiddenSBParts);
            BP27_Log("livewm", @"hooked SBFullScreenContinuousExposeSwitcherModifier hiddenContentStatusBarPartsForLayoutRole: (status bar visibility fix)");
        }
        SEL sAP = @selector(anchorPointForIndex:);
        if (bp27_class_has_own_sel(fsCE, sAP))
            BP27_ReplaceMethod(fsCE, sAP, (IMP)bp27_fsCE_anchorPointForIndex, "{CGPoint=dd}@:Q", &gOrigFSCEAnchorPoint);
        SEL sFr = @selector(frameForIndex:);
        if (bp27_class_has_own_sel(fsCE, sFr))
            BP27_ReplaceMethod(fsCE, sFr, (IMP)bp27_fsCE_frameForIndex, "{CGRect={CGPoint=dd}{CGSize=dd}}@:Q", &gOrigFSCEFrame);
        SEL sSc = @selector(scaleForIndex:);
        if (bp27_class_has_own_sel(fsCE, sSc))
            BP27_ReplaceMethod(fsCE, sSc, (IMP)bp27_fsCE_scaleForIndex, "d@:Q", &gOrigFSCEScale);
        SEL sCR = NSSelectorFromString(@"cornerRadiiForIndex:");
        if (bp27_class_has_own_sel(fsCE, sCR))
            BP27_ReplaceMethod(fsCE, sCR, (IMP)bp27_fsCE_cornerRadiiForIndex, "{UIRectCornerRadii=dddd}@:Q", &gOrigFSCECornerRadii);
        SEL sWG = NSSelectorFromString(@"wallpaperGradientAttributesForIndex:");
        if (bp27_class_has_own_sel(fsCE, sWG))
            BP27_ReplaceMethod(fsCE, sWG, (IMP)bp27_fsCE_wallpaperGradForIndex, "{SBSwitcherGradientWallpaperAttributes=dd}@:Q", &gOrigFSCEWallpaperGrad);
        SEL sWD = NSSelectorFromString(@"_wallpaperDimmingForIndex:");
        if (bp27_class_has_own_sel(fsCE, sWD))
            BP27_ReplaceMethod(fsCE, sWD, (IMP)bp27_fsCE_wallpaperDimForIndex, "d@:Q", &gOrigFSCEWallpaperDim);
        SEL sTI = NSSelectorFromString(@"titleAndIconOpacityForIndex:");
        if (bp27_class_has_own_sel(fsCE, sTI))
            BP27_ReplaceMethod(fsCE, sTI, (IMP)bp27_fsCE_titleIconOpacityForIndex, "d@:Q", &gOrigFSCETitleIconOpacity);
        BP27_Log("livewm", @"hooked SBFullScreenContinuousExposeSwitcherModifier 7/7 *ForIndex: NSNotFound guards");
    }
    Class ceCB = objc_getClass("SBContinuousExposeCrossblurModifier");
    if (ceCB) {
        SEL sAP = @selector(anchorPointForIndex:);
        if (bp27_class_has_own_sel(ceCB, sAP))
            BP27_ReplaceMethod(ceCB, sAP, (IMP)bp27_ceCrossblur_anchorPointForIndex, "{CGPoint=dd}@:Q", &gOrigCECrossblurAnchorPoint);
        SEL sFr = @selector(frameForIndex:);
        if (bp27_class_has_own_sel(ceCB, sFr))
            BP27_ReplaceMethod(ceCB, sFr, (IMP)bp27_ceCrossblur_frameForIndex, "{CGRect={CGPoint=dd}{CGSize=dd}}@:Q", &gOrigCECrossblurFrame);
        SEL sSc = @selector(scaleForIndex:);
        if (bp27_class_has_own_sel(ceCB, sSc))
            BP27_ReplaceMethod(ceCB, sSc, (IMP)bp27_ceCrossblur_scaleForIndex, "d@:Q", &gOrigCECrossblurScale);
        SEL sCR = NSSelectorFromString(@"cornerRadiiForIndex:");
        if (bp27_class_has_own_sel(ceCB, sCR))
            BP27_ReplaceMethod(ceCB, sCR, (IMP)bp27_ceCrossblur_cornerRadiiForIndex, "{UIRectCornerRadii=dddd}@:Q", &gOrigCECrossblurCornerRadii);
        SEL sTI = NSSelectorFromString(@"titleAndIconOpacityForIndex:");
        if (bp27_class_has_own_sel(ceCB, sTI))
            BP27_ReplaceMethod(ceCB, sTI, (IMP)bp27_ceCrossblur_titleIconOpacityForIndex, "d@:Q", &gOrigCECrossblurTitleIconOpacity);
        BP27_Log("livewm", @"hooked SBContinuousExposeCrossblurModifier 5/5 *ForIndex: NSNotFound guards");
    }
    bp27_register_extra_guards_note();

    // Minimal 1-shot diagnostic in case Settings still returns empty validPartIdentifiers after Fix 2.
    Class sbViewCls = objc_getClass("SBMainDisplaySceneLayoutStatusBarView");
    if (sbViewCls) {
        SEL sVP = NSSelectorFromString(@"_validStatusBarPartIdentifiersForSceneWithIdentifier:");
        if (bp27_class_has_own_sel(sbViewCls, sVP)) {
            BP27_ReplaceMethod(sbViewCls, sVP, (IMP)bp27_sbValidPartIdentifiers, "@@:@", &gOrigSBValidParts);
        }
    }
    Class uisbCls = objc_getClass("_UIStatusBar");
    if (uisbCls) {
        SEL sEP = NSSelectorFromString(@"setEnabledPartIdentifiers:");
        if (bp27_class_has_own_sel(uisbCls, sEP)) {
            BP27_ReplaceMethod(uisbCls, sEP, (IMP)bp27_uisb_setEnabledParts, "v@:@", &gOrigUISBSetEnabledParts);
        } else if (class_getInstanceMethod(uisbCls, sEP)) {
            Class baseCls = class_getSuperclass(uisbCls);
            while (baseCls && !bp27_class_has_own_sel(baseCls, sEP)) baseCls = class_getSuperclass(baseCls);
            if (baseCls) BP27_ReplaceMethod(baseCls, sEP, (IMP)bp27_uisb_setEnabledParts, "v@:@", &gOrigUISBSetEnabledParts);
        }
        BP27_Log("livewm", @"hooked _UIStatusBar setEnabledPartIdentifiers: (full-width Settings status bar fix)");
    }

    int tok = 0;
    notify_register_dispatch("com.infernowolf19.backport27.windowing_mode_changed", &tok, dispatch_get_main_queue(), ^(int token) {
        (void)token;
        bp27_poke_switcher_defaults();
    });
    [[NSNotificationCenter defaultCenter] addObserverForName:@"SBFloatingDockControllerFrameDidChangeNotification"
                                                      object:nil queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        if (!BP27_SwitchEnabled("window_manager")) return;
        id fv = note.userInfo[@"SBFloatingDockControllerFrame"];
        if (fv && [fv respondsToSelector:@selector(CGRectValue)]) {
            CGRect r = [fv CGRectValue];
            BP27_DebugLog("dockdiag", @"dockFrame=%.0f,%.0f %.0fx%.0f dtIz=%.0fms",
                     r.origin.x, r.origin.y, r.size.width, r.size.height,
                     gLastIconZoomStart > 0 ? (CFAbsoluteTimeGetCurrent() - gLastIconZoomStart) * 1000.0 : -1.0);
        }
    }];
    [[NSNotificationCenter defaultCenter] addObserverForName:@"SBFloatingDockControllerHeightDidChangeNotification"
                                                      object:nil queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        if (!BP27_SwitchEnabled("window_manager")) return;
        BP27_DebugLog("dockdiag", @"dockHeight=%@ dtIz=%.0fms",
                 note.userInfo[@"SBFloatingDockControllerHeight"] ?: note.userInfo,
                 gLastIconZoomStart > 0 ? (CFAbsoluteTimeGetCurrent() - gLastIconZoomStart) * 1000.0 : -1.0);
    }];
}
