// BP27UIK.m - Backport27 in-app UIKitCore client component (iPadOS 27.3.1 -> 16.0 / 20A8372).
// Loaded into UIKit apps (never SpringBoard, which owns window management directly).
//
// Faithful 27.3.1 contracts wired live:
//   - UIKeyboardVisualModeManager: per-scene/display external keyboard & windowed swkb policies.
//   - UISceneWindowingBehaviors: closable / miniaturizable contract.
//   - UIMainMenuSystem / UIMainMenuSystemConfiguration / _UIMainMenuSession / _UIMainMenuSessionIdentifier:
//     exact 27.3.1 properties & live sandbox-safe Darwin notify_get_state/notify_set_state IPC bridge
//     connecting foreground apps' responder chains to SpringBoard's BP27MenuBarManager.
//
// Kill switches (<jbroot>/tmp/Backport27.off.{all,uik,uik_keyboard,menu_bar}) checked before hooking.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <notify.h>
#include <os/log.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <string.h>
#include <unistd.h>

static const char *const kBP27MenuActionDarwin = "com.infernowolf19.backport27.menubar.action";
static const char *const kBP27MenuStateDarwin  = "com.infernowolf19.backport27.menubar.app_caps";

enum {
    BP27MenuCmdNewWindow = 1,
    BP27MenuCmdClose     = 2,
    BP27MenuCmdUndo      = 3,
    BP27MenuCmdRedo      = 4,
    BP27MenuCmdCopy      = 5,
    BP27MenuCmdPaste     = 6,
};

static os_log_t gUIKLog;
static IMP gOrigUseVisualModeWindowed;
static IMP gOrigWindowingKBAllowed;
static int gMenuActionToken;
static int gMenuCapsToken;

static bool bp27uik_exists(const char *path) {
    struct stat st;
    return path && stat(path, &st) == 0;
}

static bool bp27uik_disabled(const char *sub) {
    if (bp27uik_exists("/var/jb/tmp/Backport27.off.all")) return true;
    if (bp27uik_exists("/var/jb/tmp/Backport27.off.uik")) return true;
    if (!sub || !sub[0]) return false;
    char buf[160];
    snprintf(buf, sizeof(buf), "/var/jb/tmp/Backport27.off.%s", sub);
    return bp27uik_exists(buf);
}

static bool bp27uik_is_target_build(void) {
    char build[64] = {0};
    size_t len = sizeof(build) - 1;
    if (sysctlbyname("kern.osversion", build, &len, NULL, 0) != 0) return false;
    return strcmp(build, "20A8372") == 0;
}

static BOOL bp27uik_is_hardware_keyboard_attached(void) {
    UIDevice *dev = [UIDevice currentDevice];
    SEL sel = NSSelectorFromString(@"_isHardwareKeyboardAvailable");
    if (dev && [dev respondsToSelector:sel]) {
        return ((BOOL (*)(id, SEL))objc_msgSend)(dev, sel);
    }
    return NO;
}

static BOOL bp27uik_delegate_on_external_screen(id vmm) {
    if (!vmm) return NO;
    Ivar iv = class_getInstanceVariable(object_getClass(vmm), "_delegate");
    if (!iv) return NO;
    const char *enc = ivar_getTypeEncoding(iv);
    if (!enc || enc[0] != '@') return NO;
    id del = object_getIvar(vmm, iv);
    if (!del || ![del respondsToSelector:@selector(screen)]) return NO;
    UIScreen *scr = ((id (*)(id, SEL))objc_msgSend)(del, @selector(screen));
    if (!scr) return NO;
    SEL selEmbedded = NSSelectorFromString(@"_isEmbeddedScreen");
    if ([scr respondsToSelector:selEmbedded]) {
        return !((BOOL (*)(id, SEL))objc_msgSend)(scr, selEmbedded);
    }
    return scr != [UIScreen mainScreen];
}

