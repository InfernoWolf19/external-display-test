// BP27SystemUI.m - Slice 6 SystemUI integration in SpringBoard.
//   1. Bypasses 16.0's SBChamoisWindowingEverEnabled first-run education gate in Control Center's
//      lazy-loaded ContinuousExposeModule.bundle (matching iPadOS 27.3.1, where chamoisEverEnabled
//      no longer exists).
//   2. Logs SBAppSwitcherDefaults setChamoisWindowingEnabled: transitions when debug logging is enabled.
//   3. Listens for com.infernowolf19.backport27.respring and windowing_mode_changed Darwin notifications.
// Zero SpringBoard singletons touched inside constructors.

#import "Compat/BP27Compat.h"
#import "WindowControls/BP27WindowControls.h"
#import "WindowManager/BP27WindowingModeCoordinator.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <notify.h>
#include <string.h>

extern BP27WindowingModeCoordinator *BP27_SharedModeCoordinator(void);

static NSString *const kBP27ChamoisEnabledKey = @"SBChamoisWindowingEnabled";
static NSString *const kBP27MedusaEnabledKey = @"SBMedusaMultitaskingEnabled";

static IMP gOrigSetChamoisEnabled;
static IMP gOrigCCSetContinuousExposeEnabled;
static IMP gOrigCCIsEverEnabled;
static BOOL gCCHooked;

static void bp27_hook_setChamoisEnabled(id self, SEL _cmd, BOOL enabled) {
    if (BP27_SwitchEnabled("sm_direct")) {
        BP27_DebugLog("sysui", @"chamoisWindowingEnabled -> %d", enabled ? 1 : 0);
    }
    ((void (*)(id, SEL, BOOL))gOrigSetChamoisEnabled)(self, _cmd, enabled);
}

// 16.0 ContinuousExposeModule checks isContinuousExposeEverEnabled before writing SBChamoisWindowingEnabled.
// Returning YES prevents the UI from routing into the first-run SpringBoardEducation flow.
static BOOL bp27_cc_isEverEnabled(id self, SEL _cmd) {
    if (BP27_SwitchEnabled("smtoggle")) {
        return YES;
    }
    if (gOrigCCIsEverEnabled) {
        return ((BOOL (*)(id, SEL))gOrigCCIsEverEnabled)(self, _cmd);
    }
    return NO;
}

// Routes CC toggle through BP27WindowingModeCoordinator so turning Stage Manager ON always sets
// medusa=YES+chamois=YES (bypassing EverEnabled / SpringBoardEducation), and turning it OFF
// restores the user's previous non-stage mode (Windowed Apps or Off) cleanly without conflicts.
static void bp27_cc_setContinuousExposeEnabled(id self, SEL _cmd, BOOL enabled) {
    if (!BP27_SwitchEnabled("smtoggle")) {
        ((void (*)(id, SEL, BOOL))gOrigCCSetContinuousExposeEnabled)(self, _cmd, enabled);
        return;
    }
    SEL defaultsSel = NSSelectorFromString(@"_defaults");
    if (![self respondsToSelector:defaultsSel]) {
        ((void (*)(id, SEL, BOOL))gOrigCCSetContinuousExposeEnabled)(self, _cmd, enabled);
        return;
    }
    NSUserDefaults *defaults = ((NSUserDefaults *(*)(id, SEL))objc_msgSend)(self, defaultsSel);
    if (!defaults) {
        ((void (*)(id, SEL, BOOL))gOrigCCSetContinuousExposeEnabled)(self, _cmd, enabled);
        return;
    }
    BP27WindowingModeCoordinator *coord = BP27_SharedModeCoordinator();
    BOOL didApply = NO;
    BP27ModeResolution res = [coord toggleStageManagerEnabled:enabled externalDisplayConnected:NO didApply:&didApply];
    if (didApply) {
        [defaults setBool:res.medusaMultitaskingEnabled forKey:kBP27MedusaEnabledKey];
        [defaults setBool:res.chamoisWindowingEnabled forKey:kBP27ChamoisEnabledKey];
        notify_post("com.infernowolf19.backport27.windowing_mode_changed");
    }
    BP27_DebugLog("sysui", @"CC toggle(%d) -> mode=%@ (medusa=%d chamois=%d, education bypassed)",
                  enabled ? 1 : 0,
                  [BP27WindowingModeCoordinator displayNameForMode:res.mode],
                  res.medusaMultitaskingEnabled ? 1 : 0,
                  res.chamoisWindowingEnabled ? 1 : 0);
}

