// BP27BBD.m - Backport27 backboardd daemon component (iPadOS 27.3.1 -> 16.0 / 20A8372).
// Loaded strictly into backboardd via Backport27BBD.plist (arm64e).
//
// Faithful 27.3.1 changes ported (see specs/SLICE1-DAEMONS.md):
//   1. Multi-display pointer exit events (BKMousePointerController): when the pointer leaves a display,
//      post pointerState=3 exit events to global event routes registered on the exited display and
//      unpin pinned global destinations on display change.
//   2. Per-destination clone mirroring request cache (BKDisplayCloneMirroringManager / RequestCache model):
//      serves SetCloneMirroringModeForDestinationDisplay / RemoveCloneMirroringModeForDestinationDisplay
//      on the BKS display service MIG channel with PID death watchers and prevailing first-request-wins
//      semantics, applying mode 0..3 inside BKTVOutController's updateClone decision tree.

#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import <mach/mach.h>
#import <mach/mach_time.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach/mig.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <os/log.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <unistd.h>
#include <substrate.h>

extern int proc_pidpath(int pid, void *buffer, uint32_t buffersize);
extern NDR_record_t NDR_record;
static mach_msg_header_t *(*gFnGetMsg)(void *dmsg, size_t *sizeOut);

#if __has_feature(ptrauth_calls)
#include <ptrauth.h>
static void *bp27bbd_sign(uintptr_t a) {
    return ptrauth_sign_unauthenticated((void *)a, ptrauth_key_function_pointer, 0);
}
#else
static void *bp27bbd_sign(uintptr_t a) { return (void *)a; }
#endif

// Verified 20A8372 backboardd VM offsets (PIE base 0x100000000).
static const uintptr_t kVM_Handler     = 0x100026d14;
static const uintptr_t kVM_Subsystem   = 0x1000e56a8;
static const uintptr_t kVM_UpdateClone = 0x10004c930;
static const uintptr_t kVM_Reapply     = 0x10004cffc;
static const uintptr_t kVM_Shared      = 0x10004ce50;

static const uintptr_t kVM_PtrProcessOne = 0x100050c34;
static const uintptr_t kVM_PtrLinkExit   = 0x100054278;
static const uintptr_t kVM_PosterInit    = 0x100024d1c;
static const uintptr_t kVM_PosterFlush   = 0x100024f08;

// BKS display service MIG IDs (27.3.1 / 16.2+, subsystem start 0x5b9168).
enum {
    BP27BBD_SUBSYSTEM_START = 0x5b9168u,
    BP27BBD_MSG_SET         = 0x5b9fa0u,
    BP27BBD_MSG_REMOVE      = 0x5b9fa1u,
    BP27BBD_MAX_UUID        = 256u,
};

static os_log_t gBBDLog;
static intptr_t gSlide;
static uintptr_t gSubsystemAddr;
static pthread_mutex_t gCloneMu = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t gHookMu  = PTHREAD_MUTEX_INITIALIZER;

static void (*gOrigHandler)(void *, unsigned long, void *, int);
static void (*gOrigUpdateClone)(id, id);
static void (*gFnReapply)(id);
static id (*gFnShared)(Class);
static void *(*gFnPosterInit)(void *, void *);
static void (*gFnPosterFlush)(void *);

static void (*gOrigProcessOne)(id, SEL, unsigned long long, BOOL);
static void (*gOrigLinkExit)(id, SEL, id);

// BKMousePointerController ivars
static Ivar gIvAccum, gIvRegion, gIvMonitor, gIvRoutes, gIvPinned, gIvConfig;
static Ivar gIvRDest, gIvDPID, gIvDDisplay, gIvDSender;
static Class gPosterClass;
static char gWithinKey;
static NSString *gLastDisplay;

static bool file_exists(const char *path) {
    struct stat st;
    return path && stat(path, &st) == 0;
}

static bool bp27bbd_disabled(const char *sub) {
    if (file_exists("/var/jb/tmp/Backport27.off.all")) return true;
    if (file_exists("/var/jb/tmp/Backport27.off.bbd")) return true;
    if (!sub || !sub[0]) return false;
    char buf[160];
    snprintf(buf, sizeof(buf), "/var/jb/tmp/Backport27.off.%s", sub);
    return file_exists(buf);
}

