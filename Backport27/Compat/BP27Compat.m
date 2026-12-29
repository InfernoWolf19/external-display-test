// BP27Compat.m - Layer 0 runtime safety, logging, kill switches, and safe class registration for Backport27.

#import "Compat/BP27Compat.h"
#include <fcntl.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>

const char *const kBP27TargetBuild = "20A8372";

static pthread_once_t gInitOnce = PTHREAD_ONCE_INIT;
static char gRoot[512];
static char gTmp[560];
static char gLogPath[620];
static char gOffAllPath[620];
static char gDebugPath[620];
static char gBuildVersion[64];
static bool gIsTargetBuild;

static bool bp27_file_exists(const char *path) {
    struct stat st;
    return path && path[0] && stat(path, &st) == 0;
}

static void bp27_do_init(void) {
    static const char *const kRoots[] = {
#ifdef THEOS_PACKAGE_INSTALL_PREFIX
        THEOS_PACKAGE_INSTALL_PREFIX,
#endif
        "/var/jb",
    };
    const char *chosen = kRoots[0];
    for (size_t i = 0; i < sizeof(kRoots) / sizeof(kRoots[0]); i++) {
        char tmp[560];
        struct stat st;
        snprintf(tmp, sizeof(tmp), "%s/tmp", kRoots[i]);
        if (stat(tmp, &st) == 0 && S_ISDIR(st.st_mode)) {
            chosen = kRoots[i];
            break;
        }
    }
    snprintf(gRoot, sizeof(gRoot), "%s", chosen);
    snprintf(gTmp, sizeof(gTmp), "%s/tmp", gRoot);
    snprintf(gLogPath, sizeof(gLogPath), "%s/Backport27.log", gTmp);
    snprintf(gOffAllPath, sizeof(gOffAllPath), "%s/Backport27.off.all", gTmp);
    snprintf(gDebugPath, sizeof(gDebugPath), "%s/Backport27.debug", gTmp);

    size_t len = sizeof(gBuildVersion) - 1;
    if (sysctlbyname("kern.osversion", gBuildVersion, &len, NULL, 0) != 0) {
        gBuildVersion[0] = 0;
    } else {
        gBuildVersion[sizeof(gBuildVersion) - 1] = 0;
    }
    gIsTargetBuild = (strcmp(gBuildVersion, kBP27TargetBuild) == 0);
}

void BP27_InitPaths(void) {
    pthread_once(&gInitOnce, bp27_do_init);
}

const char *BP27_RootDir(void) {
    BP27_InitPaths();
    return gRoot;
}

const char *BP27_TmpDir(void) {
    BP27_InitPaths();
    return gTmp;
}

bool BP27_IsTargetBuild(void) {
    BP27_InitPaths();
    return gIsTargetBuild;
}

static pthread_mutex_t gSwitchMu = PTHREAD_MUTEX_INITIALIZER;
static uint64_t gOffAllNextNs;
static bool gOffAllCached;
typedef struct { char copy[48]; uint64_t nextNs; bool enabled; } BP27SwitchCacheEntry;
static BP27SwitchCacheEntry gSwitchCache[32];

static uint64_t bp27_uptime_ns(void) {
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}

bool BP27_DebugEnabled(void) {
    static uint64_t sNext;
    static bool sVal;
    uint64_t now = bp27_uptime_ns();
    if (now < sNext) return sVal;
    BP27_InitPaths();
    sVal = bp27_file_exists(gDebugPath);
    sNext = now + 1000000000ull;
    return sVal;
}

bool BP27_SwitchEnabled(const char *name) {
    BP27_InitPaths();
    uint64_t now = bp27_uptime_ns();
    pthread_mutex_lock(&gSwitchMu);
    if (now >= gOffAllNextNs) {
        gOffAllCached = bp27_file_exists(gOffAllPath);
        gOffAllNextNs = now + 1000000000ull;
    }
    if (gOffAllCached) {
        pthread_mutex_unlock(&gSwitchMu);
        return false;
    }
    if (!name || !name[0]) {
        pthread_mutex_unlock(&gSwitchMu);
        return true;
    }
    for (size_t i = 0; i < 32; i++) {
        if (gSwitchCache[i].copy[0] && strcmp(gSwitchCache[i].copy, name) == 0) {
            if (now < gSwitchCache[i].nextNs) {
                bool r = gSwitchCache[i].enabled;
                pthread_mutex_unlock(&gSwitchMu);
                return r;
            }
            char p[680];
            snprintf(p, sizeof(p), "%s/Backport27.off.%s", gTmp, name);
            bool r = !bp27_file_exists(p);
            gSwitchCache[i].enabled = r;
            gSwitchCache[i].nextNs = now + 1000000000ull;
            pthread_mutex_unlock(&gSwitchMu);
            return r;
        }
    }
    char p[680];
    snprintf(p, sizeof(p), "%s/Backport27.off.%s", gTmp, name);
    bool r = !bp27_file_exists(p);
    for (size_t i = 0; i < 32; i++) {
        if (!gSwitchCache[i].copy[0]) {
            snprintf(gSwitchCache[i].copy, sizeof(gSwitchCache[i].copy), "%s", name);
            gSwitchCache[i].enabled = r;
            gSwitchCache[i].nextNs = now + 1000000000ull;
            break;
        }
    }
    pthread_mutex_unlock(&gSwitchMu);
    return r;
}

