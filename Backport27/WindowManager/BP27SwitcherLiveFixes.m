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
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <notify.h>

extern BP27FlexibleWindowingAutoLayoutController *BP27_SharedLayoutController(void);

static IMP gOrigPreferStripHidden;
static IMP gOrigPreferDockHidden;
static IMP gOrigAllowTrueMax;
static IMP gOrigRejectDrops;
static IMP gOrigMaxAppsOnStage;
static IMP gOrigLayoutAttrs;
static IMP gOrigModelForPreferred;
static IMP gOrigChamoisEverEnabled;
static IMP gOrigSetupLiveOverlay;
static IMP gOrigSnapSceneEntity;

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
    if (BP27_SwitchEnabled("window_manager") && BP27_CurrentLiveMode() == BP27WindowingModeWindowed) {
        return YES;
    }
    return ((BOOL (*)(id, SEL, id, long long))gOrigPreferStripHidden)(self, _cmd, windowScene, orientation);
}

static BOOL bp27_shouldPreferDockHidden(id self, SEL _cmd, id windowScene) {
    if (BP27_SwitchEnabled("window_manager") && BP27_CurrentLiveMode() == BP27WindowingModeWindowed) {
        return YES;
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

// Verified against 16.0 dsc160 _SBLayoutRoleMaskAppLayout (0x1c63e7f5c = 0x3f6 -> roles 1,2,4,5,6,7,8,9):
// 7 non-center stage roles (1,2,5,6,7,8,9) are natively valid in 16.0, whereas 27.3.1 removed the 4-app cap.
static unsigned long long bp27_maxAppsOnStage(id self, SEL _cmd) {
    if (BP27_SwitchEnabled("window_manager") && BP27_CurrentLiveMode() == BP27WindowingModeWindowed) {
        return 7ULL;
    }
    return ((unsigned long long (*)(id, SEL))gOrigMaxAppsOnStage)(self, _cmd);
}

static id bp27_layoutAttrsForContainerBounds(id self, SEL _cmd,
                                            CGRect bounds, CGRect nativePixelBounds,
                                            long long orientation, double dockHeight,
                                            double statusBarHeight, BOOL requiresFullScreen,
                                            BOOL prefersStripHidden, BOOL prefersDockHidden,
                                            BOOL isEmbeddedDisplay) {
    if (BP27_SwitchEnabled("window_manager") && BP27_CurrentLiveMode() == BP27WindowingModeWindowed) {
        prefersStripHidden = YES;
        prefersDockHidden = YES;
    }
    return ((id (*)(id, SEL, CGRect, CGRect, long long, double, double, BOOL, BOOL, BOOL, BOOL))gOrigLayoutAttrs)(
        self, _cmd, bounds, nativePixelBounds, orientation, dockHeight,
        statusBarHeight, requiresFullScreen, prefersStripHidden, prefersDockHidden, isEmbeddedDisplay);
}

// LIVE bridge: feeds 16.0's real SBChamoisOverlappingController through our Unicorn-proven 27.3.1
// BP27FlexibleWindowingAutoLayoutController _stageAreaForBoundingBox: calculation in Windowed Apps mode.
static id bp27_modelForPreferredModel(id self, SEL _cmd, id preferredModel, CGRect initialStageFrame,
                                      id layoutAttributes, id draggingItem, id modelBeforeDragging) {
    if (BP27_SwitchEnabled("window_manager") && BP27_CurrentLiveMode() == BP27WindowingModeWindowed && preferredModel) {
        SEL boundsSel = @selector(containerBounds);
        if ([preferredModel respondsToSelector:boundsSel]) {
            CGRect container = ((CGRect (*)(id, SEL))objc_msgSend)(preferredModel, boundsSel);
            if (!CGRectIsEmpty(container)) {
                BP27WindowingConfig *cfg = [BP27WindowingConfig defaultConfigForContainerBounds:container screenScale:2.0];
                cfg.statusBarHeight = initialStageFrame.origin.y > 0.0 ? MIN(initialStageFrame.origin.y, 32.0) : 24.0;
                cfg.dockHeightWithPadding = 0.0;
                cfg.preferStripVisible = NO;
                cfg.preferDockVisible = NO;
                BP27FlexibleWindowingAutoLayoutController *ctl = BP27_SharedLayoutController();
                CGRect computed = [ctl stageAreaForBoundingBox:initialStageFrame
                                                 configuration:cfg
                                           effectiveStripWidth:0.0
                                                 slideOverItem:nil];
                if (!CGRectIsEmpty(computed)) {
                    BP27_DebugLog("livewm", @"Windowed stage expanded (%.0f,%.0f %.0fx%.0f) -> (%.0f,%.0f %.0fx%.0f)",
                                  initialStageFrame.origin.x, initialStageFrame.origin.y,
                                  initialStageFrame.size.width, initialStageFrame.size.height,
                                  computed.origin.x, computed.origin.y,
                                  computed.size.width, computed.size.height);
                    initialStageFrame = computed;
                }
            }
        }
    }
    return ((id (*)(id, SEL, id, CGRect, id, id, id))gOrigModelForPreferred)(
        self, _cmd, preferredModel, initialStageFrame, layoutAttributes, draggingItem, modelBeforeDragging);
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

// Fixes 16.0 disconnect crash (Backport162 G1D.x g1d_snapguard): guard nil/missing scene entity
// during snapshot cache lookup when migrating or disconnecting an external display.
static id bp27_snapSceneEntity(id self, SEL _cmd, id displayItem) {
    if (!displayItem) return nil;
    @try {
        return ((id (*)(id, SEL, id))gOrigSnapSceneEntity)(self, _cmd, displayItem);
    } @catch (NSException *ex) {
        BP27_Anomaly("livewm", @"guarded snapshot cache lookup exception: %@", ex.reason ?: ex.name);
        return nil;
    }
}

// Notifies SpringBoard's live BSDefaultObserver (SBSwitcherController._chamoisDefaultsObserver) so mode
// changes apply IMMEDIATELY with zero respring.
static void bp27_poke_switcher_defaults(void) {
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

void BP27_RegisterSwitcherLiveFixes(void) {
    Class chSettings = objc_getClass("SBSwitcherChamoisSettings");
    if (chSettings) {
        SEL sStrip = NSSelectorFromString(@"_shouldPreferStripHiddenForWindowScene:interfaceOrientation:");
        SEL sDock = NSSelectorFromString(@"_shouldPreferDockHiddenForWindowScene:");
        SEL sMax = NSSelectorFromString(@"allowTrueMaximizeForAllApps");
        SEL sRej = NSSelectorFromString(@"rejectDropsWhenStageIsFull");
        SEL sMaxApps = NSSelectorFromString(@"maximumNumberOfAppsOnStage");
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
        if (class_getInstanceMethod(chSettings, sLayout))
            BP27_ReplaceMethod(chSettings, sLayout, (IMP)bp27_layoutAttrsForContainerBounds,
                               "@@:{CGRect={CGPoint=dd}{CGSize=dd}}{CGRect={CGPoint=dd}{CGSize=dd}}qddBBBB",
                               &gOrigLayoutAttrs);
        BP27_Log("livewm", @"hooked SBSwitcherChamoisSettings (6 live selectors incl. 7-window cap proven from _SBLayoutRoleMaskAppLayout=0x3f6)");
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
            BP27_Log("livewm", @"hooked SBAppSwitcherSnapshotImageCache (disconnect crash guard)");
        }
    }

    int tok = 0;
    notify_register_dispatch("com.infernowolf19.backport27.windowing_mode_changed", &tok, dispatch_get_main_queue(), ^(int token) {
        (void)token;
        bp27_poke_switcher_defaults();
    });
}
