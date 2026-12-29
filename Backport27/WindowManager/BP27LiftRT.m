// BP27LiftRT.m - Device-side runtime support for a2c27-lifted C modules (liftdev27.h).
// Provides:
//   - Class lookup & alias mapping (e.g. SBFlexibleWindowingAutoLayoutGroup -> BP27AutoLayoutGroup)
//   - Symbolic ivar offset lookup (Class._ivar)
//   - Thread-safe cached CFString creation
//   - 27.3.1 symbol intercepts (malloc_type_calloc, __platform_memset)
//   - Pure-C/ObjC CGRegion* fallback + BSFloat*/UIRect* fallbacks when absent on iPadOS 16.0
// Zero SpringBoard singletons touched at load time.

#import "Compat/BP27Compat.h"
#import "WindowManager/BP27FlexibleLayout.h"
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <math.h>
#include <os/lock.h>
#include <os/log.h>
#include <stdlib.h>
#include <string.h>

static os_unfair_lock gMemoLock = OS_UNFAIR_LOCK_INIT;
static CFMutableDictionaryRef gClsMemo;
static CFMutableDictionaryRef gIvMemo;
static CFMutableDictionaryRef gSymMemo;
static NSMutableDictionary<NSString *, Class> *gClassAliases;
static NSMutableDictionary<NSString *, NSString *> *gCFStrCache;
static CFMutableDictionaryRef gCFStrPtrMemo;

void *lift27_intercept(const char *bareName);
void *lift27_builtin(const char *bareName);

static void *bp27_memo_ptr_get(CFMutableDictionaryRef dict, const char *keyPtr) {
    if (!dict || !keyPtr) return NULL;
    return (void *)CFDictionaryGetValue(dict, keyPtr);
}

void BP27_LiftRegisterClassAlias(NSString *name27, Class targetCls) {
    if (!name27 || !targetCls) return;
    os_unfair_lock_lock(&gMemoLock);
    if (!gClassAliases) gClassAliases = [NSMutableDictionary new];
    gClassAliases[name27] = targetCls;
    if (gClsMemo) CFDictionaryRemoveAllValues(gClsMemo);
    os_unfair_lock_unlock(&gMemoLock);
}

static void *bp27_class_lookup_uncached(const char *name) {
    if (!name || !name[0]) return NULL;
    void *found = (__bridge void *)objc_getClass(name);
    if (!found) {
        NSString *key = [NSString stringWithUTF8String:name];
        os_unfair_lock_lock(&gMemoLock);
        if (gClassAliases) found = (__bridge void *)gClassAliases[key];
        os_unfair_lock_unlock(&gMemoLock);
    }
    if (!found) {
        if (strcmp(name, "SBFlexibleWindowingAutoLayoutGroup") == 0) found = (__bridge void *)[BP27AutoLayoutGroup class];
        else if (strcmp(name, "SBFlexibleWindowingAutoLayoutSpace") == 0) found = (__bridge void *)[BP27AutoLayoutSpace class];
        else if (strcmp(name, "SBFlexibleWindowingAutoLayoutItem") == 0) found = (__bridge void *)[BP27AutoLayoutItem class];
        else if (strcmp(name, "SBWindowingStrip") == 0) found = (__bridge void *)[BP27WindowingStrip class];
    }
    return found;
}

void *lift27_class_lookup(const char *name) {
    if (!name || !name[0]) return NULL;
    os_unfair_lock_lock(&gMemoLock);
    if (!gClsMemo) gClsMemo = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    if (CFDictionaryContainsKey(gClsMemo, name)) {
        void *cached = bp27_memo_ptr_get(gClsMemo, name);
        os_unfair_lock_unlock(&gMemoLock);
        return cached;
    }
    os_unfair_lock_unlock(&gMemoLock);

    void *found = bp27_class_lookup_uncached(name);
    os_unfair_lock_lock(&gMemoLock);
    if (gClsMemo && found) CFDictionarySetValue(gClsMemo, name, found);
    os_unfair_lock_unlock(&gMemoLock);
    return found;
}

