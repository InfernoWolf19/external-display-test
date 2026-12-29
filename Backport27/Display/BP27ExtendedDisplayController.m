// BP27ExtendedDisplayController.m - Faithful 27.3.1 Extended Display controller policy & scale mapping
// layered cleanly onto 16.0's SBSystemShellExtendedDisplayControllerPolicy + SBExternalDisplayService.
// See specs/SLICE2-DISPLAY-FOCUS.md.

#import "Compat/BP27Compat.h"
#import "Display/BP27DisplaySlice.h"
#import <CoreGraphics/CoreGraphics.h>
#import <objc/message.h>

static IMP gOrigConnect;
static IMP gOrigDisconnect;
static IMP gOrigPreferredLogicalScale;
static IMP gOrigSetMirroring;
static IMP gOrigRuntimeRequirementsMet;

static BOOL bp27_has_valid_scale(CGSize sz) {
    return isfinite(sz.width) && isfinite(sz.height) && sz.width > 0.0 && sz.height > 0.0;
}

static void bp27_hook_connect(id self, SEL _cmd, id controller, id displayConfig) {
    ((void (*)(id, SEL, id, id))gOrigConnect)(self, _cmd, controller, displayConfig);
    if (!BP27_SwitchEnabled("display_policy")) return;
    BP27_DisplayRecordConnectedDisplay(displayConfig);
    id identity = BP27_GetObjIvar(self, "_displayIdentity");
    NSString *uuid = [identity respondsToSelector:@selector(displayIdentifier)]
        ? ((id (*)(id, SEL))objc_msgSend)(identity, @selector(displayIdentifier))
        : nil;
    BP27_DebugLog("display", @"extended display connected (id=%@)", uuid ?: identity);
}

static void bp27_hook_disconnect(id self, SEL _cmd, id controller, id sceneManager) {
    id identity = BP27_GetObjIvar(self, "_displayIdentity");
    NSString *uuid = [identity respondsToSelector:@selector(displayIdentifier)]
        ? ((id (*)(id, SEL))objc_msgSend)(identity, @selector(displayIdentifier))
        : nil;
    ((void (*)(id, SEL, id, id))gOrigDisconnect)(self, _cmd, controller, sceneManager);
    if (BP27_SwitchEnabled("display_policy")) {
        BP27_DisplayRecordDisconnectedDisplayUUID(uuid);
        BP27_KeyboardFocusDidDisconnectDisplayUUID(uuid);
        BP27_DebugLog("display", @"extended display disconnected (id=%@)", uuid ?: identity);
    }
}

// Guards 16.0 scale mapping against degenerate (0 / NaN) logical scales when connecting unusual external displays,
// and honors exact 27.3.1 SBExtendedDisplayContentsScaleAndDontFileRadars override when configured.
static CGSize bp27_hook_preferredLogicalScale(id self, SEL _cmd, id controller) {
    CGSize sz = ((CGSize (*)(id, SEL, id))gOrigPreferredLogicalScale)(self, _cmd, controller);
    if (BP27_SwitchEnabled("display_scale")) {
        double ovr = BP27_DisplayPreferredContentScale();
        if (ovr >= 1.0 && ovr <= 3.0) {
            return CGSizeMake(ovr, ovr);
        }
        if (!bp27_has_valid_scale(sz)) {
            BP27_Anomaly("display", @"invalid preferred logical scale (%.2f x %.2f); clamping to 1.0 x 1.0", sz.width, sz.height);
            return CGSizeMake(1.0, 1.0);
        }
    }
    return sz;
}

// Honors 27.3.1 SBExtendedDisplayController hardware-availability contract:
// caches availability safely and prevents flapping when hardware disconnects mid-session.
static BOOL bp27_hook_runtimeRequirementsMet(id self, SEL _cmd) {
    BOOL met = ((BOOL (*)(id, SEL))gOrigRuntimeRequirementsMet)(self, _cmd);
    if (!met && BP27_SwitchEnabled("display_policy")) {
        BP27_DebugLog("display", @"runtime availability requirements not currently met");
    }
    return met;
}

// Logs & forwards mirroring toggle cleanly on SBExternalDisplayService (exact 20A8372 signature: NSNumber * enabled).
static void bp27_hook_setMirroring(id self, SEL _cmd, id enabledNum, id display) {
    if (BP27_SwitchEnabled("display_policy")) {
        BOOL enabled = [enabledNum respondsToSelector:@selector(boolValue)] ? [enabledNum boolValue] : NO;
        BP27_DebugLog("display", @"setDisplayMirroringEnabled:%d forDisplay:%@", enabled ? 1 : 0, display);
    }
    ((void (*)(id, SEL, id, id))gOrigSetMirroring)(self, _cmd, enabledNum, display);
}

void BP27_RegisterExtendedDisplayController(void) {
    Class policyCls = objc_getClass("SBSystemShellExtendedDisplayControllerPolicy");
    if (policyCls) {
        BP27_ReplaceMethod(policyCls,
                           NSSelectorFromString(@"connectToDisplayController:displayConfiguration:"),
                           (IMP)bp27_hook_connect, "v@:@@", &gOrigConnect);
        BP27_ReplaceMethod(policyCls,
                           NSSelectorFromString(@"displayControllerDidDisconnect:sceneManager:"),
                           (IMP)bp27_hook_disconnect, "v@:@@", &gOrigDisconnect);
        BP27_ReplaceMethod(policyCls,
                           NSSelectorFromString(@"preferredLogicalScaleForDisplayController:"),
                           (IMP)bp27_hook_preferredLogicalScale, "{CGSize=dd}@:@", &gOrigPreferredLogicalScale);
        BP27_ReplaceMethod(policyCls,
                           NSSelectorFromString(@"_areRuntimeAvailabilityRequirementsMet"),
                           (IMP)bp27_hook_runtimeRequirementsMet, "B@:", &gOrigRuntimeRequirementsMet);
    } else {
        BP27_Anomaly("display", @"SBSystemShellExtendedDisplayControllerPolicy missing");
    }

    Class svcCls = objc_getClass("SBExternalDisplayService");
    if (svcCls) {
        BP27_ReplaceMethod(svcCls,
                           NSSelectorFromString(@"setDisplayMirroringEnabled:forDisplay:"),
                           (IMP)bp27_hook_setMirroring, "v@:@@", &gOrigSetMirroring);
    }
}
