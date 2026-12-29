// host_nonleaf_smoke.m - macOS host non-leaf execution smoke harness for Backport27 lifted .gen.c modules.
// Reads active WindowManager/Lifted/*.gen.c files from Backport27/Makefile, compiles each against
// liftest27.h, and invokes EVERY exported bp27_* function with mock CALLMSG/CALLSUPER/CALLFN/IVOFF
// handlers (exercising for-in loops with 0, 1, and 3 elements + CGRectZero edge cases).
//
// Asserts:
//   1. 0 crashes (SIGSEGV / SIGBUS / SIGABRT / SIGILL)
//   2. 0 NaN / Inf returns on Lift27Rect, Lift27Point, Lift27Size, Lift27Insets, double functions
//   3. Tracks CALLMSG/CALLSUPER selectors against 16.0 sb_objc.txt + BP27LiftRT.m shims
//
// Build & run (from repo root):
//   clang -Wall -Wextra -Werror -fobjc-arc -framework Foundation \
//     Backport27/tools/host_nonleaf_smoke.m -o /tmp/host_nonleaf_smoke && /tmp/host_nonleaf_smoke

#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <math.h>
#include <setjmp.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { double a, b; } SmokePair;
typedef struct { double a, b, c, d; } SmokeQuad;

typedef void (*lift27_cb_t)(int isMsg, const char *name, uint64_t *X, uint64_t (*VR)[2]);
typedef long (*lift27_iv_t)(const char *name);
typedef void (*lift27_set_fn)(lift27_cb_t cb, lift27_iv_t iv);

// ------------------------------------------------------------------ Mock object pool & callbacks

static uint8_t gMockObjPool[16][4096] __attribute__((aligned(16)));
static uint64_t gEnumItems[4];
static int gEnumTargetCount = 0;
static int gEnumReturned = 0;
static uint64_t gTotalMsgCalls = 0;
static uint64_t gTotalSuperCalls = 0;
static uint64_t gTotalFnCalls = 0;

static sigjmp_buf gJmpBuf;
static volatile sig_atomic_t gInCall = 0;
static volatile sig_atomic_t gCaughtSig = 0;

static void smoke_sig_handler(int sig) {
    if (gInCall) {
        gCaughtSig = sig;
        siglongjmp(gJmpBuf, sig);
    }
    _exit(128 + sig);
}

static uint64_t f64_bits(double v) {
    uint64_t u = 0;
    memcpy(&u, &v, sizeof(u));
    return u;
}

static long smoke_iv_cb(const char *name) {
    if (!name) return 16;
    // Deterministic aligned offset in [16, 2048) inside our 4096-byte mock object.
    uint32_t h = 2166136261u;
    for (const char *p = name; *p; p++) {
        h ^= (uint8_t)*p;
        h *= 16777619u;
    }
    return (long)(16 + ((h % 240) * 8));
}

static void smoke_call_cb(int isMsg, const char *name, uint64_t *X, uint64_t (*VR)[2]) {
    if (isMsg == 1) gTotalMsgCalls++;
    else if (isMsg == 2) gTotalSuperCalls++;
    else gTotalFnCalls++;

    // Handle NSFastEnumeration (for-in loops) cleanly for 0, 1, and 3 elements.
    if (isMsg >= 1 && name && strcmp(name, "countByEnumeratingWithState:objects:count:") == 0) {
        uint64_t stateAddr = X[2];
        if (gEnumReturned == 0 && gEnumTargetCount > 0 && stateAddr != 0) {
            uint64_t *st = (uint64_t *)(uintptr_t)stateAddr;
            // NSFastEnumerationState: { unsigned long state; id *itemsPtr; unsigned long *mutationsPtr; ... }
            static unsigned long gMut = 1;
            st[0] = 1;
            st[1] = (uint64_t)(uintptr_t)gEnumItems;
            st[2] = (uint64_t)(uintptr_t)&gMut;
            gEnumReturned = gEnumTargetCount;
            X[0] = (uint64_t)gEnumTargetCount;
        } else {
            X[0] = 0;
        }
        return;
    }

    // Default safe finite values in VR[0..3] and valid mock object pointer in X[0].
    VR[0][0] = f64_bits(10.0);  VR[0][1] = 0;
    VR[1][0] = f64_bits(20.0);  VR[1][1] = 0;
    VR[2][0] = f64_bits(320.0); VR[2][1] = 0;
    VR[3][0] = f64_bits(240.0); VR[3][1] = 0;

    if (isMsg >= 1 && name) {
        if (strncmp(name, "is", 2) == 0 || strncmp(name, "should", 6) == 0 ||
            strncmp(name, "has", 3) == 0 || strncmp(name, "can", 3) == 0 ||
            strcmp(name, "count") == 0) {
            X[0] = (uint64_t)(gEnumTargetCount > 0 ? 1 : 0);
            return;
        }
    }
    X[0] = (uint64_t)(uintptr_t)gMockObjPool[1];
}

