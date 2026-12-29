// BP27UIK.m - Backport27 in-app UIKitCore client component (iPadOS 27.3.1 -> 16.0 / 20A8372).
// Loaded into UIKit apps (never SpringBoard, which owns window management directly).
// See specs/SLICE3-UIKIT-AVKIT.md.
//
// Strictly faithful design (no Backport162 workarounds):
//   - Zero uik_hidefix / uik_k4acc band-aids.
//   - Zero process-global multi-window statics.
//   - Kill switches (Backport27.off.all / Backport27.off.uik) checked BEFORE installing any hook.
//   - Exposes 27.3.1 keyboard visual-mode rules per scene/display on UIKeyboardVisualModeManager
//     using real hardware-keyboard and external-screen checks.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <os/log.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <string.h>
#include <unistd.h>

static os_log_t gUIKLog;
static IMP gOrigUseVisualModeWindowed;
static IMP gOrigWindowingKBAllowed;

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
    (void)self;
    (void)_cmd;
    // Allow software keyboard on external screen only when no hardware keyboard is attached
    // (mirrors 27.3.1 external-display keyboard policy).
    return !bp27uik_is_hardware_keyboard_attached();
}

// 27.3.1: -[UIKeyboardVisualModeManager hardwareKeyboardAttached]
static BOOL bp27uik_hwkb_attached(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return bp27uik_is_hardware_keyboard_attached();
}

// 27.3.1: -[UIKeyboardVisualModeManager textEntryFocusOnExternalDisplay]
static BOOL bp27uik_focus_on_external(id self, SEL _cmd) {
    (void)_cmd;
    return bp27uik_delegate_on_external_screen(self);
}

// 27.3.1: -[UIKeyboardVisualModeManager useVisualModeWindowed]
// Evaluates per-instance delegate screen rather than global state.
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
static BOOL bp27uik_windowing_swkb_allowed(id self, SEL _cmd) {
    if (bp27uik_disabled("uik_keyboard")) {
        return ((BOOL (*)(id, SEL))gOrigWindowingKBAllowed)(self, _cmd);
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

static void bp27uik_register_main_menu_ipc(void) {
    // 27.3.1 UIMainMenuSystem / UIMainMenuSystemConfiguration / _UIMainMenuSession minimal runtime contract
    // (44 classes triaged in specs/LIFTS/PHASE4-MENUBAR.md).
    if (!objc_getClass("UIMainMenuSystemConfiguration")) {
        Class cfg = objc_allocateClassPair([NSObject class], "UIMainMenuSystemConfiguration", 0);
        if (cfg) objc_registerClassPair(cfg);
    }
    if (!objc_getClass("_UIMainMenuSession")) {
        Class ses = objc_allocateClassPair([NSObject class], "_UIMainMenuSession", 0);
        if (ses) objc_registerClassPair(ses);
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
            class_addMethod(object_getClass(mms), NSSelectorFromString(@"sharedSystem"), sharedImp, "@@:");
            objc_registerClassPair(mms);
        }
    }
}

__attribute__((constructor)) static void bp27uik_init(void) {
    @autoreleasepool {
        const char *pn = getprogname();
        // SpringBoard owns Backport27Core directly; skip injecting UIK client hooks into it or daemons.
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

        // Register 27.3.1 UISceneWindowingBehaviors value class when missing (closable / miniaturizable contract).
        bp27uik_register_windowing_behaviors();
        if (!bp27uik_disabled("menu_bar")) {
            bp27uik_register_main_menu_ipc();
        }
        if (installed > 0) os_log_info(gUIKLog, "Backport27UIK loaded in %{public}s (%d hook(s))", pn ?: "?", installed);
    }
}