static void bp27_write_line(const char *tag, const char *level, NSString *msg) {
    BP27_InitPaths();
    time_t now = time(NULL);
    struct tm tm;
    char ts[32];
    if (gmtime_r(&now, &tm) != NULL) {
        snprintf(ts, sizeof(ts), "%04d-%02d-%02dT%02d:%02d:%02dZ",
                 tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday,
                 tm.tm_hour, tm.tm_min, tm.tm_sec);
    } else {
        snprintf(ts, sizeof(ts), "time?");
    }
    const char *utf8 = msg ? msg.UTF8String : "";
    char line[1200];
    int n = snprintf(line, sizeof(line), "%s [%s%s] %s\n",
                     ts, tag ? tag : "BP27", level ? level : "", utf8 ? utf8 : "");
    if (n <= 0) return;
    if ((size_t)n >= sizeof(line)) {
        n = (int)sizeof(line) - 1;
        line[n - 1] = '\n';
    }
    for (int i = 0; i < n - 1; i++) {
        if (line[i] == '\n' || line[i] == '\r') line[i] = ' ';
    }
    int fd = open(gLogPath, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0644);
    if (fd < 0) return;
    (void)!write(fd, line, (size_t)n);
    close(fd);
}

void BP27_Log(const char *tag, NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    bp27_write_line(tag, "", msg);
}

void BP27_DebugLog(const char *tag, NSString *fmt, ...) {
    if (!BP27_DebugEnabled()) return;
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    bp27_write_line(tag, ":DBG", msg);
}

void BP27_Anomaly(const char *tag, NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    bp27_write_line(tag, ":ANOMALY", msg);
}

bool BP27_AddMethod(Class cls, SEL sel, IMP imp, const char *types) {
    if (!cls || !sel || !imp || !types) {
        BP27_Anomaly("compat", @"BP27_AddMethod invalid args cls=%s sel=%s",
                     cls ? class_getName(cls) : "nil",
                     sel ? sel_getName(sel) : "nil");
        return false;
    }
    if (!class_addMethod(cls, sel, imp, types)) {
        BP27_Anomaly("compat", @"class_addMethod failed for [%s %s]",
                     class_getName(cls), sel_getName(sel));
        return false;
    }
    return true;
}

bool BP27_ReplaceMethod(Class cls, SEL sel, IMP imp, const char *fallbackTypes, IMP *outOrig) {
    if (!cls || !sel || !imp) {
        BP27_Anomaly("compat", @"BP27_ReplaceMethod invalid args cls=%s sel=%s",
                     cls ? class_getName(cls) : "nil",
                     sel ? sel_getName(sel) : "nil");
        return false;
    }
    Method m = class_getInstanceMethod(cls, sel);
    const char *types = m ? method_getTypeEncoding(m) : fallbackTypes;
    if (!types) {
        BP27_Anomaly("compat", @"missing type encoding for [%s %s]",
                     class_getName(cls), sel_getName(sel));
        return false;
    }
    IMP prev = class_replaceMethod(cls, sel, imp, types);
    if (!prev && m) prev = method_getImplementation(m);
    if (outOrig) *outOrig = prev;
    return true;
}

static Ivar bp27_lookup_obj_ivar(Class cls, const char *name) {
    if (!cls || !name || !name[0]) return NULL;
    Ivar iv = class_getInstanceVariable(cls, name);
    if (!iv) return NULL;
    const char *enc = ivar_getTypeEncoding(iv);
    if (!enc || enc[0] != '@') return NULL;
    return iv;
}

id BP27_GetObjIvar(id obj, const char *name) {
    if (!obj) return nil;
    Ivar iv = bp27_lookup_obj_ivar(object_getClass(obj), name);
    return iv ? object_getIvar(obj, iv) : nil;
}

bool BP27_SetObjIvar(id obj, const char *name, id value) {
    if (!obj) return false;
    Ivar iv = bp27_lookup_obj_ivar(object_getClass(obj), name);
    if (!iv) return false;
    object_setIvar(obj, iv, value);
    return true;
}

Class BP27_RegisterClassSafely(const BP27_ClassSpec *spec) {
    if (!spec || !spec->className || !spec->superclassName) return Nil;
    if (spec->preflight && !spec->preflight()) {
        BP27_DebugLog("compat", @"preflight declined class %s", spec->className);
        return Nil;
    }
    Class existing = objc_getClass(spec->className);
    if (existing) {
        BP27_DebugLog("compat", @"class %s already registered", spec->className);
        return existing;
    }
    Class superCls = objc_getClass(spec->superclassName);
    if (!superCls) {
        BP27_Anomaly("compat", @"superclass %s missing for %s",
                     spec->superclassName, spec->className);
        return Nil;
    }
    Class cls = objc_allocateClassPair(superCls, spec->className, 0);
    if (!cls) {
        BP27_Anomaly("compat", @"objc_allocateClassPair failed for %s : %s",
                     spec->className, spec->superclassName);
        return Nil;
    }
    if (spec->populate && !spec->populate(cls)) {
        objc_disposeClassPair(cls);
        BP27_Anomaly("compat", @"populate failed for %s; disposed class pair", spec->className);
        return Nil;
    }
    objc_registerClassPair(cls);
    return cls;
}
