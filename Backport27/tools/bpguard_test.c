// Host unit test of Backport27's boot guard state machine (Guard/BPGuard.c).
//   clang -Wall -Wextra -Werror -DBPGUARD_TEST -o /tmp/bpguard27_test tools/bpguard_test.c && BPGUARD_TEST_ROOT=/tmp/bpguard27_hostroot /tmp/bpguard27_test
#define BPGUARD_TEST 1
#include "../Guard/BPGuard.c"

static int gDlopenCalls, gArmCalls, gFailDlopen;
static char gLastPath[700];
void *bpg_test_dlopen(const char *path) { gDlopenCalls++; snprintf(gLastPath, sizeof gLastPath, "%s", path); return gFailDlopen ? NULL : (void *)0x1; }
const char *bpg_test_dlerror(void) { return "dlopen error: image not found\nsecond line"; }
void bpg_test_arm_clear(void) { gArmCalls++; }

static char gRoot[600];
static int gFails;
#define CHECK(c) do { if (!(c)) { printf("  FAIL line %d: %s\n", __LINE__, #c); gFails++; } } while (0)

static void touch(const char *name) {
    char p[800]; snprintf(p, sizeof p, "%s/tmp/%s", gRoot, name);
    int fd = open(p, O_WRONLY | O_CREAT, 0644); if (fd >= 0) close(fd);
}
static void rmf(const char *name) { char p[800]; snprintf(p, sizeof p, "%s/tmp/%s", gRoot, name); unlink(p); }
static int has(const char *name) { char p[800]; snprintf(p, sizeof p, "%s/tmp/%s", gRoot, name); return bpg_exists(p); }
static int logLines(const char *needle) {
    char p[800]; snprintf(p, sizeof p, "%s/tmp/Backport27.log", gRoot);
    FILE *f = fopen(p, "r"); if (!f) return 0;
    char l[2000]; int n = 0;
    while (fgets(l, sizeof l, f)) if (!needle || strstr(l, needle)) n++;
    fclose(f);
    return n;
}
static void fresh(const char *label) {
    char cmd[900];
    snprintf(cmd, sizeof cmd, "rm -rf '%s' && mkdir -p '%s/tmp'", gRoot, gRoot);
    if (system(cmd) != 0) { printf("cannot prepare %s\n", gRoot); exit(2); }
    gDlopenCalls = gArmCalls = gFailDlopen = 0;
    printf("%s\n", label);
}
static void makeCore(void) {
    char cmd[900];
    snprintf(cmd, sizeof cmd, "mkdir -p '%s/usr/lib/Backport27' && touch '%s/usr/lib/Backport27/Backport27Core.dylib'", gRoot, gRoot);
    CHECK(system(cmd) == 0);
}
static int launch(int sb) { gDlopenCalls = gArmCalls = 0; return bpg_launch(gRoot, sb); }

int main(void) {
    const char *envRoot = getenv("BPGUARD_TEST_ROOT");
    snprintf(gRoot, sizeof gRoot, "%s", envRoot && envRoot[0] ? envRoot : "/tmp/bpguard27_test_hostroot");
    if (!strstr(gRoot, "bpguard")) { printf("refusing to delete %s: BPGUARD_TEST_ROOT must contain \"bpguard\"\n", gRoot); return 2; }
    char corePath[700];
    snprintf(corePath, sizeof corePath, "%s/usr/lib/Backport27/Backport27Core.dylib", gRoot);

    fresh("1. normal sequence: load, crash before clear -> trip, retry, clean boot, crash after clear");
    makeCore();
    CHECK(launch(1) == BPG_LOADED);
    CHECK(gDlopenCalls == 1 && gArmCalls == 1 && strcmp(gLastPath, corePath) == 0);
    CHECK(has("Backport27.booting") && !has("Backport27.tripped") && logLines(NULL) == 0);
    CHECK(launch(1) == BPG_TRIPPED);
    CHECK(gDlopenCalls == 0 && gArmCalls == 0 && !has("Backport27.booting") && has("Backport27.tripped"));
    CHECK(logLines("BOOT GUARD TRIPPED") == 1 && logLines(NULL) == 1);
    CHECK(launch(1) == BPG_LOADED && gDlopenCalls == 1 && gArmCalls == 1 && has("Backport27.booting"));
    bpg_clear_marker();
    CHECK(!has("Backport27.booting"));
    CHECK(launch(1) == BPG_LOADED && gDlopenCalls == 1 && logLines("BOOT GUARD TRIPPED") == 1);
    bpg_clear_marker();
    bpg_clear_marker();
    CHECK(logLines(NULL) == 1);

    fresh("2. noguard");
    makeCore();
    touch("Backport27.booting"); touch("Backport27.noguard");
    CHECK(launch(1) == BPG_LOADED_NOGUARD && gDlopenCalls == 1 && gArmCalls == 0 && !has("Backport27.booting"));
    rmf("Backport27.noguard");
    CHECK(launch(1) == BPG_LOADED && has("Backport27.booting"));

    fresh("3. off.all overrides noguard");
    makeCore();
    touch("Backport27.booting"); touch("Backport27.off.all"); touch("Backport27.noguard");
    CHECK(launch(1) == BPG_OFF_ALL && gDlopenCalls == 0 && !has("Backport27.booting"));
    rmf("Backport27.off.all"); rmf("Backport27.noguard");
    CHECK(launch(1) == BPG_LOADED && gDlopenCalls == 1);

    fresh("4. debug file");
    makeCore();
    touch("Backport27.debug");
    CHECK(launch(1) == BPG_LOADED && logLines("core loaded") == 1);
    bpg_clear_marker();
    CHECK(logLines("marker removed") == 1);

    fresh("5. dlopen failure");
    makeCore();
    gFailDlopen = 1;
    CHECK(launch(1) == BPG_LOADED && logLines("dlopen(") == 1 && logLines("second line") == 1 && logLines(NULL) == 1);

    fresh("6. core missing");
    CHECK(launch(1) == BPG_LOADED && gDlopenCalls == 0 && logLines("is missing") == 1);

    fresh("7. non-SpringBoard");
    makeCore();
    touch("Backport27.booting");
    CHECK(launch(0) == BPG_LOADED_NO_SB && gDlopenCalls == 1 && gArmCalls == 0 && has("Backport27.booting"));

    fresh("8. missing tmp fails open");
    makeCore();
    snprintf(corePath, sizeof corePath, "rm -rf '%s/tmp'", gRoot);
    CHECK(system(corePath) == 0);
    CHECK(launch(1) == BPG_LOADED_UNGUARDED && gDlopenCalls == 1 && gArmCalls == 0);

    fresh("9. unremovable marker reports error");
    makeCore();
    snprintf(corePath, sizeof corePath, "mkdir -p '%s/tmp/Backport27.booting/x'", gRoot);
    CHECK(system(corePath) == 0);
    CHECK(launch(1) == BPG_TRIPPED && gDlopenCalls == 0 && logLines("could NOT be removed") == 1);

    snprintf(corePath, sizeof corePath, "rm -rf '%s'", gRoot);
    if (system(corePath) != 0) {}
    printf(gFails ? "FAILED: %d check(s)\n" : "all bpguard27 checks passed\n", gFails);
    return gFails ? 1 : 0;
}
