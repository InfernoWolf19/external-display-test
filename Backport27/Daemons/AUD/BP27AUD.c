// BP27AUD.c - Backport27 audio daemon component (iPadOS 27.3.1 QuiesceableWiredConnection -> 16.0 / 20A8372).
// Loaded strictly into mediaserverd (on 16.0, MediaExperience lives in mediaserverd; audiomxd did not exist yet).
//
// Why this exists (verified from 27.3.1 MediaExperience disassembly, see specs/SLICE1-DAEMONS.md):
//   - On 27.3.1, Apple replaced 16.0's single non-wireless route slot with QuiesceableWiredConnection
//     (HAL selector 'qwcr'/'outp' in _vaemCopyPickableQuiesceableWiredPortsList, plus overridePortsList
//     and quiesceableWiredPortsAutoRouteOnConnectPreference).
//   - Because 16.0's VirtualAudio plugin does not expose 'qwcr', this component faithfully bridges the
//     27.3.1 behavior inside 16.0 MediaExperience:
//       1. Keeps built-in speaker ('pspk'), external display ('pdsp'), and wired headphone ('phpw')
//          ports pickable alongside each other instead of letting wired ports displace the speaker.
//       2. Marks playback categories CanOverride so user selection of the built-in speaker is accepted
//          (cleanly restored when kill switch Backport27.off.audio / .off.all is active).
//       3. Remembers an idle speaker selection until unplug or explicit pick of another route, and
//          applies it via kMXSessionProperty_OverrideRoute when the next playback session starts.

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach/mach.h>
#include <malloc/malloc.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <os/log.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>
#include <substrate.h>

#if __has_feature(ptrauth_calls)
#include <ptrauth.h>
static void *bp27aud_sign(uintptr_t a) {
    return ptrauth_sign_unauthenticated((void *)a, ptrauth_key_function_pointer, 0);
}
#else
static void *bp27aud_sign(uintptr_t a) { return (void *)a; }
#endif

#define FOURCC(a, b, c, d) (((uint32_t)(a) << 24) | ((uint32_t)(b) << 16) | ((uint32_t)(c) << 8) | (uint32_t)(d))
#define PT_SPEAKER FOURCC('p', 's', 'p', 'k')
#define PT_DISPLAY FOURCC('p', 'd', 's', 'p')
#define PT_WIREDHP FOURCC('p', 'h', 'p', 'w')
#define VAD_CAT_AV 0x63736176u       // 'csav'
#define VAD_MODE_DEFAULT 0x696d6466u // 'imdf'

// Verified against iPadOS 16.0 (20A8372) dyld_shared_cache_arm64e (MediaExperience.framework).
typedef struct {
    const char *name;
    uintptr_t addr;
    uint32_t word[3];
} BP27AudTarget;

static const BP27AudTarget kT_Pick    = { "cmsmCopyPickableRoutesForRouteConfiguration",             0x19641d98c, { 0xd503237f, 0xd10443ff, 0xa90b6ffc } };
static const BP27AudTarget kT_Conn    = { "vaemCopyConnectedPortsListForRouteConfiguration",         0x1963ff29c, { 0xd503237f, 0xd10143ff, 0xa90257f6 } };
static const BP27AudTarget kT_PType   = { "vaeGetPortTypeFromPortID",                                0x19640545c, { 0xd503237f, 0xd100c3ff, 0xa9027bfd } };
static const BP27AudTarget kT_MkDesc  = { "cmsmCreateRouteDescriptionFromPortIDOrRouteConfiguration",0x196401b78, { 0xd503237f, 0xd10183ff, 0xa9025ff8 } };
static const BP27AudTarget kT_VadPk   = { "cmsmCopyVADPickedRouteDescriptionForRouteConfiguration",  0x196403bcc, { 0xd503237f, 0xd10243ff, 0xa9036ffc } };
static const BP27AudTarget kT_Route   = { "vaeRouteToSelectedPort",                                  0x1964c0f50, { 0xd503237f, 0xa9ba6ffc, 0xa90167fa } };
static const BP27AudTarget kT_Allow   = { "CMSUtility_IsAllowedToStartPlaying",                      0x196432cc8, { 0xd503237f, 0xa9ba6ffc, 0xa90167fa } };
static const BP27AudTarget kT_SetProp = { "MXCoreSessionSetProperty",                                0x1963ef728, { 0xd503237f, 0x6db923e9, 0xa9016ffc } };
static const BP27AudTarget kT_DevName = { "CMSMVAUtility_CopyFigOutputDeviceNameFromVADPortType",    0x1963fbe48, { 0xd503237f, 0xa9be4ff4, 0xa9017bfd } };