long lift27_ivoff_lookup(const char *spec) {
    if (!spec || !spec[0]) return -1;
    os_unfair_lock_lock(&gMemoLock);
    if (!gIvMemo) gIvMemo = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    if (CFDictionaryContainsKey(gIvMemo, spec)) {
        long cached = (long)(intptr_t)CFDictionaryGetValue(gIvMemo, spec);
        os_unfair_lock_unlock(&gMemoLock);
        return cached;
    }
    os_unfair_lock_unlock(&gMemoLock);

    long off = -1;
    const char *dot = strchr(spec, '.');
    if (dot) {
        size_t clen = (size_t)(dot - spec);
        if (clen > 0 && clen < 256) {
            char cname[256];
            memcpy(cname, spec, clen);
            cname[clen] = '\0';
            Class cls = (__bridge Class)bp27_class_lookup_uncached(cname);
            Ivar iv = cls ? class_getInstanceVariable(cls, dot + 1) : NULL;
            if (iv) off = (long)ivar_getOffset(iv);
        }
    }
    os_unfair_lock_lock(&gMemoLock);
    if (gIvMemo) CFDictionarySetValue(gIvMemo, spec, (const void *)(intptr_t)off);
    os_unfair_lock_unlock(&gMemoLock);
    return off;
}

void *lift27_cfstr(const char *utf8) {
    if (!utf8) utf8 = "";
    os_unfair_lock_lock(&gMemoLock);
    if (!gCFStrPtrMemo) gCFStrPtrMemo = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    void *fast = bp27_memo_ptr_get(gCFStrPtrMemo, utf8);
    if (fast) {
        os_unfair_lock_unlock(&gMemoLock);
        return fast;
    }
    if (!gCFStrCache) gCFStrCache = [NSMutableDictionary new];
    NSString *key = [NSString stringWithUTF8String:utf8] ?: @"";
    NSString *cached = gCFStrCache[key];
    if (!cached) {
        cached = [key copy];
        gCFStrCache[key] = cached;
    }
    void *res = (__bridge void *)cached;
    if (res) CFDictionarySetValue(gCFStrPtrMemo, utf8, res);
    os_unfair_lock_unlock(&gMemoLock);
    return res;
}

void *lift27_gsym_cached(const char *n) {
    if (!n) return NULL;
    const char *orig = n;
    os_unfair_lock_lock(&gMemoLock);
    if (!gSymMemo) gSymMemo = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    if (CFDictionaryContainsKey(gSymMemo, orig)) {
        void *cached = (void *)CFDictionaryGetValue(gSymMemo, orig);
        os_unfair_lock_unlock(&gMemoLock);
        return cached;
    }
    os_unfair_lock_unlock(&gMemoLock);

    if (*n == '_') n++;
    void *p = lift27_intercept(n);
    if (!p) p = dlsym(RTLD_DEFAULT, n);
    if (!p) p = lift27_builtin(n);

    os_unfair_lock_lock(&gMemoLock);
    if (gSymMemo) CFDictionarySetValue(gSymMemo, orig, p);
    os_unfair_lock_unlock(&gMemoLock);
    return p;
}

// Explicit 27.3.1 -> 16.0 selector shim table executed before every CALLMSG / CALLSUPER.
// Only rewrites selectors proven renamed or incompatible on 16.0 (20A8372).
typedef struct {
    const char *from27;
    const char *to16;
} BP27SelShim;

static const BP27SelShim kBP27SelShims[] = {
    { "isOccludedInContinuousExposeStage", "isOccludedInCenterStage" },
};
static SEL gBP27ShimFrom[sizeof(kBP27SelShims) / sizeof(kBP27SelShims[0])];
static SEL gBP27ShimTo[sizeof(kBP27SelShims) / sizeof(kBP27SelShims[0])];
static BOOL gBP27ShimsReady;

static CFMutableSetRef gBP27BlockedSelLog;

void lift27_msg_fix(uint64_t *X) {
    if (!X || !X[1]) return;
    if (!gBP27ShimsReady) {
        for (size_t i = 0; i < sizeof(kBP27SelShims) / sizeof(kBP27SelShims[0]); i++) {
            gBP27ShimFrom[i] = sel_registerName(kBP27SelShims[i].from27);
            gBP27ShimTo[i] = sel_registerName(kBP27SelShims[i].to16);
        }
        gBP27ShimsReady = YES;
    }
    SEL s = NULL;
    memcpy(&s, &X[1], sizeof(s));
    id recv = (__bridge id)(void *)(uintptr_t)X[0];
    if (!recv || !s) return;
    for (size_t i = 0; i < sizeof(kBP27SelShims) / sizeof(kBP27SelShims[0]); i++) {
        if (sel_isEqual(s, gBP27ShimFrom[i]) && ![recv respondsToSelector:s] && [recv respondsToSelector:gBP27ShimTo[i]]) {
            uint64_t next = 0;
            memcpy(&next, &gBP27ShimTo[i], sizeof(gBP27ShimTo[i]));
            X[1] = next;
            return;
        }
    }
    // Forwarding-safe runtime guard: if recv neither responds to s nor forwards it,
    // redirect to nil (X[0] = 0) instead of crashing SpringBoard with NSInvalidArgumentException.
    if (![recv respondsToSelector:s]) {
        BOOL canForward = ([recv respondsToSelector:@selector(forwardingTargetForSelector:)] && [recv forwardingTargetForSelector:s] != nil)
                       || ([recv respondsToSelector:@selector(methodSignatureForSelector:)] && [recv methodSignatureForSelector:s] != nil);
        if (!canForward) {
            os_unfair_lock_lock(&gMemoLock);
            if (!gBP27BlockedSelLog) gBP27BlockedSelLog = CFSetCreateMutable(NULL, 0, NULL);
            BOOL first = gBP27BlockedSelLog && !CFSetContainsValue(gBP27BlockedSelLog, (const void *)s);
            if (first && gBP27BlockedSelLog) CFSetAddValue(gBP27BlockedSelLog, (const void *)s);
            os_unfair_lock_unlock(&gMemoLock);
            if (first) {
                BP27_Anomaly("lift", @"blocked unrecognized selector -[%@ %@] (safe nil return)",
                             NSStringFromClass(object_getClass(recv)) ?: @"?", NSStringFromSelector(s) ?: @"?");
            }
            X[0] = 0;
        }
    }
}