// 27.3.1: +[UIKeyboardVisualModeManager softwareKeyboardAllowedOnExternalScreen]
static BOOL bp27uik_swkb_allowed_external(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    return !bp27uik_is_hardware_keyboard_attached();
}

// 27.3.1: -[UIKeyboardVisualModeManager hardwareKeyboardAttached]
static BOOL bp27uik_hwkb_attached(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    return bp27uik_is_hardware_keyboard_attached();
}

// 27.3.1: -[UIKeyboardVisualModeManager textEntryFocusOnExternalDisplay]
static BOOL bp27uik_focus_on_external(id self, SEL _cmd) {
    (void)_cmd;
    return bp27uik_delegate_on_external_screen(self);
}

// 27.3.1: -[UIKeyboardVisualModeManager useVisualModeWindowed]
static BOOL bp27uik_use_visual_mode_windowed(id self, SEL _cmd) {
    if (bp27uik_disabled("uik_keyboard")) {
        return ((BOOL (*)(id, SEL))gOrigUseVisualModeWindowed)(self, _cmd);
    }
    if (bp27uik_delegate_on_external_screen(self)) {
        return YES;
    }
    return ((BOOL (*)(id, SEL))gOrigUseVisualModeWindowed)(self, _cmd);
}

// 27.3.1: +[UIKeyboardVisualModeManager windowingSoftwareKeyboardAllowed]
// Mirrors 27.3.1 rule: permit software keyboard in windowed mode when no hardware keyboard is attached.
static BOOL bp27uik_windowing_swkb_allowed(id self, SEL _cmd) {
    if (bp27uik_disabled("uik_keyboard")) {
        return ((BOOL (*)(id, SEL))gOrigWindowingKBAllowed)(self, _cmd);
    }
    if (!bp27uik_is_hardware_keyboard_attached()) {
        return YES;
    }
    return ((BOOL (*)(id, SEL))gOrigWindowingKBAllowed)(self, _cmd);
}

static bool bp27uik_replace_instance(Class cls, SEL sel, IMP newImp, IMP *outOrig) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return false;
    IMP prev = class_replaceMethod(cls, sel, newImp, method_getTypeEncoding(m));
    if (!prev) prev = method_getImplementation(m);
    if (outOrig) *outOrig = prev;
    return true;
}

static bool bp27uik_replace_class(Class cls, SEL sel, IMP newImp, IMP *outOrig) {
    Class meta = object_getClass(cls);
    Method m = class_getClassMethod(cls, sel);
    if (!meta || !m) return false;
    IMP prev = class_replaceMethod(meta, sel, newImp, method_getTypeEncoding(m));
    if (!prev) prev = method_getImplementation(m);
    if (outOrig) *outOrig = prev;
    return true;
}

static void bp27uik_add_if_missing(Class cls, SEL sel, IMP imp, const char *types, bool isClass) {
    Class target = isClass ? object_getClass(cls) : cls;
    if (!target || class_getInstanceMethod(target, sel)) return;
    class_addMethod(target, sel, imp, types);
}

// ------------------------------------------------------------------ UISceneWindowingBehaviors

static BOOL bp27uik_wb_get_bool(id self, const char *ivarName) {
    Ivar iv = class_getInstanceVariable(object_getClass(self), ivarName);
    if (!iv) return NO;
    return *(const BOOL *)((const uint8_t *)(__bridge const void *)self + ivar_getOffset(iv));
}

static void bp27uik_wb_set_bool(id self, const char *ivarName, BOOL v) {
    Ivar iv = class_getInstanceVariable(object_getClass(self), ivarName);
    if (!iv) return;
    *(BOOL *)((uint8_t *)(__bridge void *)self + ivar_getOffset(iv)) = v;
}

