// BP27Settings.m - Native Settings.app (com.apple.Preferences) integration for Backport27.
// Lazily hooks DisplayAndBrightnessSettings.framework when loaded:
//   1. Bypasses 16.0's SBChamoisWindowingEverEnabled first-run education gate in
//      -[DBSMultitaskingContinuousExposeController setContinuousExposeEnabled:specifier:]
//      (matching iPadOS 27.3.1, where chamoisEverEnabled was removed).
//   2. Adds native iPadOS 27.3.1 Multitasking & Windowing Mode controls inside Apple's own
//      Settings -> Home Screen & Dock -> Multitasking pane using the exact defaults keys
//      extracted from iPadOS 27.3.1 (24C101) SBAppSwitcherDefaults:
//        - SBMedusaMultitaskingEnabled
//        - SBChamoisWindowingEnabled
//        - SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled
//        - SBFlexibleWindowingManualStageCreationShouldRestorePreviousOpenWindows
//        - SBFlexibleWindowingAutomaticStageCreationEnabledExternal
//        - SBShouldToggleExternalDisplayMirroringWhenWindowManagementStyleUpdates
//   3. Updates -[DBSHomeScreenPadListController continuousExposeState:] summary to display
//      "Off", "Windowed Apps", or "Stage Manager".
//
// Kill switches (checked at call time, cached 1 s, no respring needed):
//   <jbroot>/tmp/Backport27.off.all
//   <jbroot>/tmp/Backport27.off.smtoggle         (education bypass)
//   <jbroot>/tmp/Backport27.off.native_settings  (27.3.1 native Settings rows)

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <rootless.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <notify.h>
#include <os/log.h>
#include <string.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>

static NSString *const kTargetBuild = @"20A8372";
static CFStringRef const kSBDomain = CFSTR("com.apple.springboard");
static NSString *const kEnablementChangedNotif = @"DBSMultitaskingContinuousExposeEnablementChanged";
static const char *const kModeChangedDarwin = "com.infernowolf19.backport27.windowing_mode_changed";

// Exact keys verified from iPadOS 27.3.1 (24C101) SBAppSwitcherDefaults _bindAndRegisterDefaults.
static CFStringRef const kKeyChamoisEnabled = CFSTR("SBChamoisWindowingEnabled");
static CFStringRef const kKeyMedusaEnabled = CFSTR("SBMedusaMultitaskingEnabled");
static CFStringRef const kKeyPrevNonStage = CFSTR("BP27PreviousNonStageWindowingMode");
static NSString *const kKeyHideStrips = @"SBChamoisHideStrips";
static NSString *const kKeyHideDock = @"SBChamoisHideDock";
static NSString *const kKeyHideStripsExt = @"SBChamoisHideStripsExternal";
static NSString *const kKeyHideDockExt = @"SBChamoisHideDockExternal";
static NSString *const kKeyDoubleTapZoom = @"SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled";
static NSString *const kKeyRestoreWindows = @"SBFlexibleWindowingManualStageCreationShouldRestorePreviousOpenWindows";
static NSString *const kKeyAutoStageExternal = @"SBFlexibleWindowingAutomaticStageCreationEnabledExternal";
static NSString *const kKeySyncMirroring = @"SBShouldToggleExternalDisplayMirroringWhenWindowManagementStyleUpdates";

static os_log_t gLog;
static BOOL gHookedDBS;
static char gTmpDir[900];

static IMP gOrigSetCEEnabled;
static IMP gOrigSpecifiers;
static IMP gOrigDidSelectRow;
static IMP gOrigCEState;

// Windowing mode constants (matching iPadOS 27.3.1 Multitasking & Gestures choices).
typedef NS_ENUM(NSInteger, BP27WindowingMode) {
    BP27WindowingModeOff = 0,
    BP27WindowingModeWindowed = 1,
    BP27WindowingModeStageManager = 2,
};

static bool bp27s_flag_off(const char *name, uint64_t *next, bool *last) {
    uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    if (now < *next) return *last;
    *next = now + 1000000000ull;
    char p[1024];
    snprintf(p, sizeof(p), "%s/Backport27.off.%s", gTmpDir, name);
    *last = gTmpDir[0] && access(p, F_OK) == 0;
    return *last;
}