void lift27_super_fix(uint64_t *X) {
    if (!X || !X[0] || !X[1]) return;
    if (!gBP27ShimsReady) {
        for (size_t i = 0; i < sizeof(kBP27SelShims) / sizeof(kBP27SelShims[0]); i++) {
            gBP27ShimFrom[i] = sel_registerName(kBP27SelShims[i].from27);
            gBP27ShimTo[i] = sel_registerName(kBP27SelShims[i].to16);
        }
        gBP27ShimsReady = YES;
    }
    SEL s = NULL;
    memcpy(&s, &X[1], sizeof(s));
    if (!s) return;
    // On objc_msgSendSuper2, X[0] points to struct objc_super { id receiver; Class current_class; }.
    struct bp27_objc_super_hdr { void *receiver; void *cls; };
    struct bp27_objc_super_hdr *sup = (struct bp27_objc_super_hdr *)(uintptr_t)X[0];
    if (!sup->receiver) return;
    id recv = (__bridge id)sup->receiver;
    for (size_t i = 0; i < sizeof(kBP27SelShims) / sizeof(kBP27SelShims[0]); i++) {
        if (sel_isEqual(s, gBP27ShimFrom[i]) && ![recv respondsToSelector:s] && [recv respondsToSelector:gBP27ShimTo[i]]) {
            uint64_t next = 0;
            memcpy(&next, &gBP27ShimTo[i], sizeof(gBP27ShimTo[i]));
            X[1] = next;
            return;
        }
    }
}

// ------------------------------------------------------------------ 27.3.1 symbol intercepts

static void *bp27_malloc_type_calloc(size_t count, size_t size, unsigned long long type_id) {
    (void)type_id;
    return calloc(count, size);
}

static void *bp27_platform_memset(void *dst, int val, size_t n) {
    return memset(dst, val, n);
}

static void bp27_os_log_noop(void *dso, void *log, uint8_t type, const char *fmt, void *buf, uint32_t size) {
    (void)dso; (void)log; (void)type; (void)fmt; (void)buf; (void)size;
}

static os_log_t bp27_log_disabled(void) {
    return OS_LOG_DISABLED;
}

static void bp27_log_coalesced_noop(void *a, void *b, void *c) {
    (void)a; (void)b; (void)c;
}

// ------------------------------------------------------------------ CGRegion fallback (pure C/CF)

@interface BP27LiftRegion : NSObject {
@public
    CGRect *rects;
    NSUInteger count;
}
@end

@implementation BP27LiftRegion
- (void)dealloc {
    free(rects);
}
@end

typedef struct {
    CGRect *rects;
    NSUInteger count;
    NSUInteger index;
} BP27LiftRegionEnum;

static BP27LiftRegion *bp27_region_make(const CGRect *src, NSUInteger n) {
    BP27LiftRegion *r = [BP27LiftRegion new];
    if (n > 0) {
        r->rects = (CGRect *)malloc(sizeof(CGRect) * n);
        NSUInteger w = 0;
        for (NSUInteger i = 0; i < n; i++) {
            if (!CGRectIsEmpty(src[i]) && !CGRectIsNull(src[i])) {
                r->rects[w++] = src[i];
            }
        }
        r->count = w;
    }
    return r;
}

static const void *bp27_CGRegionCreateWithRect(CGRect rect) {
    BP27LiftRegion *r = (CGRectIsEmpty(rect) || CGRectIsNull(rect)) ? bp27_region_make(NULL, 0) : bp27_region_make(&rect, 1);
    return CFBridgingRetain(r);
}