#define G_OVRMAP          0x1da725d58ull
#define G_CAN_OVERRIDE    0x1d5e803d8ull
#define G_CANNOT_OVERRIDE 0x1d5e803e0ull
#define G_KEY_OVERRIDE    0x1d5e7ef30ull

#define ARGS8 uintptr_t a0, uintptr_t a1, uintptr_t a2, uintptr_t a3, uintptr_t a4, uintptr_t a5, uintptr_t a6, uintptr_t a7
#define PASS8 a0, a1, a2, a3, a4, a5, a6, a7

static os_log_t gAudLog;
static intptr_t gSlide;
static bool gInstalled;

static uintptr_t (*gOrigPick)(ARGS8);
static uintptr_t (*gOrigRoute)(ARGS8);
static uintptr_t (*gOrigAllow)(ARGS8);
static uint32_t (*gFnPortType)(uint32_t);
static CFArrayRef (*gFnConn)(uint32_t, uint32_t, CFTypeRef, int);
static CFTypeRef (*gFnMkDesc)(uint32_t, uintptr_t, uintptr_t, uintptr_t, uintptr_t);
static void (*gFnVadPicked)(CFTypeRef, CFTypeRef, CFTypeRef, CFTypeRef, CFTypeRef *);
static int (*gFnSetProp)(void *, CFStringRef, CFTypeRef);
static CFStringRef (*gFnDevName)(uint32_t);

static pthread_mutex_t gOvrMu = PTHREAD_MUTEX_INITIALIZER;
static CFDictionaryRef gOvrOrig;
static CFDictionaryRef gOvrPatched;
static int gPolicyFailures;

static pthread_mutex_t gIdleMu = PTHREAD_MUTEX_INITIALIZER;
static uint32_t gIdlePort;
static void *gIdleDoneSession;

static pthread_mutex_t gWantMu = PTHREAD_MUTEX_INITIALIZER;
static uint64_t gWantUntil;
static uint32_t gWantIDs[6];
static int gWantCount;

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ull + (uint64_t)ts.tv_nsec;
}

static bool file_exists(const char *path) {
    struct stat st;
    return path && stat(path, &st) == 0;
}

static bool bp27aud_disabled(void) {
    static uint64_t next;
    static bool last;
    uint64_t t = now_ns();
    if (t < next) return last;
    next = t + 1000000000ull;
    last = file_exists("/var/jb/tmp/Backport27.off.all") ||
           file_exists("/var/jb/tmp/Backport27.off.audio");
    return last;
}

static bool is_target_build(void) {
    char build[64] = {0};
    size_t len = sizeof(build) - 1;
    if (sysctlbyname("kern.osversion", build, &len, NULL, 0) != 0) return false;
    return strcmp(build, "20A8372") == 0;
}

static bool check_target(const BP27AudTarget *t) {
    const uint32_t *p = (const uint32_t *)(t->addr + (uintptr_t)gSlide);
    if (p[0] == t->word[0] && p[1] == t->word[1] && p[2] == t->word[2]) return true;
    os_log_error(gAudLog, "prologue mismatch for %{public}s (got %08x %08x %08x)", t->name, p[0], p[1], p[2]);
    return false;
}

static bool cf_is(CFTypeRef o, CFTypeID tid) {
    return o && CFGetTypeID(o) == tid;
}

static bool string_is(CFTypeRef o, CFStringRef s) {
    return cf_is(o, CFStringGetTypeID()) && CFEqual(o, s);
}