static bool bp27s_on(const char *name) {
    static uint64_t nAll; static bool lAll;
    if (bp27s_flag_off("all", &nAll, &lAll)) return false;
    if (strcmp(name, "smtoggle") == 0) {
        static uint64_t n; static bool l;
        return !bp27s_flag_off("smtoggle", &n, &l);
    }
    if (strcmp(name, "native_settings") == 0) {
        static uint64_t n; static bool l;
        return !bp27s_flag_off("native_settings", &n, &l);
    }
    return true;
}

static BOOL bp27s_pref_bool(CFStringRef key, BOOL defaultValue) {
    Boolean exists = false;
    Boolean val = CFPreferencesGetAppBooleanValue(key, kSBDomain, &exists);
    return exists ? (val ? YES : NO) : defaultValue;
}

static void bp27s_set_pref_bool(CFStringRef key, BOOL value) {
    CFPreferencesSetAppValue(key, value ? kCFBooleanTrue : kCFBooleanFalse, kSBDomain);
    CFPreferencesAppSynchronize(kSBDomain);
}

static BP27WindowingMode bp27s_current_mode(void) {
    BOOL chamois = bp27s_pref_bool(kKeyChamoisEnabled, NO);
    BOOL medusa = bp27s_pref_bool(kKeyMedusaEnabled, NO);
    if (chamois && !medusa) {
        // Canonical conflict repair: matches BP27WindowingModeCoordinator resolveFromMedusa:chamois:
        bp27s_set_pref_bool(kKeyMedusaEnabled, YES);
        return BP27WindowingModeStageManager;
    }
    if (chamois) return BP27WindowingModeStageManager;
    return medusa ? BP27WindowingModeWindowed : BP27WindowingModeOff;
}

static void bp27s_apply_mode(BP27WindowingMode mode) {
    BP27WindowingMode fromMode = bp27s_current_mode();
    if (mode != BP27WindowingModeStageManager) {
        CFPreferencesSetAppValue(kKeyPrevNonStage, (__bridge CFNumberRef)@(mode), kSBDomain);
    } else if (fromMode != BP27WindowingModeStageManager) {
        CFPreferencesSetAppValue(kKeyPrevNonStage, (__bridge CFNumberRef)@(fromMode), kSBDomain);
    }
    BOOL medusa = (mode != BP27WindowingModeOff);
    BOOL chamois = (mode == BP27WindowingModeStageManager);
    bp27s_set_pref_bool(kKeyMedusaEnabled, medusa);
    bp27s_set_pref_bool(kKeyChamoisEnabled, chamois);
    [[NSNotificationCenter defaultCenter] postNotificationName:kEnablementChangedNotif object:nil];
    notify_post(kModeChangedDarwin);
    os_log(gLog, "Backport27Settings: applied windowing mode %ld (medusa=%d chamois=%d)",
           (long)mode, medusa ? 1 : 0, chamois ? 1 : 0);
}

// Dynamic PSSpecifier builders (no hard link requirement against private Preferences.framework).
static id bp27s_group_specifier(NSString *name, NSString *specId, NSString *footer, BOOL isRadioGroup) {
    Class PSSpec = NSClassFromString(@"PSSpecifier");
    if (!PSSpec) return nil;
    id spec = ((id (*)(id, SEL, id, id))objc_msgSend)(
        PSSpec, @selector(groupSpecifierWithID:name:), specId, name);
    if (!spec) return nil;
    if (footer.length) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(
            spec, @selector(setProperty:forKey:), footer, @"footerText");
    }
    if (isRadioGroup) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(
            spec, @selector(setProperty:forKey:), @YES, @"isRadioGroup");
    }
    return spec;
}

static id bp27s_radio_item(NSString *title, NSString *specId, id target) {
    Class PSSpec = NSClassFromString(@"PSSpecifier");
    if (!PSSpec) return nil;
    // PSListItemCell = 3
    id spec = ((id (*)(id, SEL, id, id, SEL, SEL, Class, NSInteger, Class, BOOL))objc_msgSend)(
        PSSpec,
        @selector(preferenceSpecifierNamed:target:set:get:detail:cell:edit:),
        title, target, NULL, NULL, Nil, 3, Nil, NO);
    if (!spec) return nil;
    ((void (*)(id, SEL, id, id))objc_msgSend)(
        spec, @selector(setProperty:forKey:), specId, @"id");
    return spec;
}