static BOOL bp27uik_wb_isClosable(id self, SEL _cmd) { (void)_cmd; return bp27uik_wb_get_bool(self, "_closable"); }
static void bp27uik_wb_setClosable(id self, SEL _cmd, BOOL v) { (void)_cmd; bp27uik_wb_set_bool(self, "_closable", v); }
static BOOL bp27uik_wb_isMiniaturizable(id self, SEL _cmd) { (void)_cmd; return bp27uik_wb_get_bool(self, "_miniaturizable"); }
static void bp27uik_wb_setMiniaturizable(id self, SEL _cmd, BOOL v) { (void)_cmd; bp27uik_wb_set_bool(self, "_miniaturizable", v); }

static void bp27uik_register_windowing_behaviors(void) {
    if (objc_getClass("UISceneWindowingBehaviors")) return;
    Class wb = objc_allocateClassPair([NSObject class], "UISceneWindowingBehaviors", 0);
    if (!wb) return;
    class_addIvar(wb, "_closable", sizeof(BOOL), 0, "B");
    class_addIvar(wb, "_miniaturizable", sizeof(BOOL), 0, "B");
    class_addMethod(wb, NSSelectorFromString(@"isClosable"), (IMP)bp27uik_wb_isClosable, "B@:");
    class_addMethod(wb, NSSelectorFromString(@"setClosable:"), (IMP)bp27uik_wb_setClosable, "v@:B");
    class_addMethod(wb, NSSelectorFromString(@"isMiniaturizable"), (IMP)bp27uik_wb_isMiniaturizable, "B@:");
    class_addMethod(wb, NSSelectorFromString(@"setMiniaturizable:"), (IMP)bp27uik_wb_setMiniaturizable, "v@:B");
    objc_registerClassPair(wb);
}

// ------------------------------------------------------------------ UIMainMenuSystem (27.3.1 contract + IPC bridge)

static void bp27uik_add_int_prop(Class cls, const char *ivarName, NSString *getter, NSString *setter) {
    class_addIvar(cls, ivarName, sizeof(NSInteger), 3, "q");
    NSString *iv = [NSString stringWithUTF8String:ivarName];
    IMP g = imp_implementationWithBlock(^NSInteger(id self_) {
        Ivar v = class_getInstanceVariable(object_getClass(self_), iv.UTF8String);
        return v ? *(const NSInteger *)((const uint8_t *)(__bridge const void *)self_ + ivar_getOffset(v)) : 0;
    });
    IMP s = imp_implementationWithBlock(^void(id self_, NSInteger val) {
        Ivar v = class_getInstanceVariable(object_getClass(self_), iv.UTF8String);
        if (v) *(NSInteger *)((uint8_t *)(__bridge void *)self_ + ivar_getOffset(v)) = val;
    });
    class_addMethod(cls, NSSelectorFromString(getter), g, "q@:");
    class_addMethod(cls, NSSelectorFromString(setter), s, "v@:q");
}

static UIWindowScene *bp27uik_active_scene(void) {
    UIApplication *app = [UIApplication sharedApplication];
    if (!app) return nil;
    for (UIScene *s in app.connectedScenes) {
        if ([s isKindOfClass:[UIWindowScene class]] && s.activationState == UISceneActivationStateForegroundActive) {
            return (UIWindowScene *)s;
        }
    }
    return nil;
}

static void bp27uik_publish_app_caps(void) {
    UIApplication *app = [UIApplication sharedApplication];
    if (!app || !bp27uik_active_scene()) return;
    uint64_t caps = 0;
    if (app.supportsMultipleScenes) caps |= (1ULL << 0);
    caps |= (1ULL << 1); // scene close request available
    caps |= (1ULL << 2); // edit responder chain available
    if (gMenuCapsToken == 0) {
        notify_register_check(kBP27MenuStateDarwin, &gMenuCapsToken);
    }
    if (gMenuCapsToken != 0) {
        notify_set_state(gMenuCapsToken, caps);
        notify_post(kBP27MenuStateDarwin);
    }
}