static const void *bp27_SBSafeAutoreleasedRegionFromCGRect(CGRect rect) {
    BP27LiftRegion *r = (CGRectIsEmpty(rect) || CGRectIsNull(rect)) ? bp27_region_make(NULL, 0) : bp27_region_make(&rect, 1);
    return CFAutorelease(CFBridgingRetain(r));
}

static bool bp27_CGRegionIsEmpty(const void *region) {
    if (!region) return true;
    BP27LiftRegion *r = (__bridge BP27LiftRegion *)region;
    return r->count == 0;
}

static const void *bp27_CGRegionCreateUnionWithRegion(const void *a, const void *b) {
    BP27LiftRegion *ra = a ? (__bridge BP27LiftRegion *)a : nil;
    BP27LiftRegion *rb = b ? (__bridge BP27LiftRegion *)b : nil;
    NSUInteger na = ra ? ra->count : 0, nb = rb ? rb->count : 0;
    CGRect *buf = (na + nb) ? (CGRect *)malloc(sizeof(CGRect) * (na + nb)) : NULL;
    if (na) memcpy(buf, ra->rects, sizeof(CGRect) * na);
    if (nb) memcpy(buf + na, rb->rects, sizeof(CGRect) * nb);
    BP27LiftRegion *out = bp27_region_make(buf, na + nb);
    free(buf);
    return CFBridgingRetain(out);
}

static const void *bp27_CGRegionCreateIntersectionWithRect(const void *a, CGRect rect) {
    BP27LiftRegion *ra = a ? (__bridge BP27LiftRegion *)a : nil;
    NSUInteger na = ra ? ra->count : 0;
    CGRect *buf = na ? (CGRect *)malloc(sizeof(CGRect) * na) : NULL;
    NSUInteger w = 0;
    for (NSUInteger i = 0; i < na; i++) {
        CGRect inter = CGRectIntersection(ra->rects[i], rect);
        if (!CGRectIsNull(inter) && !CGRectIsEmpty(inter)) buf[w++] = inter;
    }
    BP27LiftRegion *out = bp27_region_make(buf, w);
    free(buf);
    return CFBridgingRetain(out);
}

static const void *bp27_CGRegionCreateIntersectionWithRegion(const void *a, const void *b) {
    BP27LiftRegion *ra = a ? (__bridge BP27LiftRegion *)a : nil;
    BP27LiftRegion *rb = b ? (__bridge BP27LiftRegion *)b : nil;
    NSUInteger na = ra ? ra->count : 0, nb = rb ? rb->count : 0;
    NSUInteger cap = na * nb;
    CGRect *buf = cap ? (CGRect *)malloc(sizeof(CGRect) * cap) : NULL;
    NSUInteger w = 0;
    for (NSUInteger i = 0; i < na; i++) {
        for (NSUInteger j = 0; j < nb; j++) {
            CGRect inter = CGRectIntersection(ra->rects[i], rb->rects[j]);
            if (!CGRectIsNull(inter) && !CGRectIsEmpty(inter)) buf[w++] = inter;
        }
    }
    BP27LiftRegion *out = bp27_region_make(buf, w);
    free(buf);
    return CFBridgingRetain(out);
}

// Subtract rect B from rect A into up to 4 disjoint residual rects.
static NSUInteger bp27_rect_subtract(CGRect a, CGRect b, CGRect out[4]) {
    CGRect inter = CGRectIntersection(a, b);
    if (CGRectIsNull(inter) || CGRectIsEmpty(inter)) {
        out[0] = a;
        return 1;
    }
    NSUInteger n = 0;
    double ax0 = CGRectGetMinX(a), ax1 = CGRectGetMaxX(a), ay0 = CGRectGetMinY(a), ay1 = CGRectGetMaxY(a);
    double ix0 = CGRectGetMinX(inter), ix1 = CGRectGetMaxX(inter), iy0 = CGRectGetMinY(inter), iy1 = CGRectGetMaxY(inter);
    if (iy0 > ay0) out[n++] = CGRectMake(ax0, ay0, ax1 - ax0, iy0 - ay0);
    if (ay1 > iy1) out[n++] = CGRectMake(ax0, iy1, ax1 - ax0, ay1 - iy1);
    if (ix0 > ax0) out[n++] = CGRectMake(ax0, iy0, ix0 - ax0, iy1 - iy0);
    if (ax1 > ix1) out[n++] = CGRectMake(ix1, iy0, ax1 - ix1, iy1 - iy0);
    return n;
}