static id bp27s_switch_specifier(NSString *title, NSString *key, BOOL defaultVal, id target) {
    Class PSSpec = NSClassFromString(@"PSSpecifier");
    if (!PSSpec) return nil;
    // PSSwitchCell = 6
    id spec = ((id (*)(id, SEL, id, id, SEL, SEL, Class, NSInteger, Class, BOOL))objc_msgSend)(
        PSSpec,
        @selector(preferenceSpecifierNamed:target:set:get:detail:cell:edit:),
        title, target,
        @selector(setPreferenceValue:specifier:),
        @selector(readPreferenceValue:),
        Nil, 6, Nil, NO);
    if (!spec) return nil;
    ((void (*)(id, SEL, id, id))objc_msgSend)(
        spec, @selector(setProperty:forKey:), @"com.apple.springboard", @"defaults");
    ((void (*)(id, SEL, id, id))objc_msgSend)(
        spec, @selector(setProperty:forKey:), key, @"key");
    ((void (*)(id, SEL, id, id))objc_msgSend)(
        spec, @selector(setProperty:forKey:), @(defaultVal), @"default");
    ((void (*)(id, SEL, id, id))objc_msgSend)(
        spec, @selector(setProperty:forKey:), [@"BP27_OPT_" stringByAppendingString:key], @"id");
    return spec;
}

static NSString *bp27s_spec_id(id spec) {
    if (!spec || ![spec respondsToSelector:@selector(propertyForKey:)]) return nil;
    return ((id (*)(id, SEL, id))objc_msgSend)(spec, @selector(propertyForKey:), @"id");
}

static void bp27s_update_radio_selection(id controller, NSArray *specs) {
    BP27WindowingMode mode = bp27s_current_mode();
    NSString *selectedId = @"BP27_MODE_WINDOWED";
    if (mode == BP27WindowingModeOff) selectedId = @"BP27_MODE_OFF";
    else if (mode == BP27WindowingModeStageManager) selectedId = @"BP27_MODE_STAGE";

    id group = nil;
    id checked = nil;
    for (id spec in specs) {
        NSString *sid = bp27s_spec_id(spec);
        if ([sid isEqualToString:@"BP27_MODE_GROUP"]) group = spec;
        else if ([sid isEqualToString:selectedId]) checked = spec;
    }
    if (group && checked) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(
            group, @selector(setProperty:forKey:), checked, @"radioGroupCheckedSpecifier");
    }
    (void)controller;
}

static NSArray *bp27s_build_extra_specifiers(id controller) {
    NSMutableArray *extra = [NSMutableArray array];

    id modeGroup = bp27s_group_specifier(
        @"Windowing Mode (iPadOS 27.3.1)",
        @"BP27_MODE_GROUP",
        @"Uses iPadOS 27.3.1 SBAppSwitcherDefaults keys (SBMedusaMultitaskingEnabled & SBChamoisWindowingEnabled). "
         "Stage Manager runs natively via the bypassed education gate; Windowed Apps sets the 27.3.1 mode flag for Backport27 as its SBWindowing engine is lifted.",
        YES);
    if (modeGroup) {
        id offItem = bp27s_radio_item(@"Off", @"BP27_MODE_OFF", controller);
        id winItem = bp27s_radio_item(@"Windowed Apps", @"BP27_MODE_WINDOWED", controller);
        id smItem = bp27s_radio_item(@"Stage Manager", @"BP27_MODE_STAGE", controller);
        if (offItem && winItem && smItem) {
            [extra addObject:modeGroup];
            [extra addObject:offItem];
            [extra addObject:winItem];
            [extra addObject:smItem];
            bp27s_update_radio_selection(controller, extra);
        }
    }

    id optGroup = bp27s_group_specifier(
        @"Windowing Options (iPadOS 27.3.1)",
        @"BP27_OPT_GROUP",
        @"Stored natively in com.apple.springboard under exact iPadOS 27.3.1 (24C101) defaults keys.",
        NO);
    if (optGroup) {
        id s1 = bp27s_switch_specifier(@"Double-Tap Window Top to Zoom", kKeyDoubleTapZoom, NO, controller);
        id s2 = bp27s_switch_specifier(@"Restore Previous Windows", kKeyRestoreWindows, YES, controller);
        id s3 = bp27s_switch_specifier(@"Auto-Create Stage on External Display", kKeyAutoStageExternal, NO, controller);
        id s4 = bp27s_switch_specifier(@"Sync Mirroring on Mode Change", kKeySyncMirroring, YES, controller);
        if (s1 && s2 && s3 && s4) {
            [extra addObject:optGroup];
            [extra addObject:s1];
            [extra addObject:s2];
            [extra addObject:s3];
            [extra addObject:s4];
        }
    }

    id dispGroup = bp27s_group_specifier(
        @"Strip & Dock Visibility (iPadOS 27.3.1)",
        @"BP27_VIS_GROUP",
        @"Controls Recent Apps strip and Dock auto-hide on built-in and external displays.",
        NO);
    if (dispGroup) {
        id v1 = bp27s_switch_specifier(@"Hide Recent Apps (Built-In)", kKeyHideStrips, NO, controller);
        id v2 = bp27s_switch_specifier(@"Hide Dock (Built-In)", kKeyHideDock, NO, controller);
        id v3 = bp27s_switch_specifier(@"Hide Recent Apps (External)", kKeyHideStripsExt, NO, controller);
        id v4 = bp27s_switch_specifier(@"Hide Dock (External)", kKeyHideDockExt, NO, controller);
        if (v1 && v2 && v3 && v4) {
            [extra addObject:dispGroup];
            [extra addObject:v1];
            [extra addObject:v2];
            [extra addObject:v3];
            [extra addObject:v4];
        }
    }

    return extra;
}