static void bp27_install_cc_hooks_if_ready(void) {
    @synchronized ([NSObject class]) {
        if (gCCHooked) return;
        Class ccCtrl = objc_getClass("SBContinuousExposeModuleController");
        if (!ccCtrl) return;
        SEL setSel = NSSelectorFromString(@"setContinuousExposeEnabled:");
        SEL everSel = NSSelectorFromString(@"isContinuousExposeEverEnabled");
        if (!class_getInstanceMethod(ccCtrl, setSel)) {
            BP27_Anomaly("sysui", @"SBContinuousExposeModuleController missing setContinuousExposeEnabled:");
            return;
        }
        gCCHooked = YES;
        BP27_ReplaceMethod(ccCtrl, setSel, (IMP)bp27_cc_setContinuousExposeEnabled, "v@:B", &gOrigCCSetContinuousExposeEnabled);
        if (class_getInstanceMethod(ccCtrl, everSel)) {
            BP27_ReplaceMethod(ccCtrl, everSel, (IMP)bp27_cc_isEverEnabled, "B@:", &gOrigCCIsEverEnabled);
        }
        BP27_Log("sysui", @"hooked ContinuousExposeModule (CC Stage Manager education gate bypassed)");
    }
}

static void bp27_cc_image_added(const struct mach_header *mh, intptr_t slide) {
    (void)slide;
    if (gCCHooked) return;
    Dl_info info;
    if (!dladdr(mh, &info) || !info.dli_fname) return;
    if (strstr(info.dli_fname, "ContinuousExposeModule")) {
        dispatch_async(dispatch_get_main_queue(), ^{
            bp27_install_cc_hooks_if_ready();
        });
    }
}

void BP27_RegisterSystemUISlice(void) {
    Class switcherDefaults = objc_getClass("SBAppSwitcherDefaults");
    if (switcherDefaults) {
        SEL sel = NSSelectorFromString(@"setChamoisWindowingEnabled:");
        if (class_getInstanceMethod(switcherDefaults, sel)) {
            BP27_ReplaceMethod(switcherDefaults, sel, (IMP)bp27_hook_setChamoisEnabled, "v@:B", &gOrigSetChamoisEnabled);
        }
    }

    // Attempt immediate CC hook, and watch for lazy loading of ContinuousExposeModule.bundle.
    bp27_install_cc_hooks_if_ready();
    if (!gCCHooked) {
        [[NSNotificationCenter defaultCenter] addObserverForName:NSBundleDidLoadNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            (void)note;
            bp27_install_cc_hooks_if_ready();
        }];
        _dyld_register_func_for_add_image(bp27_cc_image_added);
    }

    // Listen for respring requests from Backport27Prefs.
    int respringTok = 0;
    notify_register_dispatch("com.infernowolf19.backport27.respring", &respringTok, dispatch_get_main_queue(), ^(int token) {
        (void)token;
        BP27_Log("sysui", @"respring requested from Backport27Prefs");
        exit(0);
    });

    // Log native Settings windowing-mode changes for diagnostics.
    int modeTok = 0;
    notify_register_dispatch("com.infernowolf19.backport27.windowing_mode_changed", &modeTok, dispatch_get_main_queue(), ^(int token) {
        (void)token;
        BOOL chamois = CFPreferencesGetAppBooleanValue((__bridge CFStringRef)kBP27ChamoisEnabledKey, CFSTR("com.apple.springboard"), NULL);
        BOOL medusa = CFPreferencesGetAppBooleanValue((__bridge CFStringRef)kBP27MedusaEnabledKey, CFSTR("com.apple.springboard"), NULL);
        BP27_Log("sysui", @"native Settings updated windowing mode: medusa=%d chamois=%d", medusa ? 1 : 0, chamois ? 1 : 0);
    });

    BP27_Log("sysui", @"Slice 6 SystemUI slice registered (CC bypass + native Settings sync + prefs IPC)");
}
