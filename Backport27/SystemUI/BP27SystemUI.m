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
extern BP27WindowingMode BP27_CurrentLiveMode(void);

static NSString *const kBP27ChamoisEnabledKey = @"SBChamoisWindowingEnabled";
static NSString *const kBP27MedusaEnabledKey = @"SBMedusaMultitaskingEnabled";

static IMP gOrigSetChamoisEnabled;
static IMP gOrigCCSetContinuousExposeEnabled;
static IMP gOrigCCIsEverEnabled;
static IMP gOrigCCAllowPresentation;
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

// Routes CC toggle through BP27WindowingModeCoordinator + BP27WindowingMode so turning Stage Manager ON
// enters mode 2 (strip visible), and turning it OFF returns cleanly to the previous non-stage mode
// (Windowed Apps = mode 1 w/ strip+dock hidden, or Full Screen Apps = mode 0) with zero respring!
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
    BP27WindowingMode curLive = BP27_CurrentLiveMode();
    BP27WindowingMode target = BP27WindowingModeOff;
    if (curLive == BP27WindowingModeStageManager) {
        Boolean prevExists = false;
        CFIndex pv = CFPreferencesGetAppIntegerValue(CFSTR("BP27PreviousNonStageWindowingMode"), CFSTR("com.apple.springboard"), &prevExists);
        target = (prevExists && pv == BP27WindowingModeWindowed) ? BP27WindowingModeWindowed : BP27WindowingModeOff;
        // Save current Stage Manager strip/dock prefs before leaving.
        BOOL curHS = [defaults boolForKey:@"SBChamoisHideStrips"];
        BOOL curHD = [defaults boolForKey:@"SBChamoisHideDock"];
        CFPreferencesSetAppValue(CFSTR("BP27StageManagerHideStrips"), curHS ? kCFBooleanTrue : kCFBooleanFalse, CFSTR("com.apple.springboard"));
        CFPreferencesSetAppValue(CFSTR("BP27StageManagerHideDock"), curHD ? kCFBooleanTrue : kCFBooleanFalse, CFSTR("com.apple.springboard"));
    } else {
        CFPreferencesSetAppValue(CFSTR("BP27PreviousNonStageWindowingMode"), (__bridge CFNumberRef)@(curLive), CFSTR("com.apple.springboard"));
        target = enabled ? BP27WindowingModeStageManager : curLive;
    }

    CFPreferencesSetAppValue(CFSTR("BP27WindowingMode"), (__bridge CFNumberRef)@(target), CFSTR("com.apple.springboard"));
    CFPreferencesAppSynchronize(CFSTR("com.apple.springboard"));

    BOOL wantChamois = (target != BP27WindowingModeOff);
    BOOL wantHideStrips = (target == BP27WindowingModeWindowed)
        ? YES
        : CFPreferencesGetAppBooleanValue(CFSTR("BP27StageManagerHideStrips"), CFSTR("com.apple.springboard"), NULL);
    BOOL wantHideDock = (target == BP27WindowingModeWindowed)
        ? YES
        : CFPreferencesGetAppBooleanValue(CFSTR("BP27StageManagerHideDock"), CFSTR("com.apple.springboard"), NULL);
    [defaults setBool:wantChamois forKey:kBP27MedusaEnabledKey];
    [defaults setBool:wantHideStrips forKey:@"SBChamoisHideStrips"];
    [defaults setBool:wantHideDock forKey:@"SBChamoisHideDock"];
    [defaults setBool:wantChamois forKey:kBP27ChamoisEnabledKey];
    notify_post("com.infernowolf19.backport27.windowing_mode_changed");

    BP27_DebugLog("sysui", @"CC toggle(%d) from=%ld -> live mode=%@ (education bypassed)",
                  enabled ? 1 : 0, (long)curLive,
                  [BP27WindowingModeCoordinator displayNameForMode:target]);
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

// ControlCenterInChamoisExtended: allow Control Center invocation during extended Chamois/Windowed sessions.
static BOOL bp27_cc_allowPresentation(id self, SEL _cmd) {
    if (BP27_SwitchEnabled("smtoggle") && BP27_CurrentLiveMode() != BP27WindowingModeOff) {
        return YES;
    }
    return gOrigCCAllowPresentation ? ((BOOL (*)(id, SEL))gOrigCCAllowPresentation)(self, _cmd) : YES;
}

void BP27_RegisterSystemUISlice(void) {
    Class ccMain = objc_getClass("SBControlCenterController");
    if (ccMain) {
        SEL allowSel = NSSelectorFromString(@"allowGestureForSensorActivity");
        if (!class_getInstanceMethod(ccMain, allowSel)) {
            allowSel = NSSelectorFromString(@"_shouldAllowGesture");
        }
        if (class_getInstanceMethod(ccMain, allowSel)) {
            BP27_ReplaceMethod(ccMain, allowSel, (IMP)bp27_cc_allowPresentation, "B@:", &gOrigCCAllowPresentation);
            BP27_Log("sysui", @"hooked SBControlCenterController for ControlCenterInChamoisExtended");
        }
    }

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
