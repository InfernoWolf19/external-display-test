// BPGuard.c - Backport27 boot guard loader.
// Pure C on libSystem only: no Objective-C, no CoreFoundation, no CydiaSubstrate, no libroot.
// Installed as <jbroot>/Library/MobileSubstrate/DynamicLibraries/Backport27.dylib (SpringBoard filter).
// Loads <jbroot>/usr/lib/Backport27/Backport27Core.dylib unless the previous SpringBoard launch failed to finish booting.
//
// State files under <jbroot>/tmp:
//   Backport27.booting   exists from core load until main queue has been active for 45 s
//   Backport27.tripped   written when a previous incomplete boot skips loading the core
//   Backport27.log       always records trips and dlopen failures; records decisions when Backport27.debug exists
//   Backport27.noguard   disables the guard (core always loads)
//   Backport27.off.all   disables the core completely
//   Backport27.debug     enables verbose loader logs

#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#ifdef BPGUARD_TEST
extern void *bpg_test_dlopen(const char *path);
extern const char *bpg_test_dlerror(void);
extern void bpg_test_arm_clear(void);
#define BPG_DLOPEN(p) bpg_test_dlopen(p)
#define BPG_DLERROR() bpg_test_dlerror()
#define BPG_STATIC
#else
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#define BPG_DLOPEN(p) dlopen((p), RTLD_LAZY)
#define BPG_DLERROR() dlerror()
#define BPG_STATIC static
#endif

#define BPG_CLEAR_AFTER_SECONDS 45
#define BPG_CORE_REL "/usr/lib/Backport27/Backport27Core.dylib"

enum {
    BPG_LOADED = 0,
    BPG_TRIPPED = 1,
    BPG_OFF_ALL = 2,
    BPG_LOADED_NOGUARD = 3,
    BPG_LOADED_NO_SB = 4,
    BPG_LOADED_UNGUARDED = 5,
};

static char gTmp[600], gMarker[640], gTripped[640], gLog[640], gDebug[640], gNoGuard[640], gOffAll[640], gCore[640];

static int bpg_exists(const char *p) { struct stat st; return p[0] && stat(p, &st) == 0; }

static void bpg_stamp(char *out, size_t n) {
    time_t t = time(NULL);
    struct tm tm;
    if (gmtime_r(&t, &tm) == NULL) { snprintf(out, n, "time?"); return; }
    snprintf(out, n, "%04d-%02d-%02dT%02d:%02d:%02dZ", tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday, tm.tm_hour, tm.tm_min, tm.tm_sec);
}

static void bpg_log(const char *fmt, ...) {
    if (!gLog[0]) return;
    char msg[900], line[1000], ts[40];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(msg, sizeof msg, fmt, ap);
    va_end(ap);
    for (char *c = msg; *c; c++) if (*c == '\n' || *c == '\r') *c = ' ';
    bpg_stamp(ts, sizeof ts);
    int n = snprintf(line, sizeof line, "%s Backport27 loader: %s\n", ts, msg);
    if (n <= 0) return;
    if ((size_t)n >= sizeof line) { n = (int)sizeof line - 1; line[n - 1] = '\n'; }
    int fd = open(gLog, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0644);
    if (fd < 0) return;
    (void)!write(fd, line, (size_t)n);
    close(fd);
}
#define BPG_DEBUG(...) do { if (bpg_exists(gDebug)) bpg_log(__VA_ARGS__); } while (0)

static void bpg_read_marker(char *out, size_t n) {
    out[0] = 0;
    int fd = open(gMarker, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return;
    ssize_t r = read(fd, out, n - 1);
    close(fd);
    if (r < 0) r = 0;
    out[r] = 0;
    for (char *c = out; *c; c++) if (*c == '\n' || *c == '\r') *c = ' ';
}

static int bpg_create_marker(void) {
    int fd = open(gMarker, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    if (fd < 0) return -1;
    char b[96];
    int n = snprintf(b, sizeof b, "pid=%d t=%lld\n", (int)getpid(), (long long)time(NULL));
    if (n > 0) (void)!write(fd, b, (size_t)n);
    close(fd);
    return 0;
}

BPG_STATIC void bpg_clear_marker(void) {
    if (unlink(gMarker) == 0) BPG_DEBUG("boot finished (main queue turning for %d s), marker removed", BPG_CLEAR_AFTER_SECONDS);
    else if (errno != ENOENT) bpg_log("cannot remove %s: %s (the next launch will skip the tweak once)", gMarker, strerror(errno));
}

#ifndef BPGUARD_TEST
static void bpg_clear_cb(void *ctx) { (void)ctx; bpg_clear_marker(); }
static void bpg_armed_cb(void *ctx) {
    dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, (int64_t)BPG_CLEAR_AFTER_SECONDS * (int64_t)NSEC_PER_SEC), dispatch_get_main_queue(), ctx, bpg_clear_cb);
}
static void bpg_arm_clear(void) { dispatch_async_f(dispatch_get_main_queue(), NULL, bpg_armed_cb); }
#else
static void bpg_arm_clear(void) { bpg_test_arm_clear(); }
#endif