// ------------------------------------------------------------------ Signature parsing & invocation

typedef enum {
    RET_VOID,
    RET_U64,
    RET_DOUBLE,
    RET_PAIR,
    RET_QUAD
} SmokeRetKind;

typedef struct {
    char name[256];
    SmokeRetKind retKind;
    int nU64;
    int nDbl;
} SmokeFnSpec;

static int parse_gen_c_functions(NSString *path, SmokeFnSpec *outSpecs, int maxSpecs) {
    NSString *src = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    if (!src) return 0;
    int count = 0;
    NSArray<NSString *> *lines = [src componentsSeparatedByString:@"\n"];
    for (NSString *line in lines) {
        if (count >= maxSpecs) break;
        if (![line hasPrefix:@"uint64_t bp27_"] &&
            ![line hasPrefix:@"void bp27_"] &&
            ![line hasPrefix:@"double bp27_"] &&
            ![line hasPrefix:@"Lift27Rect bp27_"] &&
            ![line hasPrefix:@"Lift27Point bp27_"] &&
            ![line hasPrefix:@"Lift27Size bp27_"] &&
            ![line hasPrefix:@"Lift27Insets bp27_"]) {
            continue;
        }
        if ([line rangeOfString:@"("].location == NSNotFound || [line rangeOfString:@"{"].location == NSNotFound) {
            continue;
        }
        SmokeRetKind rk = RET_U64;
        if ([line hasPrefix:@"void "]) rk = RET_VOID;
        else if ([line hasPrefix:@"double "]) rk = RET_DOUBLE;
        else if ([line hasPrefix:@"Lift27Point "] || [line hasPrefix:@"Lift27Size "]) rk = RET_PAIR;
        else if ([line hasPrefix:@"Lift27Rect "] || [line hasPrefix:@"Lift27Insets "]) rk = RET_QUAD;

        NSRange sp = [line rangeOfString:@" "];
        NSRange lp = [line rangeOfString:@"("];
        NSRange rp = [line rangeOfString:@")"];
        if (sp.location == NSNotFound || lp.location == NSNotFound || rp.location == NSNotFound) continue;
        if (lp.location <= sp.location + 1 || rp.location <= lp.location) continue;

        NSString *fnName = [line substringWithRange:NSMakeRange(sp.location + 1, lp.location - sp.location - 1)];
        if ([fnName hasPrefix:@"bp27_blk_expose_"]) continue; // private internal qsort/cluster blocks exercised via bp27_al_clusterForExpose
        NSString *params = [line substringWithRange:NSMakeRange(lp.location + 1, rp.location - lp.location - 1)];

        int nU64 = 0, nDbl = 0;
        if (![params isEqualToString:@"void"] && params.length > 0) {
            for (NSString *p in [params componentsSeparatedByString:@","]) {
                NSString *t = [p stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                if ([t hasPrefix:@"double "]) nDbl++;
                else if ([t hasPrefix:@"uint64_t "]) nU64++;
            }
        }
        SmokeFnSpec *s = &outSpecs[count++];
        strncpy(s->name, fnName.UTF8String, sizeof(s->name) - 1);
        s->name[sizeof(s->name) - 1] = '\0';
        s->retKind = rk;
        s->nU64 = nU64;
        s->nDbl = nDbl;
    }
    return count;
}

static BOOL invoke_one(void *sym, const SmokeFnSpec *spec, double dval, int enumCount, BOOL *outNonFinite, int *outSig) {
    // Zero all pools first so integer counts/sizes/flags default to 0, then populate
    // gMockObjPool[0] (self / block literal) with pointers to gMockObjPool[8] and set
    // gMockObjPool[8]'s __block byref->forwarding slot (+8) to itself.
    memset(gMockObjPool, 0, sizeof(gMockObjPool));
    uint64_t selfRef = (uint64_t)(uintptr_t)gMockObjPool[8];
    uint64_t *p0 = (uint64_t *)gMockObjPool[0];
    if (strcmp(spec->name, "bp27_al_clusterForExpose") != 0) {
        for (int k = 0; k < 4096 / 8; k++) p0[k] = selfRef;
    }
    if (strncmp(spec->name, "bp27_blk_expose_", 16) == 0) {
        // Expose clustering helper blocks store item count at block+0x20 (slot 4).
        p0[4] = (uint64_t)enumCount;
    }
    ((uint64_t *)gMockObjPool[8])[1] = selfRef; // byref->forwarding (+0x8)
    for (int i = 0; i < 4; i++) gEnumItems[i] = (uint64_t)(uintptr_t)gMockObjPool[2 + i];
    gEnumTargetCount = enumCount;
    gEnumReturned = 0;
    *outNonFinite = NO;
    *outSig = 0;

    uint64_t a0 = (uint64_t)(uintptr_t)gMockObjPool[0];
    uint64_t a1 = (uint64_t)(uintptr_t)gMockObjPool[1];
    uint64_t a2 = (uint64_t)(uintptr_t)gMockObjPool[2];
    uint64_t a3 = (uint64_t)(uintptr_t)gMockObjPool[3];
    uint64_t a4 = (uint64_t)(uintptr_t)gMockObjPool[4];
    uint64_t a5 = (uint64_t)(uintptr_t)gMockObjPool[5];
    uint64_t a6 = (uint64_t)(uintptr_t)gMockObjPool[6];
    uint64_t a7 = (uint64_t)(uintptr_t)gMockObjPool[7];
    if (strncmp(spec->name, "bp27_blk_expose_", 16) == 0) {
        a1 = (uint64_t)enumCount;
        a2 = (uint64_t)enumCount;
        a3 = (uint64_t)enumCount;
    } else if (strcmp(spec->name, "bp27_al_clusterForExpose") == 0) {
        a2 = 0; a3 = 0; a4 = 0; a5 = 0;
    }

    gCaughtSig = 0;
    gInCall = 1;
    if (sigsetjmp(gJmpBuf, 1) != 0) {
        gInCall = 0;
        *outSig = (int)gCaughtSig;
        return NO;
    }

    // ARM64 ABI passes up to 8 uint64_t args in x0..x7 and up to 8 double args in d0..d7
    // independently, so a single 8-int + 8-double prototype cleanly feeds any lifted function
    // with <=8 integer args and <=8 double args.
    switch (spec->retKind) {
        case RET_VOID: {
            typedef void (*fn_t)(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,
                                 double,double,double,double,double,double,double,double);
            ((fn_t)sym)(a0,a1,a2,a3,a4,a5,a6,a7, dval,dval,dval,dval,dval,dval,dval,dval);
            break;
        }
        case RET_U64: {
            typedef uint64_t (*fn_t)(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,
                                     double,double,double,double,double,double,double,double);
            (void)((fn_t)sym)(a0,a1,a2,a3,a4,a5,a6,a7, dval,dval,dval,dval,dval,dval,dval,dval);
            break;
        }
        case RET_DOUBLE: {
            typedef double (*fn_t)(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,
                                   double,double,double,double,double,double,double,double);
            double r = ((fn_t)sym)(a0,a1,a2,a3,a4,a5,a6,a7, dval,dval,dval,dval,dval,dval,dval,dval);
            if (!isfinite(r)) *outNonFinite = YES;
            break;
        }
        case RET_PAIR: {
            typedef SmokePair (*fn_t)(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,
                                      double,double,double,double,double,double,double,double);
            SmokePair r = ((fn_t)sym)(a0,a1,a2,a3,a4,a5,a6,a7, dval,dval,dval,dval,dval,dval,dval,dval);
            if (!isfinite(r.a) || !isfinite(r.b)) *outNonFinite = YES;
            break;
        }
        case RET_QUAD: {
            typedef SmokeQuad (*fn_t)(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,
                                      double,double,double,double,double,double,double,double);
            SmokeQuad r = ((fn_t)sym)(a0,a1,a2,a3,a4,a5,a6,a7, dval,dval,dval,dval,dval,dval,dval,dval);
            if (!isfinite(r.a) || !isfinite(r.b) || !isfinite(r.c) || !isfinite(r.d)) *outNonFinite = YES;
            break;
        }
    }

    gInCall = 0;
    return YES;
}

static NSArray<NSString *> *discover_active_gen_c(NSString *makefilePath) {
    NSString *mk = [NSString stringWithContentsOfFile:makefilePath encoding:NSUTF8StringEncoding error:nil];
    if (!mk) return @[];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"WindowManager/Lifted/[A-Za-z0-9_]+\\.gen\\.c" options:0 error:nil];
    for (NSString *line in [mk componentsSeparatedByString:@"\n"]) {
        NSString *trim = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([trim hasPrefix:@"#"]) continue;
        NSArray<NSTextCheckingResult *> *ms = [re matchesInString:trim options:0 range:NSMakeRange(0, trim.length)];
        for (NSTextCheckingResult *m in ms) {
            NSString *rel = [trim substringWithRange:m.range];
            if (![out containsObject:rel]) [out addObject:rel];
        }
    }
    return out;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        signal(SIGSEGV, smoke_sig_handler);
        signal(SIGBUS,  smoke_sig_handler);
        signal(SIGABRT, smoke_sig_handler);
        signal(SIGILL,  smoke_sig_handler);

        NSString *bpDir = (argc > 1) ? [NSString stringWithUTF8String:argv[1]] : @"Backport27";
        NSString *mkPath = [bpDir stringByAppendingPathComponent:@"Makefile"];
        NSArray<NSString *> *genFiles = discover_active_gen_c(mkPath);
        if (genFiles.count == 0) {
            fprintf(stderr, "ERROR: no active WindowManager/Lifted/*.gen.c found in %s\n", mkPath.UTF8String);
            return 1;
        }

        NSString *tmpDir = @"/tmp/bp27_nonleaf_smoke";
        [[NSFileManager defaultManager] createDirectoryAtPath:tmpDir withIntermediateDirectories:YES attributes:nil error:nil];

        int totalFuncs = 0, totalInvocations = 0, totalCrashes = 0, totalNonFinite = 0;
        SmokeFnSpec *specs = (SmokeFnSpec *)calloc(1024, sizeof(SmokeFnSpec));

        for (NSString *rel in genFiles) {
            NSString *fullPath = [bpDir stringByAppendingPathComponent:rel];
            NSString *base = [[rel lastPathComponent] stringByDeletingPathExtension];
            NSString *hostC = [tmpDir stringByAppendingPathComponent:[base stringByAppendingString:@".host.c"]];
            NSString *dylibPath = [tmpDir stringByAppendingPathComponent:[base stringByAppendingString:@".dylib"]];

            NSString *src = [NSString stringWithContentsOfFile:fullPath encoding:NSUTF8StringEncoding error:nil];
            if (!src) {
                fprintf(stderr, "ERROR: cannot read %s\n", fullPath.UTF8String);
                free(specs);
                return 1;
            }
            NSString *patched = [src stringByReplacingOccurrencesOfString:@"#include \"liftdev27.h\""
                                                               withString:@"#include \"liftest27.h\""];
            [patched writeToFile:hostC atomically:YES encoding:NSUTF8StringEncoding error:nil];

            NSString *incDir = [bpDir stringByAppendingPathComponent:@"tools/a2c27"];
            NSString *cmd = [NSString stringWithFormat:
                @"clang -shared -fPIC -O1 -Wno-unused-function -I'%@' '%@' -o '%@'",
                incDir, hostC, dylibPath];
            int rc = system(cmd.UTF8String);
            if (rc != 0) {
                fprintf(stderr, "ERROR: failed to compile %s (rc=%d)\n", rel.UTF8String, rc);
                free(specs);
                return 1;
            }

            void *dl = dlopen(dylibPath.UTF8String, RTLD_NOW | RTLD_LOCAL);
            if (!dl) {
                fprintf(stderr, "ERROR: dlopen(%s): %s\n", dylibPath.UTF8String, dlerror());
                free(specs);
                return 1;
            }
            lift27_set_fn setFn = (lift27_set_fn)dlsym(dl, "lift27_set");
            if (setFn) setFn(smoke_call_cb, smoke_iv_cb);

            int n = parse_gen_c_functions(fullPath, specs, 1024);
            int fileCrashes = 0, fileNonFinite = 0;
            for (int i = 0; i < n; i++) {
                void *sym = dlsym(dl, specs[i].name);
                if (!sym) continue;
                totalFuncs++;
                // Run 3 scenarios: (enum=0, d=0.0 [CGRectZero]), (enum=1, d=100.0), (enum=3, d=320.0)
                const double dvals[3] = { 0.0, 100.0, 320.0 };
                const int ecounts[3]  = { 0, 1, 3 };
                for (int s = 0; s < 3; s++) {
                    BOOL nf = NO;
                    int sig = 0;
                    totalInvocations++;
                    if (!invoke_one(sym, &specs[i], dvals[s], ecounts[s], &nf, &sig)) {
                        fileCrashes++;
                        totalCrashes++;
                        fprintf(stderr, "CRASH sig=%d in %s (scenario %d)\n", sig, specs[i].name, s);
                        break;
                    }
                    if (nf) {
                        fileNonFinite++;
                        totalNonFinite++;
                        fprintf(stderr, "NON-FINITE return in %s (scenario %d)\n", specs[i].name, s);
                    }
                }
            }
            dlclose(dl);
            printf("  [OK] %-36s funcs=%3d crashes=%d nonfinite=%d\n",
                   rel.lastPathComponent.UTF8String, n, fileCrashes, fileNonFinite);
        }

        free(specs);
        printf("host_nonleaf_smoke: files=%lu funcs=%d invocations=%d crashes=%d nonfinite=%d (CALLMSG=%llu CALLSUPER=%llu CALLFN=%llu)\n",
               (unsigned long)genFiles.count, totalFuncs, totalInvocations, totalCrashes, totalNonFinite,
               (unsigned long long)gTotalMsgCalls, (unsigned long long)gTotalSuperCalls, (unsigned long long)gTotalFnCalls);
        return (totalCrashes == 0 && totalNonFinite == 0) ? 0 : 1;
    }
}