static const void *bp27_CGRegionCreateDifferenceWithRegion(const void *a, const void *b) {
    BP27LiftRegion *ra = a ? (__bridge BP27LiftRegion *)a : nil;
    BP27LiftRegion *rb = b ? (__bridge BP27LiftRegion *)b : nil;
    NSUInteger na = ra ? ra->count : 0, nb = rb ? rb->count : 0;
    if (na == 0) return CFBridgingRetain(bp27_region_make(NULL, 0));
    NSUInteger curCount = na;
    CGRect *cur = (CGRect *)malloc(sizeof(CGRect) * curCount);
    memcpy(cur, ra->rects, sizeof(CGRect) * curCount);
    for (NSUInteger j = 0; j < nb && curCount > 0; j++) {
        CGRect *nxt = (CGRect *)malloc(sizeof(CGRect) * curCount * 4);
        NSUInteger nw = 0;
        for (NSUInteger i = 0; i < curCount; i++) {
            CGRect pieces[4];
            NSUInteger pn = bp27_rect_subtract(cur[i], rb->rects[j], pieces);
            for (NSUInteger k = 0; k < pn; k++) nxt[nw++] = pieces[k];
        }
        free(cur);
        cur = nxt;
        curCount = nw;
    }
    BP27LiftRegion *out = bp27_region_make(cur, curCount);
    free(cur);
    return CFBridgingRetain(out);
}

static bool bp27_CGRegionIntersectsRegion(const void *a, const void *b) {
    BP27LiftRegion *ra = a ? (__bridge BP27LiftRegion *)a : nil;
    BP27LiftRegion *rb = b ? (__bridge BP27LiftRegion *)b : nil;
    if (!ra || !rb) return false;
    for (NSUInteger i = 0; i < ra->count; i++) {
        for (NSUInteger j = 0; j < rb->count; j++) {
            if (CGRectIntersectsRect(ra->rects[i], rb->rects[j])) return true;
        }
    }
    return false;
}

static void *bp27_CGRegionEnumeratorCreate(const void *region) {
    BP27LiftRegion *r = region ? (__bridge BP27LiftRegion *)region : nil;
    BP27LiftRegionEnum *en = (BP27LiftRegionEnum *)calloc(1, sizeof(BP27LiftRegionEnum));
    if (r && r->count > 0) {
        en->rects = (CGRect *)malloc(sizeof(CGRect) * r->count);
        memcpy(en->rects, r->rects, sizeof(CGRect) * r->count);
        en->count = r->count;
    }
    return en;
}

static CGRect *bp27_CGRegionEnumeratorGetNextRect(void *enumerator) {
    if (!enumerator) return NULL;
    BP27LiftRegionEnum *en = (BP27LiftRegionEnum *)enumerator;
    if (en->index >= en->count) return NULL;
    return &en->rects[en->index++];
}

static void bp27_CGRegionEnumeratorRelease(void *enumerator) {
    if (!enumerator) return;
    BP27LiftRegionEnum *en = (BP27LiftRegionEnum *)enumerator;
    free(en->rects);
    free(en);
}

// ------------------------------------------------------------------ Small math/UI fallbacks

static BOOL bp27_BSFloatIsZero(double v) { return fabs(v) < 1e-6; }
static BOOL bp27_BSFloatEqualToFloat(double a, double b) { return fabs(a - b) < 1e-6; }
static BOOL bp27_BSFloatApproximatelyEqualToFloat(double a, double b) { return fabs(a - b) < 1e-3; }
static BOOL bp27_BSEqualObjects(id a, id b) { return (a == b) || [a isEqual:b]; }
static CGPoint bp27_UIRectGetCenter(CGRect r) { return CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r)); }
static CGSize bp27_UISizeRoundToScale(CGSize s, double scale) {
    if (!isfinite(scale) || scale <= 0.0) scale = 1.0;
    return CGSizeMake(round(s.width * scale) / scale, round(s.height * scale) / scale);
}
static CGRect bp27_UIRectRoundToScale(CGRect r, double scale) {
    if (!isfinite(scale) || scale <= 0.0) scale = 1.0;
    return CGRectMake(round(r.origin.x * scale) / scale, round(r.origin.y * scale) / scale,
                      round(r.size.width * scale) / scale, round(r.size.height * scale) / scale);
}
static CGRect bp27_UIRectInsetEdges(CGRect r, NSUInteger edges, double amt) {
    if (edges & UIRectEdgeTop)    { r.origin.y += amt; r.size.height -= amt; }
    if (edges & UIRectEdgeBottom) { r.size.height -= amt; }
    if (edges & UIRectEdgeLeft)   { r.origin.x += amt; r.size.width -= amt; }
    if (edges & UIRectEdgeRight)  { r.size.width -= amt; }
    return r;
}