static bool is_target_build(void) {
    char build[64] = {0};
    size_t len = sizeof(build) - 1;
    if (sysctlbyname("kern.osversion", build, &len, NULL, 0) != 0) return false;
    return strcmp(build, "20A8372") == 0;
}

static bool is_pid_binary_suffix(pid_t pid, const char *suffix) {
    if (pid <= 0 || !suffix) return false;
    char path[1024] = {0};
    if (proc_pidpath(pid, path, sizeof(path)) <= 0) return false;
    size_t n = strlen(path), s = strlen(suffix);
    return n >= s && strcmp(path + n - s, suffix) == 0;
}

// ------------------------------------------------------------------ Clone Mirroring Request Cache

@interface BP27CloneReq : NSObject
@property (nonatomic) pid_t pid;
@property (nonatomic, copy) NSString *uuid;
@property (nonatomic) uint64_t mode;
@end
@implementation BP27CloneReq
@end

static NSMutableArray<BP27CloneReq *> *gOrder;
static NSMutableDictionary<NSString *, BP27CloneReq *> *gPrevailing;
static NSMutableDictionary<NSNumber *, dispatch_source_t> *gWatchers;

static void clone_rebuild_locked(void) {
    [gPrevailing removeAllObjects];
    for (BP27CloneReq *req in gOrder) {
        if (!gPrevailing[req.uuid]) {
            gPrevailing[req.uuid] = req;
        }
    }
}

static void clone_remove_pid_locked(pid_t pid) {
    NSMutableArray<BP27CloneReq *> *keep = [NSMutableArray array];
    for (BP27CloneReq *r in gOrder) {
        if (r.pid != pid) [keep addObject:r];
    }
    [gOrder setArray:keep];
    NSNumber *key = @(pid);
    dispatch_source_t src = gWatchers[key];
    if (src) {
        dispatch_source_cancel(src);
        [gWatchers removeObjectForKey:key];
    }
    clone_rebuild_locked();
}

static void clone_reapply_async(void) {
    Class tvCls = objc_getClass("BKTVOutController");
    if (!tvCls || !gFnShared || !gFnReapply) return;
    id ctrl = gFnShared(tvCls);
    if (!ctrl) return;
    Ivar ivQ = class_getInstanceVariable(object_getClass(ctrl), "_workQueue");
    dispatch_queue_t q = ivQ ? (dispatch_queue_t)object_getIvar(ctrl, ivQ) : nil;
    if (q) {
        dispatch_async(q, ^{ gFnReapply(ctrl); });
    }
}

static void clone_watch_pid_locked(pid_t pid) {
    NSNumber *key = @(pid);
    if (gWatchers[key]) return;
    dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t)pid,
                                                   DISPATCH_PROC_EXIT, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0));
    if (!src) return;
    dispatch_source_set_event_handler(src, ^{
        pthread_mutex_lock(&gCloneMu);
        clone_remove_pid_locked(pid);
        pthread_mutex_unlock(&gCloneMu);
        os_log_info(gBBDLog, "clone mirror requests removed for exited pid %d", pid);
        clone_reapply_async();
    });
    gWatchers[key] = src;
    dispatch_resume(src);
}

static void clone_set_locked(pid_t pid, NSString *uuid, uint32_t mode) {
    BP27CloneReq *existing = nil;
    for (BP27CloneReq *r in gOrder) {
        if (r.pid == pid && [r.uuid isEqualToString:uuid]) { existing = r; break; }
    }
    if (existing) {
        existing.mode = mode;
    } else {
        BP27CloneReq *req = [BP27CloneReq new];
        req.pid = pid;
        req.uuid = uuid;
        req.mode = mode;
        [gOrder addObject:req];
    }
    clone_watch_pid_locked(pid);
    clone_rebuild_locked();
}

static void clone_remove_locked(pid_t pid, NSString *uuid) {
    NSMutableArray<BP27CloneReq *> *keep = [NSMutableArray array];
    for (BP27CloneReq *r in gOrder) {
        if (!(r.pid == pid && [r.uuid isEqualToString:uuid])) [keep addObject:r];
    }
    [gOrder setArray:keep];
    clone_rebuild_locked();
}