static void bpg_load_core(void) {
    if (access(gCore, F_OK) != 0) { bpg_log("core not loaded: %s is missing (%s)", gCore, strerror(errno)); return; }
    void *h = BPG_DLOPEN(gCore);
    if (!h) {
        const char *e = BPG_DLERROR();
        bpg_log("core not loaded: dlopen(%s) failed: %s", gCore, e ? e : "(no dlerror)");
        return;
    }
    BPG_DEBUG("core loaded: %s", gCore);
}

static void bpg_set_paths(const char *root) {
    snprintf(gTmp, sizeof gTmp, "%s/tmp", root);
    snprintf(gMarker, sizeof gMarker, "%s/Backport27.booting", gTmp);
    snprintf(gTripped, sizeof gTripped, "%s/Backport27.tripped", gTmp);
    snprintf(gLog, sizeof gLog, "%s/Backport27.log", gTmp);
    snprintf(gDebug, sizeof gDebug, "%s/Backport27.debug", gTmp);
    snprintf(gNoGuard, sizeof gNoGuard, "%s/Backport27.noguard", gTmp);
    snprintf(gOffAll, sizeof gOffAll, "%s/Backport27.off.all", gTmp);
    snprintf(gCore, sizeof gCore, "%s" BPG_CORE_REL, root);
}

BPG_STATIC int bpg_launch(const char *root, int isSpringBoard) {
    bpg_set_paths(root);

    if (bpg_exists(gOffAll)) {
        if (isSpringBoard) unlink(gMarker);
        BPG_DEBUG("Backport27.off.all exists: core not loaded");
        return BPG_OFF_ALL;
    }
    if (!isSpringBoard) {
        BPG_DEBUG("not SpringBoard: core loaded without the guard");
        bpg_load_core();
        return BPG_LOADED_NO_SB;
    }
    if (bpg_exists(gNoGuard)) {
        unlink(gMarker);
        BPG_DEBUG("Backport27.noguard exists: guard off, core loaded");
        bpg_load_core();
        return BPG_LOADED_NOGUARD;
    }
    if (bpg_exists(gMarker)) {
        char was[96], ts[40];
        bpg_read_marker(was, sizeof was);
        int rm = unlink(gMarker);
        int rmErr = errno;
        bpg_stamp(ts, sizeof ts);
        int fd = open(gTripped, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
        if (fd >= 0) {
            char b[300];
            int n = snprintf(b, sizeof b, "%s tripped (this launch pid=%d did not load the tweak; the previous launch's marker said: %s)\n", ts, (int)getpid(), was[0] ? was : "(empty)");
            if (n > 0) (void)!write(fd, b, (size_t)n < sizeof b ? (size_t)n : sizeof b - 1);
            close(fd);
        }
        bpg_log("BOOT GUARD TRIPPED: the previous SpringBoard launch (%s) loaded the tweak and never finished booting, so the tweak is NOT loaded in this launch "
                "(SpringBoard boots stock); the next launch loads it again. %s. Keep it off with %s/Backport27.off.all, turn the guard off with %s/Backport27.noguard.",
                was[0] ? was : "marker empty", rm == 0 ? "Marker removed" : "Marker could NOT be removed (every launch will skip the tweak until it is deleted by hand)", gTmp, gTmp);
        if (rm != 0) bpg_log("unlink(%s): %s", gMarker, strerror(rmErr));
        return BPG_TRIPPED;
    }
    if (bpg_create_marker() != 0) {
        BPG_DEBUG("cannot create %s (%s): core loaded WITHOUT the guard", gMarker, strerror(errno));
        bpg_load_core();
        return BPG_LOADED_UNGUARDED;
    }
    bpg_arm_clear();
    bpg_load_core();
    return BPG_LOADED;
}

#ifndef BPGUARD_TEST
__attribute__((constructor)) static void bpg_ctor(void) {
    const char *pn = getprogname();
    int sb = pn && strcmp(pn, "SpringBoard") == 0;
    static const char *const kRoots[] = {
#ifdef THEOS_PACKAGE_INSTALL_PREFIX
        THEOS_PACKAGE_INSTALL_PREFIX,
#endif
        "/var/jb",
    };
    const char *root = kRoots[0];
    for (size_t i = 0; i < sizeof kRoots / sizeof kRoots[0]; i++) {
        char t[640];
        struct stat st;
        snprintf(t, sizeof t, "%s/tmp", kRoots[i]);
        if (stat(t, &st) == 0 && S_ISDIR(st.st_mode)) { root = kRoots[i]; break; }
    }
    bpg_launch(root, sb);
}
#endif