static bool dict_port_is(CFTypeRef dict, uint32_t port) {
    if (!cf_is(dict, CFDictionaryGetTypeID())) return false;
    CFTypeRef v = CFDictionaryGetValue((CFDictionaryRef)dict, CFSTR("PortID"));
    int32_t id = 0;
    return cf_is(v, CFNumberGetTypeID()) && CFNumberGetValue((CFNumberRef)v, kCFNumberSInt32Type, &id) && (uint32_t)id == port;
}

static bool writable_page(uintptr_t addr) {
    vm_address_t a = (vm_address_t)addr;
    vm_size_t size = 0;
    vm_region_basic_info_data_64_t ri;
    mach_msg_type_number_t cnt = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t obj = MACH_PORT_NULL;
    kern_return_t kr = vm_region_64(mach_task_self(), &a, &size, VM_REGION_BASIC_INFO_64, (vm_region_info_t)&ri, &cnt, &obj);
    if (obj != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), obj);
    return kr == KERN_SUCCESS && a <= addr && addr < a + size && (ri.protection & VM_PROT_WRITE);
}

static bool policy_set(bool unlock) {
    bool ok = false;
    pthread_mutex_lock(&gOvrMu);
    CFDictionaryRef *slot = (CFDictionaryRef *)(G_OVRMAP + (uintptr_t)gSlide);
    CFDictionaryRef cur = *slot;
    if (!unlock) {
        if (gOvrPatched && cur == gOvrPatched && gOvrOrig) {
            *slot = gOvrOrig;
            os_log_info(gAudLog, "overridability policy table restored");
        }
        ok = true;
        goto done;
    }
    if (gOvrPatched && cur == gOvrPatched) { ok = true; goto done; }
    if (gOvrPatched && gOvrOrig && cur == gOvrOrig) { *slot = gOvrPatched; ok = true; goto done; }
    if (gPolicyFailures >= 50) goto done;

    CFTypeRef can = *(CFTypeRef *)(G_CAN_OVERRIDE + (uintptr_t)gSlide);
    CFTypeRef cannot = *(CFTypeRef *)(G_CANNOT_OVERRIDE + (uintptr_t)gSlide);
    if (!cf_is(cur, CFDictionaryGetTypeID()) || !cf_is(can, CFStringGetTypeID()) || !cf_is(cannot, CFStringGetTypeID()) ||
        CFDictionaryGetCount(cur) != 35 || !writable_page((uintptr_t)slot)) {
        if (++gPolicyFailures == 50) os_log_error(gAudLog, "overridability table not recognized; leaving untouched");
        goto done;
    }
    const void *keys[35], *vals[35];
    CFDictionaryGetKeysAndValues(cur, keys, vals);
    int changed = 0;
    for (int i = 0; i < 35; i++) {
        if (vals[i] && CFEqual(vals[i], cannot)) {
            vals[i] = can;
            changed++;
        }
    }
    if (!changed) { ok = true; goto done; }
    CFDictionaryRef nd = CFDictionaryCreate(kCFAllocatorDefault, keys, vals, 35,
                                            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (!nd) goto done;
    gOvrOrig = (CFDictionaryRef)CFRetain(cur);
    gOvrPatched = nd;
    *slot = nd;
    ok = true;
    os_log_info(gAudLog, "overridability policy updated: %d of 35 categories now CanOverride", changed);

done:
    pthread_mutex_unlock(&gOvrMu);
    return ok;
}

static int wanted_ports(uint32_t out[6]) {
    uint64_t t = now_ns();
    pthread_mutex_lock(&gWantMu);
    if (t < gWantUntil) {
        int n = gWantCount;
        memcpy(out, gWantIDs, sizeof(gWantIDs));
        pthread_mutex_unlock(&gWantMu);
        return n;
    }
    pthread_mutex_unlock(&gWantMu);

    int n = 0;
    uint32_t ids[6] = {0};
    CFArrayRef c = gFnConn(VAD_CAT_AV, VAD_MODE_DEFAULT, NULL, 0);
    if (cf_is(c, CFArrayGetTypeID())) {
        CFIndex cnt = CFArrayGetCount(c);
        for (CFIndex i = 0; i < cnt && i < 32 && n < 6; i++) {
            CFTypeRef e = CFArrayGetValueAtIndex(c, i);
            int32_t id = 0;
            if (cf_is(e, CFNumberGetTypeID()) && CFNumberGetValue((CFNumberRef)e, kCFNumberSInt32Type, &id)) {
                uint32_t ty = gFnPortType((uint32_t)id);
                if (ty == PT_SPEAKER || ty == PT_DISPLAY || ty == PT_WIREDHP) {
                    ids[n++] = (uint32_t)id;
                }
            }
        }
        CFRelease(c);
    }

    pthread_mutex_lock(&gWantMu);
    gWantUntil = t + 200000000ull;
    gWantCount = n;
    memcpy(gWantIDs, ids, sizeof(ids));
    pthread_mutex_unlock(&gWantMu);
    memcpy(out, ids, sizeof(ids));
    return n;
}

static bool wired_connected_next_to_speaker(const uint32_t *ids, int n) {
    for (int i = 0; i < n; i++) {
        if (gFnPortType(ids[i]) != PT_SPEAKER) return true;
    }
    return false;
}

static void clear_idle_if_unplugged(const uint32_t *ids, int n) {
    if (n <= 0 || wired_connected_next_to_speaker(ids, n)) return;
    pthread_mutex_lock(&gIdleMu);
    if (gIdlePort != 0) {
        gIdlePort = 0;
        gIdleDoneSession = NULL;
        os_log_info(gAudLog, "wired output disconnected; cleared idle speaker preference");
    }
    pthread_mutex_unlock(&gIdleMu);
}

static CFArrayRef append_quiesceable_ports(CFTypeRef cat, CFTypeRef mode, CFArrayRef r, int *nAdded) {
    *nAdded = 0;
    CFIndex cnt = CFArrayGetCount(r);
    if (cnt < 1) return NULL;
    uint32_t want[6];
    int nWant = wanted_ports(want);
    if (nWant == 0) return NULL;
    clear_idle_if_unplugged(want, nWant);

    CFMutableArrayRef m = NULL;
    CFTypeRef picked = NULL;
    bool pickedLoaded = false;
    for (int w = 0; w < nWant; w++) {
        bool present = false;
        for (CFIndex i = 0; i < cnt && !present; i++) {
            present = dict_port_is(CFArrayGetValueAtIndex(r, i), want[w]);
        }
        if (present) continue;
        CFTypeRef d = gFnMkDesc(want[w], 0, 0, 0, 0);
        if (!d) continue;
        if (!dict_port_is(d, want[w])) { CFRelease(d); continue; }
        CFMutableDictionaryRef md = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, (CFDictionaryRef)d);
        if (!m) m = CFArrayCreateMutableCopy(kCFAllocatorDefault, 0, r);
        if (md && m) {
            if (!pickedLoaded) {
                pickedLoaded = true;
                if (gFnVadPicked) gFnVadPicked(cat, mode, NULL, NULL, &picked);
            }
            if (dict_port_is(picked, want[w])) {
                CFDictionarySetValue(md, CFSTR("RouteCurrentlyPicked"), kCFBooleanTrue);
            }
            CFArrayAppendValue(m, md);
            (*nAdded)++;
        }
        if (md) CFRelease(md);
        CFRelease(d);
    }
    if (picked) CFRelease(picked);
    if (m && *nAdded == 0) { CFRelease(m); m = NULL; }
    return m;
}