static void hook_updateClone(id c, id d) {
    if (bp27bbd_disabled("clone") || !d) {
        gOrigUpdateClone(c, d);
        return;
    }
    NSString *uuid = [d respondsToSelector:@selector(uniqueId)] ? ((id (*)(id, SEL))objc_msgSend)(d, @selector(uniqueId)) : nil;
    BP27CloneReq *req = nil;
    if ([uuid isKindOfClass:[NSString class]]) {
        pthread_mutex_lock(&gCloneMu);
        req = gPrevailing[uuid];
        pthread_mutex_unlock(&gCloneMu);
    }
    if (!req) {
        gOrigUpdateClone(c, d);
        return;
    }
    Ivar iv = class_getInstanceVariable(object_getClass(c), "_queue_currentCloneMirroringClient");
    if (!iv) {
        gOrigUpdateClone(c, d);
        return;
    }
    pthread_mutex_lock(&gHookMu);
    id saved = object_getIvar(c, iv);
    object_setIvar(c, iv, req);
    gOrigUpdateClone(c, d);
    object_setIvar(c, iv, saved);
    pthread_mutex_unlock(&gHookMu);
}

// ------------------------------------------------------------------ MIG Handler

typedef struct {
    mach_msg_header_t Head;
    NDR_record_t NDR;
    uint32_t len;
    char data[BP27BBD_MAX_UUID + 8];
} BP27CloneMsg;

typedef struct {
    mach_msg_header_t Head;
    NDR_record_t NDR;
    kern_return_t RetCode;
} BP27CloneReply;

static kern_return_t serve_clone_execute(mach_msg_header_t *in) {
    if (bp27bbd_disabled("clone")) return KERN_FAILURE;
    BP27CloneMsg *q = (BP27CloneMsg *)in;
    uint32_t size = in->msgh_size;
    bool isSet = (in->msgh_id == BP27BBD_MSG_SET);
    if ((in->msgh_bits & MACH_MSGH_BITS_COMPLEX) || size < 0x24 || size > sizeof(BP27CloneMsg)) return MIG_BAD_ARGUMENTS;
    uint32_t len = q->len;
    uint32_t padded = (len + 3u) & ~3u;
    if (len < 2 || len > BP27BBD_MAX_UUID || (uint32_t)(0x24 + padded + (isSet ? 4 : 0)) > size) return MIG_BAD_ARGUMENTS;
    if (q->data[len - 1] != 0 || memchr(q->data, 0, len) != q->data + len - 1) return MIG_BAD_ARGUMENTS;
    mach_msg_audit_trailer_t *tr = (mach_msg_audit_trailer_t *)((char *)in + ((size + 3u) & ~3u));
    if (tr->msgh_trailer_type != MACH_MSG_TRAILER_FORMAT_0 || tr->msgh_trailer_size < sizeof(mach_msg_audit_trailer_t)) {
        return MIG_BAD_ARGUMENTS;
    }
    pid_t pid = (pid_t)tr->msgh_audit.val[5];
    uid_t euid = (uid_t)tr->msgh_audit.val[1];
    if (!is_pid_binary_suffix(pid, "/SpringBoard") || (euid != 0 && euid != 501)) {
        return KERN_NO_ACCESS;
    }
    NSString *uuid = [NSString stringWithUTF8String:q->data];
    if (!uuid.length) return MIG_BAD_ARGUMENTS;
    uint32_t mode = 0;
    if (isSet) {
        memcpy(&mode, q->data + padded, 4);
        if (mode > 3) return MIG_BAD_ARGUMENTS;
    }
    pthread_mutex_lock(&gCloneMu);
    if (isSet) clone_set_locked(pid, uuid, mode);
    else clone_remove_locked(pid, uuid);
    pthread_mutex_unlock(&gCloneMu);
    clone_reapply_async();
    return KERN_SUCCESS;
}

static void serve_clone_reply(mach_msg_header_t *hdr) {
    BP27CloneReply reply;
    memset(&reply, 0, sizeof(reply));
    reply.Head.msgh_bits = hdr->msgh_bits & 0x1f;
    reply.Head.msgh_size = sizeof(reply);
    reply.Head.msgh_remote_port = hdr->msgh_remote_port;
    reply.Head.msgh_id = hdr->msgh_id + 100;
    reply.NDR = NDR_record;
    kern_return_t kr = serve_clone_execute(hdr);
    reply.RetCode = kr;
    if (kr != KERN_SUCCESS) {
        hdr->msgh_remote_port = MACH_PORT_NULL;
        mach_msg_destroy(hdr);
    }
    if (reply.Head.msgh_remote_port) {
        mach_msg_option_t opt = ((reply.Head.msgh_bits & 0x1f) == MACH_MSG_TYPE_MOVE_SEND_ONCE)
            ? MACH_SEND_MSG : (MACH_SEND_MSG | MACH_SEND_TIMEOUT);
        if (mach_msg(&reply.Head, opt, sizeof(reply), 0, MACH_PORT_NULL, 0, MACH_PORT_NULL) != KERN_SUCCESS) {
            mach_msg_destroy(&reply.Head);
        }
    }
}

