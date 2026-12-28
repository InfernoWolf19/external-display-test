// BP27DisplayProvider.m - Registers the Extended Display controller provider on iPadOS 16.0 (20A8372).
// Build 20A8372 still ships the full SBSystemShellExtended* stack, but -[SpringBoard _completeStartupAfterMainSceneConnect:]
// omits registering SBSceneHostingDisplayControllerProvider. This cleanly restores registration before other
// providers so an already-connected external display is claimed immediately on boot.
// Zero double-retain leaks (fixes Backport162 EDE.x L6). Zero singletons called from constructor.

#import "Compat/BP27Compat.h"
#import "Display/BP27DisplaySlice.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>

static id gExtendedProvider;
static id gResolverFactory;
static id gPolicyFactory;
static BOOL gInstalling;
static IMP gOrigRegisterProvider;
static IMP gOrigCompleteStartup;

static id bp27_app_instance(void) {
    Class sbCls = objc_getClass("SpringBoard");
    if (!sbCls) return nil;
    id app = [UIApplication sharedApplication];
    return [app isKindOfClass:sbCls] ? app : nil;
}

static BOOL bp27_install_provider(id sb, BOOL early) {
    if (!BP27_SwitchEnabled("display_provider")) return YES;
    if (!sb) sb = bp27_app_instance();
    if (!sb) return NO;
    if (gExtendedProvider || BP27_GetObjIvar(sb, "_extendedDisplayControllerProvider")) {
        return YES;
    }

    Class Provider = objc_getClass("SBSceneHostingDisplayControllerProvider");
    Class ResFact  = objc_getClass("SBSystemShellExtendedDisplayResolverFactory");
    Class PolFact  = objc_getClass("SBSystemShellExtendedDisplayControllerPolicyFactory");
    Class Registry = objc_getClass("SBDisplayTransformerRegistry");
    Class Queue    = objc_getClass("FBWorkspaceEventQueue");
    Class SceneMgr = objc_getClass("FBSceneManager");
    Class Defaults = objc_getClass("SBDefaults");
    Class Domain   = objc_getClass("SBExternalDisplaySettingsDomain");
    if (!Provider || !ResFact || !PolFact || !Registry || !Queue || !SceneMgr || !Defaults || !Domain) {
        BP27_Anomaly("display", @"missing extended display classes; cannot register provider");
        return YES;
    }

    id displayManager = BP27_GetObjIvar(sb, "_displayManager");
    id service        = BP27_GetObjIvar(sb, "_externalDisplayService");
    id pointerMgr     = BP27_GetObjIvar(sb, "_mousePointerManager");
    if (!displayManager || !service || !pointerMgr) {
        return NO;
    }

    @try {
        id localDefs   = [Defaults respondsToSelector:@selector(localDefaults)]
            ? ((id (*)(id, SEL))objc_msgSend)(Defaults, @selector(localDefaults))
            : nil;
        id extDefaults = localDefs && [localDefs respondsToSelector:@selector(externalDisplayDefaults)]
            ? ((id (*)(id, SEL))objc_msgSend)(localDefs, @selector(externalDisplayDefaults))
            : nil;
        id fbSceneMgr  = ((id (*)(id, SEL))objc_msgSend)(SceneMgr, NSSelectorFromString(@"sharedInstance"));
        id eventQueue  = ((id (*)(id, SEL))objc_msgSend)(Queue, NSSelectorFromString(@"sharedInstance"));
        id reg         = ((id (*)(id, SEL))objc_msgSend)(Registry, NSSelectorFromString(@"sharedInstance"));
        id rootSets    = ((id (*)(id, SEL))objc_msgSend)(Domain, NSSelectorFromString(@"rootSettings"));
        id availSets   = rootSets ? ((id (*)(id, SEL))objc_msgSend)(rootSets, NSSelectorFromString(@"availabilitySettings")) : nil;
        if (!extDefaults || !fbSceneMgr || !eventQueue || !reg || !availSets) {
            return NO;
        }

        gInstalling = YES;
        id resFactory = ((id (*)(id, SEL))objc_msgSend)([ResFact alloc], NSSelectorFromString(@"init"));
        id polFactory = ((id (*)(id, SEL, id, id, id, id, id))objc_msgSend)(
            [PolFact alloc],
            NSSelectorFromString(@"initWithExternalDisplayService:externalDisplayDefaults:mousePointerManager:runtimeAvailabilitySettings:sceneManager:"),
            service, extDefaults, pointerMgr, availSets, fbSceneMgr);
        if (!resFactory || !polFactory) {
            BP27_Anomaly("display", @"failed to create extended display factories");
            return YES;
        }
        id provider = ((id (*)(id, SEL, id, id, id, id, id))objc_msgSend)(
            [Provider alloc],
            NSSelectorFromString(@"initWithTransformerRegistry:displayManager:workspaceEventQueue:displayModeResolverFactory:policyFactory:"),
            reg, displayManager, eventQueue, resFactory, polFactory);
        if (!provider) {
            BP27_Anomaly("display", @"failed to allocate SBSceneHostingDisplayControllerProvider");
            return YES;
        }
        gResolverFactory = resFactory;
        gPolicyFactory = polFactory;
        gExtendedProvider = provider; // keeps strong reference backing _extendedDisplayControllerProvider
        BP27_SetObjIvar(sb, "_extendedDisplayControllerProvider", provider);
        ((void (*)(id, SEL, id))objc_msgSend)(displayManager, NSSelectorFromString(@"registerDisplayControllerProvider:"), provider);
        BP27_Log("display", @"registered extended display controller provider (%s)", early ? "early" : "late");
        return YES;
    } @catch (NSException *ex) {
        BP27_Anomaly("display", @"exception registering provider: %@", ex);
        return YES;
    } @finally {
        gInstalling = NO;
    }
}

static void bp27_hook_registerProvider(id self, SEL _cmd, id provider) {
    if (!gInstalling && !gExtendedProvider && BP27_SwitchEnabled("display_provider")) {
        id sb = bp27_app_instance();
        if (sb && BP27_GetObjIvar(sb, "_displayManager") == self) {
            (void)bp27_install_provider(sb, YES);
        }
    }
    ((void (*)(id, SEL, id))gOrigRegisterProvider)(self, _cmd, provider);
}

static void bp27_retry_late(id sb, int remaining) {
    if (bp27_install_provider(sb, NO) || remaining <= 0) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        bp27_retry_late(sb, remaining - 1);
    });
}

static void bp27_hook_completeStartup(id self, SEL _cmd, id arg) {
    ((void (*)(id, SEL, id))gOrigCompleteStartup)(self, _cmd, arg);
    if (!gExtendedProvider && BP27_SwitchEnabled("display_provider")) {
        bp27_retry_late(self, 40);
    }
}

void BP27_RegisterDisplayProvider(void) {
    Class dmCls = objc_getClass("SBDisplayManager");
    if (dmCls) {
        BP27_ReplaceMethod(dmCls, NSSelectorFromString(@"registerDisplayControllerProvider:"),
                           (IMP)bp27_hook_registerProvider, "v@:@", &gOrigRegisterProvider);
    }
    Class sbCls = objc_getClass("SpringBoard");
    if (sbCls) {
        BP27_ReplaceMethod(sbCls, NSSelectorFromString(@"_completeStartupAfterMainSceneConnect:"),
                           (IMP)bp27_hook_completeStartup, "v@:@", &gOrigCompleteStartup);
    }
}