static uintptr_t hook_pick(ARGS8) {
    uintptr_t rv = gOrigPick(PASS8);
    if (a2 != 0) return rv;
    if (!(string_is((CFTypeRef)a0, CFSTR("Audio/Video")) || string_is((CFTypeRef)a0, CFSTR("MediaPlayback")))) return rv;
    if (!cf_is((CFTypeRef)a1, CFStringGetTypeID())) return rv;
    if (a3 != 0 && !(cf_is((CFTypeRef)a3, CFArrayGetTypeID()) && CFArrayGetCount((CFArrayRef)a3) == 0)) return rv;
    if (!cf_is((CFTypeRef)rv, CFArrayGetTypeID())) return rv;

    if (bp27aud_disabled()) {
        policy_set(false);
        return rv;
    }
    (void)policy_set(true);
    int nAdded = 0;
    CFArrayRef out = append_quiesceable_ports((CFTypeRef)a0, (CFTypeRef)a1, (CFArrayRef)rv, &nAdded);
    if (out) {
        CFRelease((CFTypeRef)rv);
        rv = (uintptr_t)out;
    }
    return rv;
}

static uintptr_t hook_route(ARGS8) {
    if (!bp27aud_disabled()) {
        uint32_t port = (uint32_t)a0;
        bool isSpeaker = (gFnPortType(port) == PT_SPEAKER);
        pthread_mutex_lock(&gIdleMu);
        if (a1 == 0) {
            if (isSpeaker) {
                if (gIdlePort != port) {
                    gIdlePort = port;
                    gIdleDoneSession = NULL;
                    os_log_info(gAudLog, "remembered idle speaker pick (port %u)", port);
                }
            } else if (gIdlePort != 0) {
                gIdlePort = 0;
                gIdleDoneSession = NULL;
                os_log_info(gAudLog, "cleared idle speaker pick (user chose port %u)", port);
            }
        } else if (!isSpeaker && gIdlePort != 0) {
            gIdlePort = 0;
            gIdleDoneSession = NULL;
            os_log_info(gAudLog, "cleared idle speaker pick (active session switched to port %u)", port);
        }
        pthread_mutex_unlock(&gIdleMu);
    }
    return gOrigRoute(PASS8);
}

