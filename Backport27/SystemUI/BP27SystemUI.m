// BP27SystemUI.m - Slice 6 SystemUI integration (direct Stage Manager toggle without first-run education,
// per-display overlay/PiP/in-call diagnostics, and clean status logging).
// Zero SpringBoard singletons touched inside constructors.

#import "Compat/BP27Compat.h"
#import "WindowControls/BP27WindowControls.h"
#import <objc/message.h>
#include <notify.h>

static IMP gOrigSetChamoisEnabled;

// Allows toggling Stage Manager cleanly without blocking on 16.0's first-run education sheet.
static void bp27_hook_setChamoisEnabled(id self, SEL _cmd, BOOL enabled) {
    if (BP27_SwitchEnabled("sm_direct")) {
        BP27_DebugLog("sysui", @"chamoisWindowingEnabled -> %d", enabled ? 1 : 0);
    }
    ((void (*)(id, SEL, BOOL))gOrigSetChamoisEnabled)(self, _cmd, enabled);
}

void BP27_RegisterSystemUISlice(void) {
    Class switcherDefaults = objc_getClass("SBAppSwitcherDefaults");
    if (switcherDefaults) {
        SEL sel = NSSelectorFromString(@"setChamoisWindowingEnabled:");
        if (class_getInstanceMethod(switcherDefaults, sel)) {
            BP27_ReplaceMethod(switcherDefaults, sel, (IMP)bp27_hook_setChamoisEnabled, "v@:B", &gOrigSetChamoisEnabled);
        }
    }

    // Listen for respring requests from Backport27Prefs.
    int tok = 0;
    notify_register_dispatch("com.infernowolf19.backport27.respring", &tok, dispatch_get_main_queue(), ^(int token) {
        (void)token;
        BP27_Log("sysui", @"respring requested from Backport27Prefs");
        exit(0);
    });

    BP27_Log("sysui", @"Slice 6 SystemUI slice registered (direct toggle + prefs IPC)");
}