// Hook: -[DBSMultitaskingContinuousExposeController setContinuousExposeEnabled:specifier:]
static void bp27s_setContinuousExposeEnabled(id self, SEL _cmd, id value, id specifier) {
    if (!bp27s_on("smtoggle")) {
        ((void (*)(id, SEL, id, id))gOrigSetCEEnabled)(self, _cmd, value, specifier);
        return;
    }
    BOOL enabled = [value boolValue];
    // Write SBChamoisWindowingEnabled directly (never touch EverEnabled / education sheet).
    SEL setPrefSel = @selector(setPreferenceValue:specifier:);
    if ([self respondsToSelector:setPrefSel]) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(self, setPrefSel, value, specifier);
    } else {
        bp27s_set_pref_bool(kKeyChamoisEnabled, enabled);
    }
    if (enabled) {
        bp27s_set_pref_bool(kKeyMedusaEnabled, YES);
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:kEnablementChangedNotif object:nil];
    notify_post(kModeChangedDarwin);

    // Keep our 27.3.1 radio selection in sync if native settings rows are present.
    if (bp27s_on("native_settings") && [self respondsToSelector:@selector(reloadSpecifiers)]) {
        ((void (*)(id, SEL))objc_msgSend)(self, @selector(reloadSpecifiers));
    }
    os_log(gLog, "Backport27Settings: switch wrote SBChamoisWindowingEnabled=%d (education gate bypassed)", enabled ? 1 : 0);
}

// Hook: -[DBSMultitaskingContinuousExposeController specifiers]
static id bp27s_specifiers(id self, SEL _cmd) {
    id origSpecs = ((id (*)(id, SEL))gOrigSpecifiers)(self, _cmd);
    if (!bp27s_on("native_settings") || ![origSpecs isKindOfClass:[NSArray class]]) {
        return origSpecs;
    }
    NSArray *arr = (NSArray *)origSpecs;
    for (id spec in arr) {
        if ([bp27s_spec_id(spec) isEqualToString:@"BP27_MODE_GROUP"]) {
            bp27s_update_radio_selection(self, arr);
            return origSpecs;
        }
    }
    NSMutableArray *combined = [arr mutableCopy];
    [combined addObjectsFromArray:bp27s_build_extra_specifiers(self)];

    Ivar iv = class_getInstanceVariable([self class], "_specifiers");
    if (!iv) iv = class_getInstanceVariable(class_getSuperclass([self class]), "_specifiers");
    if (iv) {
        object_setIvar(self, iv, combined);
    }
    return combined;
}

// Hook: -[PSListController tableView:didSelectRowAtIndexPath:] installed on DBSMultitaskingContinuousExposeController
static void bp27s_didSelectRow(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    if (bp27s_on("native_settings") && [self respondsToSelector:@selector(specifierAtIndexPath:)]) {
        id spec = ((id (*)(id, SEL, id))objc_msgSend)(self, @selector(specifierAtIndexPath:), indexPath);
        NSString *sid = bp27s_spec_id(spec);
        if ([sid hasPrefix:@"BP27_MODE_"]) {
            BP27WindowingMode mode = BP27WindowingModeWindowed;
            if ([sid isEqualToString:@"BP27_MODE_OFF"]) mode = BP27WindowingModeOff;
            else if ([sid isEqualToString:@"BP27_MODE_STAGE"]) mode = BP27WindowingModeStageManager;
            bp27s_apply_mode(mode);
            [tableView deselectRowAtIndexPath:indexPath animated:YES];
            if ([self respondsToSelector:@selector(reloadSpecifiers)]) {
                ((void (*)(id, SEL))objc_msgSend)(self, @selector(reloadSpecifiers));
            }
            return;
        }
    }
    if (gOrigDidSelectRow) {
        ((void (*)(id, SEL, id, id))gOrigDidSelectRow)(self, _cmd, tableView, indexPath);
    }
}