static void *objc_send0(void *obj, const char *sel) {
    return ((void *(*)(void *, SEL))objc_msgSend)(obj, sel_registerName(sel));
}
extern void *objc_retain(void *);
extern void objc_release(void *);

static bool is_session_object(uintptr_t v) {
    if (!v || (v & 7) || (v >> 63) != 0 || malloc_size((const void *)v) < sizeof(void *)) return false;
    Class cls = object_getClass((id)v);
    if (!cls) return false;
    const char *cn = class_getName(cls);
    if (!cn || objc_lookUpClass(cn) != cls) return false;
    return class_respondsToSelector(cls, sel_registerName("isActive")) &&
           class_respondsToSelector(cls, sel_registerName("audioCategory"));
}

static void idle_apply(void *session) {
    uint32_t port = 0;
    pthread_mutex_lock(&gIdleMu);
    port = gIdlePort;
    bool alreadyDone = (session == gIdleDoneSession);
    pthread_mutex_unlock(&gIdleMu);

    if (!port || alreadyDone || bp27aud_disabled()) goto out;
    if (!((uintptr_t)objc_send0(session, "isActive") & 0xff)) goto out;
    CFTypeRef cat = objc_send0(session, "audioCategory");
    if (!(string_is(cat, CFSTR("Audio/Video")) || string_is(cat, CFSTR("MediaPlayback")))) goto out;

    uint32_t ids[6];
    int n = wanted_ports(ids);
    if (n == 0) goto out;
    if (!wired_connected_next_to_speaker(ids, n)) {
        clear_idle_if_unplugged(ids, n);
        goto out;
    }

    CFTypeRef picked = NULL;
    if (gFnVadPicked) gFnVadPicked(CFSTR("Audio/Video"), CFSTR("Default"), NULL, NULL, &picked);
    bool alreadyOnSpeaker = dict_port_is(picked, port);
    if (picked) CFRelease(picked);

    pthread_mutex_lock(&gIdleMu);
    gIdleDoneSession = session;
    pthread_mutex_unlock(&gIdleMu);
    if (alreadyOnSpeaker) goto out;

    CFStringRef name = gFnDevName(gFnPortType(port));
    if (!name) goto out;
    int rc = gFnSetProp(session, *(CFStringRef *)(G_KEY_OVERRIDE + (uintptr_t)gSlide), name);
    CFRelease(name);
    os_log_info(gAudLog, "applied remembered speaker override to active media session (rc=%d)", rc);

out:
    objc_release(session);
}