void *lift27_intercept(const char *bareName) {
    if (!bareName) return NULL;
    if (strcmp(bareName, "malloc_type_calloc") == 0) return (void *)bp27_malloc_type_calloc;
    if (strcmp(bareName, "_platform_memset") == 0) return (void *)bp27_platform_memset;
    if (strcmp(bareName, "_os_log_impl") == 0 ||
        strcmp(bareName, "_os_log_debug_impl") == 0 ||
        strcmp(bareName, "_os_log_error_impl") == 0 ||
        strcmp(bareName, "_os_log_fault_impl") == 0) {
        return (void *)bp27_os_log_noop;
    }
    if (strcmp(bareName, "_SBIndirectGestureLog") == 0) return (void *)bp27_log_disabled;
    if (strcmp(bareName, "_SBLogCoalescedTouchesForGestureAndView") == 0) return (void *)bp27_log_coalesced_noop;
    if (strcmp(bareName, "SBSafeAutoreleasedRegionFromCGRect") == 0) return (void *)bp27_SBSafeAutoreleasedRegionFromCGRect;
    if (strcmp(bareName, "CGRegionCreateWithRect") == 0) return (void *)bp27_CGRegionCreateWithRect;
    if (strcmp(bareName, "CGRegionIsEmpty") == 0) return (void *)bp27_CGRegionIsEmpty;
    if (strcmp(bareName, "CGRegionCreateUnionWithRegion") == 0) return (void *)bp27_CGRegionCreateUnionWithRegion;
    if (strcmp(bareName, "CGRegionCreateIntersectionWithRect") == 0) return (void *)bp27_CGRegionCreateIntersectionWithRect;
    if (strcmp(bareName, "CGRegionCreateIntersectionWithRegion") == 0) return (void *)bp27_CGRegionCreateIntersectionWithRegion;
    if (strcmp(bareName, "CGRegionCreateDifferenceWithRegion") == 0) return (void *)bp27_CGRegionCreateDifferenceWithRegion;
    if (strcmp(bareName, "CGRegionIntersectsRegion") == 0) return (void *)bp27_CGRegionIntersectsRegion;
    if (strcmp(bareName, "CGRegionEnumeratorCreate") == 0) return (void *)bp27_CGRegionEnumeratorCreate;
    if (strcmp(bareName, "CGRegionEnumeratorGetNextRect") == 0) return (void *)bp27_CGRegionEnumeratorGetNextRect;
    if (strcmp(bareName, "CGRegionEnumeratorRelease") == 0) return (void *)bp27_CGRegionEnumeratorRelease;
    return NULL;
}

void *lift27_builtin(const char *bareName) {
    if (!bareName) return NULL;
    if (strcmp(bareName, "BSFloatIsZero") == 0) return (void *)bp27_BSFloatIsZero;
    if (strcmp(bareName, "BSFloatEqualToFloat") == 0) return (void *)bp27_BSFloatEqualToFloat;
    if (strcmp(bareName, "BSFloatApproximatelyEqualToFloat") == 0) return (void *)bp27_BSFloatApproximatelyEqualToFloat;
    if (strcmp(bareName, "BSEqualObjects") == 0) return (void *)bp27_BSEqualObjects;
    if (strcmp(bareName, "UIRectGetCenter") == 0) return (void *)bp27_UIRectGetCenter;
    if (strcmp(bareName, "UISizeRoundToScale") == 0) return (void *)bp27_UISizeRoundToScale;
    if (strcmp(bareName, "UIRectRoundToScale") == 0) return (void *)bp27_UIRectRoundToScale;
    if (strcmp(bareName, "UIRectInsetEdges") == 0) return (void *)bp27_UIRectInsetEdges;
    return NULL;
}

// ------------------------------------------------------------------ Live 16.0 compatibility shims
// Real 16.0 method implementations for 27.3.1 helper selectors called by lifted methods.

static const void *kBP27ScrollAttrFrameKey = &kBP27ScrollAttrFrameKey;

static BOOL bp27_shim_supportsMultiwindow(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    return YES;
}

static CGRect bp27_shim_scrollAttrFrame(id self, SEL _cmd) {
    (void)_cmd;
    NSValue *v = objc_getAssociatedObject(self, kBP27ScrollAttrFrameKey);
    return v ? [v CGRectValue] : CGRectZero;
}

static void bp27_shim_scrollAttrSetFrame(id self, SEL _cmd, CGRect f) {
    (void)_cmd;
    objc_setAssociatedObject(self, kBP27ScrollAttrFrameKey, [NSValue valueWithCGRect:f], OBJC_ASSOCIATION_COPY_NONATOMIC);
}