static void bp27uik_dispatch_menu_action(uint64_t cmd) {
    if (bp27uik_disabled("menu_bar")) return;
    UIApplication *app = [UIApplication sharedApplication];
    UIWindowScene *scene = bp27uik_active_scene();
    if (!app || !scene) return;
    switch (cmd) {
        case BP27MenuCmdNewWindow:
            if (app.supportsMultipleScenes) {
                [app requestSceneSessionActivation:nil userActivity:nil options:nil errorHandler:nil];
            }
            break;
        case BP27MenuCmdClose:
            if (scene.session) {
                UIWindowSceneDestructionRequestOptions *opts = [UIWindowSceneDestructionRequestOptions new];
                [app requestSceneSessionDestruction:scene.session options:opts errorHandler:nil];
            }
            break;
        case BP27MenuCmdUndo:
            [app sendAction:@selector(undo:) to:nil from:nil forEvent:nil];
            break;
        case BP27MenuCmdRedo:
            [app sendAction:@selector(redo:) to:nil from:nil forEvent:nil];
            break;
        case BP27MenuCmdCopy:
            [app sendAction:@selector(copy:) to:nil from:nil forEvent:nil];
            break;
        case BP27MenuCmdPaste:
            [app sendAction:@selector(paste:) to:nil from:nil forEvent:nil];
            break;
        default:
            break;
    }
}

static void bp27uik_register_main_menu_ipc(void) {
    if (!objc_getClass("UIMainMenuSystemConfiguration")) {
        Class cfg = objc_allocateClassPair([NSObject class], "UIMainMenuSystemConfiguration", 0);
        if (cfg) {
            bp27uik_add_int_prop(cfg, "_newScenePreference", @"newScenePreference", @"setNewScenePreference:");
            bp27uik_add_int_prop(cfg, "_documentPreference", @"documentPreference", @"setDocumentPreference:");
            bp27uik_add_int_prop(cfg, "_printingPreference", @"printingPreference", @"setPrintingPreference:");
            bp27uik_add_int_prop(cfg, "_findingPreference", @"findingPreference", @"setFindingPreference:");
            bp27uik_add_int_prop(cfg, "_toolbarPreference", @"toolbarPreference", @"setToolbarPreference:");
            bp27uik_add_int_prop(cfg, "_sidebarPreference", @"sidebarPreference", @"setSidebarPreference:");
            bp27uik_add_int_prop(cfg, "_inspectorPreference", @"inspectorPreference", @"setInspectorPreference:");
            bp27uik_add_int_prop(cfg, "_textFormattingPreference", @"textFormattingPreference", @"setTextFormattingPreference:");
            IMP compat = imp_implementationWithBlock(^id(id self_) { return [self_ new]; });
            class_addMethod(object_getClass(cfg), NSSelectorFromString(@"_compatibilityConfiguration"), compat, "@@:");
            IMP copyImp = imp_implementationWithBlock(^id(id self_, NSZone *z) {
                (void)z;
                return [[[self_ class] alloc] init];
            });
            class_addMethod(cfg, @selector(copyWithZone:), copyImp, "@@:^{_NSZone=}");
            objc_registerClassPair(cfg);
        }
    }
    if (!objc_getClass("_UIMainMenuSessionIdentifier")) {
        Class sid = objc_allocateClassPair([NSObject class], "_UIMainMenuSessionIdentifier", 0);
        if (sid) {
            class_addIvar(sid, "_identifierNumber", sizeof(uint64_t), 3, "Q");
            IMP sec = imp_implementationWithBlock(^BOOL(id s) { (void)s; return YES; });
            class_addMethod(object_getClass(sid), @selector(supportsSecureCoding), sec, "B@:");
            objc_registerClassPair(sid);
        }
    }
    if (!objc_getClass("_UIMainMenuSession")) {
        Class ses = objc_allocateClassPair([NSObject class], "_UIMainMenuSession", 0);
        if (ses) {
            class_addIvar(ses, "_identifier", sizeof(id), 3, "@");
            class_addIvar(ses, "_uncategorizedMenu", sizeof(id), 3, "@");
            IMP sec = imp_implementationWithBlock(^BOOL(id s) { (void)s; return YES; });
            class_addMethod(object_getClass(ses), @selector(supportsSecureCoding), sec, "B@:");
            objc_registerClassPair(ses);
        }
    }
    if (!objc_getClass("UIMainMenuSystem")) {
        Class mms = objc_allocateClassPair([NSObject class], "UIMainMenuSystem", 0);
        if (mms) {
            IMP sharedImp = imp_implementationWithBlock(^id(id self_) {
                (void)self_;
                Class uiMenuSys = objc_getClass("UIMenuSystem");
                SEL mainSel = NSSelectorFromString(@"mainSystem");
                return (uiMenuSys && [uiMenuSys respondsToSelector:mainSel])
                    ? ((id (*)(id, SEL))objc_msgSend)(uiMenuSys, mainSel)
                    : nil;
            });
            IMP rebuildImp = imp_implementationWithBlock(^void(id self_) {
                (void)self_;
                UIMenuSystem *main = [UIMenuSystem mainSystem];
                [main setNeedsRebuild];
                bp27uik_publish_app_caps();
            });
            class_addMethod(object_getClass(mms), NSSelectorFromString(@"sharedSystem"), sharedImp, "@@:");
            class_addMethod(mms, @selector(setNeedsRebuild), rebuildImp, "v@:");
            objc_registerClassPair(mms);
        }
    }

    // Receive live Menu Bar command dispatches from SpringBoard's BP27MenuBarSystemService.
    notify_register_dispatch(kBP27MenuActionDarwin, &gMenuActionToken, dispatch_get_main_queue(), ^(int token) {
        uint64_t cmd = 0;
        if (notify_get_state(token, &cmd) == NOTIFY_STATUS_OK && cmd > 0) {
            bp27uik_dispatch_menu_action(cmd);
        }
    });
    [[NSNotificationCenter defaultCenter] addObserverForName:UISceneDidActivateNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        (void)note;
        bp27uik_publish_app_caps();
    }];
}