static uintptr_t hook_allow(ARGS8) {
    uintptr_t rv = gOrigAllow(PASS8);
    if (!(rv & 0xff) || !a0 || bp27aud_disabled()) return rv;
    pthread_mutex_lock(&gIdleMu);
    bool shouldApply = (gIdlePort != 0 && (void *)a0 != gIdleDoneSession);
    pthread_mutex_unlock(&gIdleMu);
    if (!shouldApply || !is_session_object(a0)) return rv;

    void *session = objc_retain((void *)a0);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC),
                   dispatch_get_global_queue(QOS_CLASS_UTILITY, 0),
                   ^{ idle_apply(session); });
    return rv;
}

static void try_install(intptr_t slide) {
    if (gInstalled) return;
    gSlide = slide;
    if (!check_target(&kT_Pick) || !check_target(&kT_Conn) || !check_target(&kT_PType) ||
        !check_target(&kT_MkDesc) || !check_target(&kT_VadPk)) {
        os_log_error(gAudLog, "aborting Backport27AUD install: core MediaExperience target mismatch");
        return;
    }
    gFnPortType  = (uint32_t (*)(uint32_t))bp27aud_sign(kT_PType.addr + (uintptr_t)slide);
    gFnConn      = (CFArrayRef (*)(uint32_t, uint32_t, CFTypeRef, int))bp27aud_sign(kT_Conn.addr + (uintptr_t)slide);
    gFnMkDesc    = (CFTypeRef (*)(uint32_t, uintptr_t, uintptr_t, uintptr_t, uintptr_t))bp27aud_sign(kT_MkDesc.addr + (uintptr_t)slide);
    gFnVadPicked = (void (*)(CFTypeRef, CFTypeRef, CFTypeRef, CFTypeRef, CFTypeRef *))bp27aud_sign(kT_VadPk.addr + (uintptr_t)slide);
    MSHookFunction(bp27aud_sign(kT_Pick.addr + (uintptr_t)slide), (void *)hook_pick, (void **)&gOrigPick);

    if (check_target(&kT_Route) && check_target(&kT_Allow) && check_target(&kT_SetProp) && check_target(&kT_DevName)) {
        gFnSetProp = (int (*)(void *, CFStringRef, CFTypeRef))bp27aud_sign(kT_SetProp.addr + (uintptr_t)slide);
        gFnDevName = (CFStringRef (*)(uint32_t))bp27aud_sign(kT_DevName.addr + (uintptr_t)slide);
        MSHookFunction(bp27aud_sign(kT_Route.addr + (uintptr_t)slide), (void *)hook_route, (void **)&gOrigRoute);
        MSHookFunction(bp27aud_sign(kT_Allow.addr + (uintptr_t)slide), (void *)hook_allow, (void **)&gOrigAllow);
    }
    gInstalled = true;
    os_log(gAudLog, "Backport27AUD installed in mediaserverd (20A8372): pick+route+allow active");
}

static void on_image_added(const struct mach_header *mh, intptr_t slide) {
    if (gInstalled) return;
    Dl_info di;
    if (!dladdr(mh, &di) || !di.dli_fname) return;
    if (strstr(di.dli_fname, "/MediaExperience.framework/MediaExperience")) {
        try_install(slide);
    }
}

__attribute__((constructor)) static void bp27aud_init(void) {
    gAudLog = os_log_create("com.infernowolf19.backport27", "audio");
    const char *pn = getprogname();
    if (!pn || strcmp(pn, "mediaserverd") != 0) return;
    if (!is_target_build()) {
        os_log_error(gAudLog, "skipping Backport27AUD: not build 20A8372");
        return;
    }
    if (bp27aud_disabled()) {
        os_log_info(gAudLog, "Backport27AUD disabled by kill switch");
        return;
    }
    _dyld_register_func_for_add_image(on_image_added);
}