static id bp27_shim_windowSceneBacklightController(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    Class cls = objc_getClass("SBBacklightController");
    if (cls && [cls respondsToSelector:@selector(sharedInstanceIfExists)]) {
        return ((id (*)(id, SEL))objc_msgSend)(cls, @selector(sharedInstanceIfExists));
    }
    if (cls && [cls respondsToSelector:@selector(sharedInstance)]) {
        return ((id (*)(id, SEL))objc_msgSend)(cls, @selector(sharedInstance));
    }
    return nil;
}

static id bp27_shim_initWithDebugName(id self, SEL _cmd, id debugName) {
    (void)_cmd; (void)debugName;
    return ((id (*)(id, SEL))objc_msgSend)(self, @selector(init));
}

static id bp27_shim_windowSceneAuthenticationStatusProvider(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    id app = [UIApplication sharedApplication];
    SEL authSel = sel_registerName("authenticationController");
    if (app && [app respondsToSelector:authSel]) {
        return ((id (*)(id, SEL))objc_msgSend)(app, authSel);
    }
    return nil;
}

static id bp27_switcherCoordinator(id switcherController) {
    SEL coordSel = sel_registerName("switcherCoordinator");
    if (switcherController && [switcherController respondsToSelector:coordSel]) {
        id coord = ((id (*)(id, SEL))objc_msgSend)(switcherController, coordSel);
        if (coord) return coord;
    }
    Class coordCls = objc_getClass("SBMainSwitcherControllerCoordinator");
    SEL sharedSel = sel_registerName("sharedInstanceIfExists");
    if (coordCls && [coordCls respondsToSelector:sharedSel]) {
        return ((id (*)(id, SEL))objc_msgSend)(coordCls, sharedSel);
    }
    return nil;
}

static const void *kBP27ContainerStatusBarAssertionKey = &kBP27ContainerStatusBarAssertionKey;

static id bp27_shim_switcherDeviceAppSceneHandleForDisplayItem(id self, SEL _cmd, id displayItem) {
    static __thread BOOL inFlight = NO;
    if (inFlight || !displayItem) return nil;
    inFlight = YES;
    id res = nil;
    // Unhooked native 16.0 method on SBMainSwitcherControllerCoordinator (never recurses into SBSwitcherController).
    id coord = bp27_switcherCoordinator(self);
    if (coord && [coord respondsToSelector:_cmd]) {
        res = ((id (*)(id, SEL, id))objc_msgSend)(coord, _cmd, displayItem);
    }
    inFlight = NO;
    return res;
}

static BOOL bp27_shim_switcherIsInAppStatusBarRequestedHidden(id self, SEL _cmd, id contentController) {
    (void)_cmd; (void)contentController;
    static __thread BOOL inFlight = NO;
    if (inFlight) return NO;
    inFlight = YES;
    // Never forward to switcherCoordinator (its lifted 27.3.1 method forwards back here).
    // Query native 16.0 -[SBSwitcherController isInAppStatusBarHidden] directly.
    BOOL hidden = NO;
    SEL nativeSel = sel_registerName("isInAppStatusBarHidden");
    if ([self respondsToSelector:nativeSel]) {
        hidden = ((BOOL (*)(id, SEL))objc_msgSend)(self, nativeSel);
    }
    inFlight = NO;
    return hidden;
}