__attribute__((constructor)) static void bp27uik_init(void) {
    @autoreleasepool {
        const char *pn = getprogname();
        if (pn && strcmp(pn, "SpringBoard") == 0) return;
        if (!bp27uik_is_target_build() || bp27uik_disabled(NULL)) return;

        gUIKLog = os_log_create("com.infernowolf19.backport27", "uikit");
        Class vmm = objc_getClass("UIKeyboardVisualModeManager");
        if (!vmm) return;

        int installed = 0;
        if (!bp27uik_disabled("uik_keyboard")) {
            if (bp27uik_replace_instance(vmm, NSSelectorFromString(@"useVisualModeWindowed"),
                                         (IMP)bp27uik_use_visual_mode_windowed, &gOrigUseVisualModeWindowed)) {
                installed++;
            }
            if (bp27uik_replace_class(vmm, NSSelectorFromString(@"windowingSoftwareKeyboardAllowed"),
                                      (IMP)bp27uik_windowing_swkb_allowed, &gOrigWindowingKBAllowed)) {
                installed++;
            }
            bp27uik_add_if_missing(vmm, NSSelectorFromString(@"softwareKeyboardAllowedOnExternalScreen"),
                                   (IMP)bp27uik_swkb_allowed_external, "B@:", true);
            bp27uik_add_if_missing(vmm, NSSelectorFromString(@"hardwareKeyboardAttached"),
                                   (IMP)bp27uik_hwkb_attached, "B@:", false);
            bp27uik_add_if_missing(vmm, NSSelectorFromString(@"textEntryFocusOnExternalDisplay"),
                                   (IMP)bp27uik_focus_on_external, "B@:", false);
        }

        bp27uik_register_windowing_behaviors();
        if (!bp27uik_disabled("menu_bar")) {
            bp27uik_register_main_menu_ipc();
        }
        if (installed > 0) os_log_info(gUIKLog, "Backport27UIK loaded in %{public}s (%d hook(s), MenuBar IPC active)", pn ?: "?", installed);
    }
}
