// BP27AV.m - Backport27 AVKit second-screen routing component (iPadOS 27.3.1 -> 16.0 / 20A8372).
// Loaded strictly into processes that link com.apple.AVKit.
// Prevents AVPlayerViewController from hijacking playback onto an extended ("main-like") external display.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <os/log.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <string.h>

static os_log_t gAVLog;
static IMP gOrigUpdateReady;
static IMP gOrigAddConnection;

static bool bp27av_exists(const char *path) {
    struct stat st;
    return path && stat(path, &st) == 0;
}

static bool bp27av_disabled(void) {
    return bp27av_exists("/var/jb/tmp/Backport27.off.all") ||
           bp27av_exists("/var/jb/tmp/Backport27.off.av");
}

static bool bp27av_is_target_build(void) {
    char build[64] = {0};
    size_t len = sizeof(build) - 1;
    if (sysctlbyname("kern.osversion", build, &len, NULL, 0) != 0) return false;
    return strcmp(build, "20A8372") == 0;
}

static BOOL bp27av_has_extended_mainlike_screen(void) {
    UIScreen *main = [UIScreen mainScreen];
    SEL selMainLike = NSSelectorFromString(@"_isMainLikeScreen");
    for (UIScreen *s in [UIScreen screens]) {
        if (s == main) continue;
        if ([s respondsToSelector:selMainLike] && ((BOOL (*)(id, SEL))objc_msgSend)(s, selMainLike)) {
            return YES;
        }
    }
    return NO;
}

static void bp27av_updateReady(id self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigUpdateReady)(self, _cmd);
    if (bp27av_disabled() || !bp27av_has_extended_mainlike_screen()) return;
    Ivar iv = class_getInstanceVariable(object_getClass(self), "_secondScreenConnection");
    if (!iv) return;
    const char *enc = ivar_getTypeEncoding(iv);
    if (!enc || enc[0] != '@') return;
    id conn = object_getIvar(self, iv);
    if (conn && [conn respondsToSelector:@selector(isReadyToConnect)] &&
        [conn respondsToSelector:@selector(setReadyToConnect:)]) {
        if (((BOOL (*)(id, SEL))objc_msgSend)(conn, @selector(isReadyToConnect))) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(conn, @selector(setReadyToConnect:), NO);
            os_log_debug(gAVLog, "suppressed AVKit second-screen hijack on extended main-like display");
        }
    }
}

static id bp27av_addConnection(id self, SEL _cmd, id player, id playerLayer) {
    id conn = ((id (*)(id, SEL, id, id))gOrigAddConnection)(self, _cmd, player, playerLayer);
    if (!bp27av_disabled() && bp27av_has_extended_mainlike_screen() && conn) {
        if ([conn respondsToSelector:@selector(setReadyToConnect:)]) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(conn, @selector(setReadyToConnect:), NO);
        }
    }
    return conn;
}

static bool bp27av_replace(Class cls, SEL sel, IMP newImp, IMP *outOrig) {
    if (!cls) return false;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return false;
    IMP prev = class_replaceMethod(cls, sel, newImp, method_getTypeEncoding(m));
    if (!prev) prev = method_getImplementation(m);
    if (outOrig) *outOrig = prev;
    return true;
}

__attribute__((constructor)) static void bp27av_init(void) {
    @autoreleasepool {
        gAVLog = os_log_create("com.infernowolf19.backport27", "avkit");
        if (!bp27av_is_target_build() || bp27av_disabled()) return;
        int installed = 0;
        if (bp27av_replace(objc_getClass("AVPlayerViewController"),
                           NSSelectorFromString(@"_updateSecondScreenConnectionReadyToConnect"),
                           (IMP)bp27av_updateReady, &gOrigUpdateReady)) {
            installed++;
        }
        if (bp27av_replace(objc_getClass("AVSecondScreenController"),
                           NSSelectorFromString(@"addConnectionForPlayer:playerLayer:"),
                           (IMP)bp27av_addConnection, &gOrigAddConnection)) {
            installed++;
        }
        if (installed > 0) os_log_info(gAVLog, "Backport27AV loaded (%d hook(s))", installed);
    }
}