static void bp27_shim_switcherSetContainerStatusBarHidden(id self, SEL _cmd, id contentController, BOOL hidden, NSUInteger partsHidden, double duration) {
    (void)_cmd; (void)contentController; (void)partsHidden;
    static __thread BOOL inFlight = NO;
    if (inFlight) return;
    inFlight = YES;
    // Never forward to switcherCoordinator (its lifted 27.3.1 method forwards back here).
    // Drive native 16.0 -[SBSwitcherController requestInAppStatusBarHiddenAssertionForReason:animated:] directly.
    id existing = objc_getAssociatedObject(self, kBP27ContainerStatusBarAssertionKey);
    if (hidden) {
        if (!existing) {
            SEL reqSel = sel_registerName("requestInAppStatusBarHiddenAssertionForReason:animated:");
            if ([self respondsToSelector:reqSel]) {
                id assertion = ((id (*)(id, SEL, id, BOOL))objc_msgSend)(
                    self, reqSel, @"BP27SwitcherContainerStatusBar", (duration > 0.0));
                if (assertion) {
                    objc_setAssociatedObject(self, kBP27ContainerStatusBarAssertionKey, assertion, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
            }
        }
    } else if (existing) {
        objc_setAssociatedObject(self, kBP27ContainerStatusBarAssertionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SEL invSel = sel_registerName("invalidate");
        if ([existing respondsToSelector:invSel]) {
            ((void (*)(id, SEL))objc_msgSend)(existing, invSel);
        }
    }
    inFlight = NO;
}

static BOOL bp27_shim_sceneHandleShouldSkipCrossfadeToLive(id self, SEL _cmd) {
    (void)_cmd;
    SEL appSel = sel_registerName("application");
    if (![self respondsToSelector:appSel]) return NO;
    id app = ((id (*)(id, SEL))objc_msgSend)(self, appSel);
    SEL infoSel = sel_registerName("info");
    if (!app || ![app respondsToSelector:infoSel]) return NO;
    id info = ((id (*)(id, SEL))objc_msgSend)(app, infoSel);
    SEL skipSel = sel_registerName("shouldSkipCrossfadeToLive");
    if (!info || ![info respondsToSelector:skipSel]) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(info, skipSel);
}

void BP27_InstallLiftCompatShims(void) {
    Class plat = objc_getClass("SBPlatformController");
    if (plat && !class_getInstanceMethod(plat, sel_registerName("supportsMultiwindow"))) {
        class_addMethod(plat, sel_registerName("supportsMultiwindow"), (IMP)bp27_shim_supportsMultiwindow, "B@:");
    }
    Class attr = objc_getClass("SBSwitcherScrollViewAttributes");
    if (attr) {
        if (!class_getInstanceMethod(attr, sel_registerName("frame"))) {
            class_addMethod(attr, sel_registerName("frame"), (IMP)bp27_shim_scrollAttrFrame, "{CGRect={CGPoint=dd}{CGSize=dd}}@:");
        }
        if (!class_getInstanceMethod(attr, sel_registerName("setFrame:"))) {
            class_addMethod(attr, sel_registerName("setFrame:"), (IMP)bp27_shim_scrollAttrSetFrame, "v@:{CGRect={CGPoint=dd}{CGSize=dd}}");
        }
    }
    Class ws = objc_getClass("SBWindowScene");
    if (ws) {
        if (!class_getInstanceMethod(ws, sel_registerName("backlightController"))) {
            class_addMethod(ws, sel_registerName("backlightController"), (IMP)bp27_shim_windowSceneBacklightController, "@@:");
        }
        if (!class_getInstanceMethod(ws, sel_registerName("authenticationStatusProvider"))) {
            class_addMethod(ws, sel_registerName("authenticationStatusProvider"), (IMP)bp27_shim_windowSceneAuthenticationStatusProvider, "@@:");
        }
    }
    Class tpv = objc_getClass("SBFTouchPassThroughView");
    if (tpv && !class_getInstanceMethod(tpv, sel_registerName("initWithDebugName:"))) {
        class_addMethod(tpv, sel_registerName("initWithDebugName:"), (IMP)bp27_shim_initWithDebugName, "@@:@");
    }
    Class sw = objc_getClass("SBSwitcherController");
    if (sw) {
        SEL sceneHandleSel = sel_registerName("_deviceApplicationSceneHandleForDisplayItem:");
        if (!class_getInstanceMethod(sw, sceneHandleSel)) {
            class_addMethod(sw, sceneHandleSel, (IMP)bp27_shim_switcherDeviceAppSceneHandleForDisplayItem, "@@:@");
        }
        SEL sbReqHiddenSel = sel_registerName("isInAppStatusBarRequestedHiddenForSwitcherContentController:");
        if (!class_getInstanceMethod(sw, sbReqHiddenSel)) {
            class_addMethod(sw, sbReqHiddenSel, (IMP)bp27_shim_switcherIsInAppStatusBarRequestedHidden, "B@:@");
        }
        SEL sbSetHiddenSel = sel_registerName("switcherContentController:setContainerStatusBarHidden:partsHidden:animationDuration:");
        if (!class_getInstanceMethod(sw, sbSetHiddenSel)) {
            class_addMethod(sw, sbSetHiddenSel, (IMP)bp27_shim_switcherSetContainerStatusBarHidden, "v@:@BQd");
        }
    }
    Class sh = objc_getClass("SBDeviceApplicationSceneHandle");
    if (sh) {
        SEL skipSel = sel_registerName("shouldSkipCrossfadeToLive");
        if (!class_getInstanceMethod(sh, skipSel)) {
            class_addMethod(sh, skipSel, (IMP)bp27_shim_sceneHandleShouldSkipCrossfadeToLive, "B@:");
        }
    }
    BP27_Log("lift", @"installed 16.0 compatibility shims (supportsMultiwindow, scrollAttr.frame, backlightController, authenticationStatusProvider, initWithDebugName:, switcherController->coordinator x3, sceneHandle.shouldSkipCrossfadeToLive)");
}