// Hook: -[DBSHomeScreenPadListController continuousExposeState:]
static id bp27s_continuousExposeState(id self, SEL _cmd, id specifier) {
    if (!bp27s_on("native_settings")) {
        return ((id (*)(id, SEL, id))gOrigCEState)(self, _cmd, specifier);
    }
    switch (bp27s_current_mode()) {
        case BP27WindowingModeStageManager: return @"Stage Manager";
        case BP27WindowingModeWindowed:     return @"Windowed Apps";
        case BP27WindowingModeOff:
        default:                            return @"Off";
    }
}

static void bp27s_replace(Class cls, SEL sel, IMP imp, const char *types, IMP *outOrig) {
    Method m = class_getInstanceMethod(cls, sel);
    if (m) {
        IMP old = method_getImplementation(m);
        if (outOrig) *outOrig = old;
        if (!class_addMethod(cls, sel, imp, method_getTypeEncoding(m) ?: types)) {
            method_setImplementation(m, imp);
        }
    } else if (types) {
        class_addMethod(cls, sel, imp, types);
    }
}

static void bp27s_install_if_ready(void) {
    @synchronized ([NSObject class]) {
        if (gHookedDBS) return;
        Class dbsCtrl = objc_getClass("DBSMultitaskingContinuousExposeController");
        if (!dbsCtrl) return;
        gHookedDBS = YES;

        bp27s_replace(dbsCtrl, @selector(setContinuousExposeEnabled:specifier:),
                      (IMP)bp27s_setContinuousExposeEnabled, "v@:@@", &gOrigSetCEEnabled);
        bp27s_replace(dbsCtrl, @selector(specifiers),
                      (IMP)bp27s_specifiers, "@@:", &gOrigSpecifiers);
        bp27s_replace(dbsCtrl, @selector(tableView:didSelectRowAtIndexPath:),
                      (IMP)bp27s_didSelectRow, "v@:@@", &gOrigDidSelectRow);

        Class hsPadCtrl = objc_getClass("DBSHomeScreenPadListController");
        if (hsPadCtrl && class_getInstanceMethod(hsPadCtrl, @selector(continuousExposeState:))) {
            bp27s_replace(hsPadCtrl, @selector(continuousExposeState:),
                          (IMP)bp27s_continuousExposeState, "@@:@", &gOrigCEState);
        }
        os_log(gLog, "Backport27Settings: hooked DisplayAndBrightnessSettings (education bypass + native 27.3.1 multitasking rows)");
    }
}

static void bp27s_image_added(const struct mach_header *mh, intptr_t slide) {
    (void)slide;
    if (gHookedDBS) return;
    Dl_info info;
    if (!dladdr(mh, &info) || !info.dli_fname) return;
    if (strstr(info.dli_fname, "DisplayAndBrightnessSettings")) {
        dispatch_async(dispatch_get_main_queue(), ^{
            bp27s_install_if_ready();
        });
    }
}

__attribute__((constructor)) static void bp27_settings_init(void) {
    @autoreleasepool {
        gLog = os_log_create("com.infernowolf19.backport27", "settings");
        NSString *tmp = ROOT_PATH_NS(@"/tmp");
        snprintf(gTmpDir, sizeof(gTmpDir), "%s", tmp.fileSystemRepresentation ?: "/var/jb/tmp");

        char build[64] = {0};
        size_t len = sizeof(build) - 1;
        (void)sysctlbyname("kern.osversion", build, &len, NULL, 0);
        if (![kTargetBuild isEqualToString:[NSString stringWithUTF8String:build]]) {
            os_log(gLog, "Backport27Settings: skipping build %s (expected 20A8372)", build);
            return;
        }
        if (!bp27s_on("all")) {
            os_log(gLog, "Backport27Settings: disabled by Backport27.off.all");
            return;
        }

        bp27s_install_if_ready();
        if (gHookedDBS) return;

        [[NSNotificationCenter defaultCenter] addObserverForName:NSBundleDidLoadNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            (void)note;
            bp27s_install_if_ready();
        }];
        _dyld_register_func_for_add_image(bp27s_image_added);
    }
}