static void hook_handler(void *ctx, unsigned long reason, void *dmsg, int err) {
    if ((uintptr_t)ctx == gSubsystemAddr && reason == 2 && dmsg && gFnGetMsg && !bp27bbd_disabled("clone")) {
        mach_msg_header_t *hdr = gFnGetMsg(dmsg, NULL);
        if (hdr && (hdr->msgh_id == (mach_msg_id_t)BP27BBD_MSG_SET || hdr->msgh_id == (mach_msg_id_t)BP27BBD_MSG_REMOVE)) {
            @autoreleasepool { serve_clone_reply(hdr); }
            return;
        }
    }
    gOrigHandler(ctx, reason, dmsg, err);
}

// ------------------------------------------------------------------ Multi-display Pointer Exit

static bool route_within(id route) {
    return [objc_getAssociatedObject(route, &gWithinKey) boolValue];
}

static void route_set_within(id route, bool v) {
    if (route_within(route) == v) return;
    objc_setAssociatedObject(route, &gWithinKey, v ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static int dest_pid(id dest) {
    return (dest && gIvDPID) ? *(int *)((uint8_t *)(__bridge void *)dest + ivar_getOffset(gIvDPID)) : 0;
}

static void exit_global_routes(id self, NSString *only, NSString *except, bool exitPinned, unsigned long long ts) {
    if (!gIvRoutes || !gIvRDest || !gIvConfig) return;
    NSDictionary *byDisplay = object_getIvar(self, gIvRoutes);
    if (![byDisplay isKindOfClass:[NSDictionary class]] || byDisplay.count == 0) return;
    NSMutableSet *pinned = gIvPinned ? object_getIvar(self, gIvPinned) : nil;
    id acc = gIvAccum ? object_getIvar(self, gIvAccum) : nil;
    id config = object_getIvar(self, gIvConfig);
    void *poster = NULL;
    bool includePointerUID = file_exists("/var/jb/tmp/Backport27.pointerexit.pointeruid");

    for (NSString *key in byDisplay.allKeys) {
        if (except && [key isEqual:except]) continue;
        for (id route in [byDisplay[key] copy]) {
            if (!route_within(route)) continue;
            id dest = object_getIvar(route, gIvRDest);
            if (!dest) continue;
            if (only) {
                NSString *du = gIvDDisplay ? object_getIvar(dest, gIvDDisplay) : nil;
                NSString *label = du.length ? du : @"<main>";
                if (![key isEqual:only] && ![label isEqual:only]) continue;
            }
            bool isPinned = pinned && [pinned containsObject:dest];
            if (isPinned && !exitPinned) continue;
            if (!includePointerUID && is_pid_binary_suffix(dest_pid(dest), "/pointeruid")) {
                route_set_within(route, false);
                continue;
            }
            if (!poster) {
                id disp = [config respondsToSelector:@selector(eventDispatcher)] ? ((id (*)(id, SEL))objc_msgSend)(config, @selector(eventDispatcher)) : nil;
                if (!disp || !gPosterClass || !gFnPosterInit || !gFnPosterFlush) return;
                poster = gFnPosterInit((__bridge_retained void *)[gPosterClass alloc], (__bridge void *)disp);
                if (!poster) return;
            }
            route_set_within(route, false);
            long long orient = ((long long (*)(id, SEL, id))objc_msgSend)(self, @selector(_locked_orientationForDisplayUUID:), key);
            void *ev = ((void *(*)(id, SEL, id, unsigned long long, id))objc_msgSend)(self, @selector(_locked_exitEventForEventContext:timestamp:poster:), dest, ts, (__bridge id)poster);
            if (ev && acc) {
                ((void (*)(id, SEL, unsigned long long, void *, long long, void *))objc_msgSend)(
                    acc, @selector(appendSubeventsForEventTypeMask:toTopLevelEvent:interfaceOrientation:getEventSummary:),
                    0x8f4, ev, orient, NULL);
            }
            if (gIvDSender) object_setIvar(dest, gIvDSender, nil);
            if (isPinned) [pinned removeObject:dest];
        }
    }
    if (poster) {
        gFnPosterFlush(poster);
        (void)CFBridgingRelease(poster);
    }
}

static void hook_processOne(id self, SEL _cmd, unsigned long long ts, BOOL d) {
    bool on = !bp27bbd_disabled("pointerexit");
    long long reason = -1;
    if (on && gIvAccum) {
        id acc = object_getIvar(self, gIvAccum);
        if (acc) reason = ((long long (*)(id, SEL))objc_msgSend)(acc, @selector(hitTestReason));
    }
    gOrigProcessOne(self, _cmd, ts, d);
    if (!on || !gIvRegion || !gIvRoutes) return;
    id region = object_getIvar(self, gIvRegion);
    NSString *cur = region ? ((id (*)(id, SEL))objc_msgSend)(region, @selector(displayUUID)) : nil;
    if (![cur isKindOfClass:[NSString class]]) return;
    id mon = gIvMonitor ? object_getIvar(self, gIvMonitor) : nil;
    if (mon && !((id (*)(id, SEL, id))objc_msgSend)(mon, @selector(immutableDisplayForUUID:), cur)) return;
    NSDictionary *byDisplay = object_getIvar(self, gIvRoutes);
    if (![byDisplay isKindOfClass:[NSDictionary class]]) return;
    if (gLastDisplay && ![gLastDisplay isEqualToString:cur]) {
        os_log_debug(gBBDLog, "pointer display changed %{public}@ -> %{public}@ (reason=%lld)", gLastDisplay, cur, reason);
    }
    gLastDisplay = [cur copy];
    if (reason == 1) exit_global_routes(self, nil, cur, true, ts);
    for (id route in [byDisplay[cur] copy]) route_set_within(route, true);
}

static void hook_linkExit(id self, SEL _cmd, id uuid) {
    gOrigLinkExit(self, _cmd, uuid);
    if (bp27bbd_disabled("pointerexit")) return;
    exit_global_routes(self, [uuid isKindOfClass:[NSString class]] ? uuid : nil, nil, false, mach_absolute_time());
}

// ------------------------------------------------------------------ Constructor

__attribute__((constructor)) static void bp27bbd_init(void) {
    @autoreleasepool {
        gBBDLog = os_log_create("com.infernowolf19.backport27", "backboardd");
        const char *pn = getprogname();
        if (!pn || strcmp(pn, "backboardd") != 0) return;
        if (!is_target_build()) {
            os_log_error(gBBDLog, "skipping Backport27BBD: not build 20A8372");
            return;
        }
        if (bp27bbd_disabled(NULL)) {
            os_log_info(gBBDLog, "Backport27BBD disabled by kill switch");
            return;
        }
        intptr_t execSlide = -1;
        uint32_t execIdx = UINT32_MAX;
        const char *img0Name = _dyld_get_image_name(0);
        uint32_t imgCount = _dyld_image_count();
        for (uint32_t i = 0; i < imgCount; i++) {
            const struct mach_header *mh = _dyld_get_image_header(i);
            const char *iname = _dyld_get_image_name(i);
            if (mh && mh->filetype == MH_EXECUTE && iname && strstr(iname, "/backboardd")) {
                execSlide = _dyld_get_image_vmaddr_slide(i);
                execIdx = i;
                break;
            }
        }
        if (execIdx == UINT32_MAX) {
            execSlide = _dyld_get_image_vmaddr_slide(0);
            os_log_error(gBBDLog, "MH_EXECUTE /backboardd not found (img0=%{public}s count=%u); falling back to index 0",
                         img0Name ? img0Name : "?", imgCount);
        }
        gSlide = execSlide;
        gOrder = [NSMutableArray array];
        gPrevailing = [NSMutableDictionary dictionary];
        gWatchers = [NSMutableDictionary dictionary];

        gSubsystemAddr = kVM_Subsystem + (uintptr_t)gSlide;
        gFnGetMsg      = (mach_msg_header_t *(*)(void *, size_t *))dlsym(RTLD_DEFAULT, "dispatch_mach_msg_get_msg");
        gFnReapply     = (void (*)(id))bp27bbd_sign(kVM_Reapply + (uintptr_t)gSlide);
        gFnShared      = (id (*)(Class))bp27bbd_sign(kVM_Shared + (uintptr_t)gSlide);
        gFnPosterInit  = (void *(*)(void *, void *))bp27bbd_sign(kVM_PosterInit + (uintptr_t)gSlide);
        gFnPosterFlush = (void (*)(void *))bp27bbd_sign(kVM_PosterFlush + (uintptr_t)gSlide);

        const uint32_t kPacibsp = 0xd503237fu;
        int installed = 0;
        if (!bp27bbd_disabled("clone")) {
            uint32_t subStart = *(const uint32_t *)(gSubsystemAddr + 8);
            uint32_t uc0 = *(const uint32_t *)(kVM_UpdateClone + (uintptr_t)gSlide);
            uint32_t hd0 = *(const uint32_t *)(kVM_Handler + (uintptr_t)gSlide);
            if (gFnGetMsg && subStart == BP27BBD_SUBSYSTEM_START && uc0 == kPacibsp && hd0 == kPacibsp) {
                MSHookFunction(bp27bbd_sign(kVM_UpdateClone + (uintptr_t)gSlide), (void *)hook_updateClone, (void **)&gOrigUpdateClone);
                MSHookFunction(bp27bbd_sign(kVM_Handler + (uintptr_t)gSlide), (void *)hook_handler, (void **)&gOrigHandler);
                installed += 2;
            } else {
                os_log_error(gBBDLog, "skipping clone mirroring hooks: idx=%u img0=%{public}s slide=0x%lx subStart=0x%x (expected 0x%x) uc0=0x%x hd0=0x%x getMsg=%p",
                             execIdx, img0Name ? img0Name : "?", (long)gSlide, subStart, BP27BBD_SUBSYSTEM_START, uc0, hd0, gFnGetMsg);
            }
        }

        if (!bp27bbd_disabled("pointerexit")) {
            Class ptrCls = objc_getClass("BKMousePointerController");
            Class routeCls = objc_getClass("_BKMouseEventGlobalRoute");
            Class destCls = objc_getClass("BKMouseDestination");
            gPosterClass = objc_getClass("BKHIDEventPoster");
            if (ptrCls && routeCls && destCls && gPosterClass) {
                gIvAccum    = class_getInstanceVariable(ptrCls, "_eventAccumulator");
                gIvRegion   = class_getInstanceVariable(ptrCls, "_pointerRegion");
                gIvMonitor  = class_getInstanceVariable(ptrCls, "_displayMonitor");
                gIvRoutes   = class_getInstanceVariable(ptrCls, "_globalEventRoutesByDisplayID");
                gIvPinned   = class_getInstanceVariable(ptrCls, "_globalContextsPinnedByMouse");
                gIvConfig   = class_getInstanceVariable(ptrCls, "_configuration");
                gIvRDest    = class_getInstanceVariable(routeCls, "_destination");
                gIvDPID     = class_getInstanceVariable(destCls, "_cachedPID");
                gIvDDisplay = class_getInstanceVariable(destCls, "_displayUUID");
                gIvDSender  = class_getInstanceVariable(destCls, "_senderInfo");
                uint32_t p1 = *(const uint32_t *)(kVM_PtrProcessOne + (uintptr_t)gSlide);
                uint32_t p2 = *(const uint32_t *)(kVM_PtrLinkExit + (uintptr_t)gSlide);
                if (gIvRoutes && gIvRDest && gIvConfig && gIvDPID && p1 == kPacibsp && p2 == kPacibsp) {
                    MSHookFunction(bp27bbd_sign(kVM_PtrProcessOne + (uintptr_t)gSlide), (void *)hook_processOne, (void **)&gOrigProcessOne);
                    MSHookFunction(bp27bbd_sign(kVM_PtrLinkExit + (uintptr_t)gSlide), (void *)hook_linkExit, (void **)&gOrigLinkExit);
                    installed += 2;
                } else {
                    os_log_error(gBBDLog, "skipping pointerexit hooks: ivars=%d p1=0x%x p2=0x%x",
                                 (gIvRoutes && gIvRDest && gIvConfig && gIvDPID) ? 1 : 0, p1, p2);
                }
            }
        }
        os_log(gBBDLog, "Backport27BBD loaded (20A8372): %d hook(s) installed (idx=%u img0=%{public}s slide=0x%lx)",
               installed, execIdx, img0Name ? img0Name : "?", (long)gSlide);
    }
}
