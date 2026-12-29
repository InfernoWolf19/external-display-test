// BP27KeyboardFocus.m - Faithful 27.3.1 keyboard focus coalition & disconnect-safety layer
// layered cleanly onto 16.0's SBWorkspaceKeyboardFocusController.
// See specs/SLICE2-DISPLAY-FOCUS.md.

#import "Compat/BP27Compat.h"
#import "Display/BP27DisplaySlice.h"
#import <objc/message.h>

static __weak id gFocusController;
static IMP gOrigInit;
static IMP gOrigWindowSceneDidConnect;
static IMP gOrigWindowSceneDidDisconnect;
static IMP gOrigSetKeyboardFocusPolicy;

static id bp27_main_window_scene(id focusCtrl) {
    (void)focusCtrl;
    Class cls = objc_getClass("SBSceneManagerCoordinator");
    if (!cls || ![cls respondsToSelector:NSSelectorFromString(@"mainDisplaySceneManager")]) return nil;
    id mainMgr = ((id (*)(id, SEL))objc_msgSend)(cls, NSSelectorFromString(@"mainDisplaySceneManager"));
    if (!mainMgr || ![mainMgr respondsToSelector:NSSelectorFromString(@"windowScene")]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(mainMgr, NSSelectorFromString(@"windowScene"));
}

static NSString *bp27_scene_display_uuid(id windowScene) {
    if (!windowScene) return nil;
    if ([windowScene respondsToSelector:NSSelectorFromString(@"_FBSScene")]) {
        id fbs = ((id (*)(id, SEL))objc_msgSend)(windowScene, NSSelectorFromString(@"_FBSScene"));
        if (fbs && [fbs respondsToSelector:@selector(settings)]) {
            id settings = ((id (*)(id, SEL))objc_msgSend)(fbs, @selector(settings));
            if (settings && [settings respondsToSelector:NSSelectorFromString(@"displayIdentity")]) {
                id ident = ((id (*)(id, SEL))objc_msgSend)(settings, NSSelectorFromString(@"displayIdentity"));
                if (ident && [ident respondsToSelector:@selector(displayIdentifier)]) {
                    return ((id (*)(id, SEL))objc_msgSend)(ident, @selector(displayIdentifier));
                }
            }
        }
    }
    return nil;
}

static void bp27_recover_focus_to_main(id focusCtrl, const char *reason) {
    if (!focusCtrl || !BP27_SwitchEnabled("display_focus")) return;
    id mainWS = bp27_main_window_scene(focusCtrl);
    if (!mainWS) return;
    BP27_DebugLog("focus", @"recovering keyboard focus to main window scene (%s)", reason);
    BP27_SetObjIvar(focusCtrl, "_windowSceneWithFocus", mainWS);
    BP27_SetObjIvar(focusCtrl, "_externalSceneWithFocus", nil);
    SEL selUpdate = NSSelectorFromString(@"updateKeyboardFocusDeferringRules");
    if ([focusCtrl respondsToSelector:selUpdate]) {
        ((void (*)(id, SEL))objc_msgSend)(focusCtrl, selUpdate);
    }
}

void BP27_KeyboardFocusDidDisconnectDisplayUUID(NSString *displayUUID) {
    id fc = gFocusController;
    if (!fc || !BP27_SwitchEnabled("display_focus")) return;
    id curWS = BP27_GetObjIvar(fc, "_windowSceneWithFocus");
    if (!curWS) return;
    NSString *curUUID = bp27_scene_display_uuid(curWS);
    if (displayUUID && curUUID && [curUUID isEqualToString:displayUUID]) {
        bp27_recover_focus_to_main(fc, "external display disconnected");
    }
}

static id bp27_hook_kf_init(id self, SEL _cmd, id workspace) {
    id obj = ((id (*)(id, SEL, id))gOrigInit)(self, _cmd, workspace);
    if (obj) gFocusController = obj;
    return obj;
}

static void bp27_hook_wsDidConnect(id self, SEL _cmd, id ws) {
    gFocusController = self;
    ((void (*)(id, SEL, id))gOrigWindowSceneDidConnect)(self, _cmd, ws);
    if (BP27_SwitchEnabled("display_focus")) {
        BP27_DebugLog("focus", @"windowSceneDidConnect: %@ (display=%@)", ws, bp27_scene_display_uuid(ws));
    }
}

static void bp27_hook_wsDidDisconnect(id self, SEL _cmd, id ws) {
    gFocusController = self;
    id focusedBefore = BP27_GetObjIvar(self, "_windowSceneWithFocus");
    ((void (*)(id, SEL, id))gOrigWindowSceneDidDisconnect)(self, _cmd, ws);
    if (BP27_SwitchEnabled("display_focus") && focusedBefore && focusedBefore == ws) {
        bp27_recover_focus_to_main(self, "focused window scene disconnected");
    }
}

static BOOL bp27_hook_setPolicy(id self, SEL _cmd, id policy) {
    gFocusController = self;
    return ((BOOL (*)(id, SEL, id))gOrigSetKeyboardFocusPolicy)(self, _cmd, policy);
}

void BP27_RegisterKeyboardFocus(void) {
    Class kfCls = objc_getClass("SBWorkspaceKeyboardFocusController");
    if (!kfCls) {
        BP27_Anomaly("focus", @"SBWorkspaceKeyboardFocusController missing");
        return;
    }
    BP27_ReplaceMethod(kfCls, NSSelectorFromString(@"initWithWorkspace:"),
                       (IMP)bp27_hook_kf_init, "@@:@", &gOrigInit);
    BP27_ReplaceMethod(kfCls, NSSelectorFromString(@"windowSceneDidConnect:"),
                       (IMP)bp27_hook_wsDidConnect, "v@:@", &gOrigWindowSceneDidConnect);
    BP27_ReplaceMethod(kfCls, NSSelectorFromString(@"windowSceneDidDisconnect:"),
                       (IMP)bp27_hook_wsDidDisconnect, "v@:@", &gOrigWindowSceneDidDisconnect);
    BP27_ReplaceMethod(kfCls, NSSelectorFromString(@"_setKeyboardFocusPolicy:"),
                       (IMP)bp27_hook_setPolicy, "B@:@", &gOrigSetKeyboardFocusPolicy);
}

extern void BP27_RegisterDisplayScaleAliases(void);
extern void BP27_RegisterPerDisplayChrome(void);
extern void BP27_LiftRegisterClassAlias(NSString *name27, Class targetCls) __attribute__((weak_import));

void BP27_RegisterDisplaySlice(void) {
    BP27_RegisterDisplayProvider();
    BP27_RegisterExtendedDisplayController();
    BP27_RegisterKeyboardFocus();
    BP27_RegisterDisplayScaleAliases();
    BP27_RegisterPerDisplayChrome();
    if (BP27_LiftRegisterClassAlias) {
        Class kfCls = objc_getClass("SBWorkspaceKeyboardFocusController");
        if (kfCls) {
            BP27_LiftRegisterClassAlias(@"SBKeyboardFocusCoordinator", kfCls);
            BP27_LiftRegisterClassAlias(@"SBKeyboardFocusSceneController", kfCls);
            BP27_LiftRegisterClassAlias(@"SBKeyboardFocusCoalition", kfCls);
            BP27_LiftRegisterClassAlias(@"SBKeyboardFocusResolutionPipeline", kfCls);
            BP27_LiftRegisterClassAlias(@"SBKeyboardFocusPolicyEnforcerPipeline", kfCls);
        }
    }
}
