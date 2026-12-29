// liftdev27.h - Device-side runtime glue for Backport27 lifted C files (pure C, zero ARC/ObjC headers).
// Every lifted unit emits NAME_preflight() returning NULL when every class/ivar/symbol resolves on 16.0.
#ifndef BP27_LIFTDEV_H
#define BP27_LIFTDEV_H

#include "liftcommon27.h"
#include <dlfcn.h>
#include <mach-o/ldsyms.h>
#include <stddef.h>

#define LIFT27_DSO_HANDLE ((uint64_t)(uintptr_t)&_mh_dylib_header)

extern void *lift27_sel_registerName(const char *) __asm__("_sel_registerName");
extern void *lift27_objc_getClass(const char *) __asm__("_objc_getClass");
extern void *lift27_class_getInstanceVariable(void *, const char *) __asm__("_class_getInstanceVariable");
extern ptrdiff_t lift27_ivar_getOffset(void *) __asm__("_ivar_getOffset");
extern void lift27_objc_msgSend(void) __asm__("_objc_msgSend");
extern void lift27_objc_msgSendSuper2(void) __asm__("_objc_msgSendSuper2");
extern void *lift27_objc_retain(void *) __asm__("_objc_retain");
extern void lift27_objc_release(void *) __asm__("_objc_release");
extern void *lift27_objc_retainAutoreleasedReturnValue(void *) __asm__("_objc_retainAutoreleasedReturnValue");
extern void *lift27_objc_unsafeClaimAutoreleasedReturnValue(void *) __asm__("_objc_unsafeClaimAutoreleasedReturnValue");
extern void *lift27_objc_autorelease(void *) __asm__("_objc_autorelease");
extern void *lift27_objc_retainAutorelease(void *) __asm__("_objc_retainAutorelease");
extern void *lift27_objc_autoreleaseReturnValue(void *) __asm__("_objc_autoreleaseReturnValue");
extern void *lift27_objc_retainAutoreleaseReturnValue(void *) __asm__("_objc_retainAutoreleaseReturnValue");
extern void lift27_objc_storeStrong(void **, void *) __asm__("_objc_storeStrong");
extern void lift27_objc_enumerationMutation(void *) __asm__("_objc_enumerationMutation");
extern void *lift27_objc_loadWeakRetained(void **) __asm__("_objc_loadWeakRetained");
extern void *lift27_objc_initWeak(void **, void *) __asm__("_objc_initWeak");
extern void *lift27_objc_storeWeak(void **, void *) __asm__("_objc_storeWeak");
extern void lift27_objc_copyWeak(void **, void **) __asm__("_objc_copyWeak");
extern void lift27_objc_destroyWeak(void **) __asm__("_objc_destroyWeak");
extern void lift27_stack_chk_fail(void) __asm__("___stack_chk_fail");

#define LIFT27_ENTRY() ((void)0)
#define LIFT27_STKINIT(p) ((void)0)

extern void *lift27_class_lookup(const char *name);
extern long lift27_ivoff_lookup(const char *spec);
extern void *lift27_builtin(const char *bareName);
extern void *lift27_intercept(const char *bareName);
extern void *lift27_cfstr(const char *utf8);
extern void lift27_msg_fix(uint64_t *X);
extern void lift27_super_fix(uint64_t *X);

#define SEL(t, i) lift27_sel_registerName((t)[i])
#define CLS(t, i) lift27_class_lookup((t)[i])
#define IVOFF(t, i) lift27_ivoff_lookup((t)[i])
#define CFSTR_(t, i) lift27_cfstr((t)[i])

extern void *lift27_gsym_cached(const char *n);
static inline void *lift27_gsym(const char *n) {
    return lift27_gsym_cached(n);
}
#define GSYM(t, i) lift27_gsym((t)[i])

static inline const char *lift27_preflight(const char *const *fns, int nf,
                                           const char *const *cls, int nc,
                                           const char *const *ivs, int ni) {
    static char buf[1024];
    size_t n = 0;
    buf[0] = 0;
#define LIFT27_PF_ADD(s) do { size_t l_ = strlen(s); if (n + l_ + 2 < sizeof buf) { \
    if (n) buf[n++] = ','; memcpy(buf + n, (s), l_); n += l_; buf[n] = 0; } } while (0)
    for (int k = 0; k < nf; k++) if (fns[k] && !lift27_gsym(fns[k])) LIFT27_PF_ADD(fns[k]);
    for (int k = 0; k < nc; k++) if (cls[k] && !lift27_class_lookup(cls[k])) LIFT27_PF_ADD(cls[k]);
    for (int k = 0; k < ni; k++) if (ivs[k] && lift27_ivoff_lookup(ivs[k]) < 0) LIFT27_PF_ADD(ivs[k]);
    return n ? buf : 0;
#undef LIFT27_PF_ADD
}
#define LIFT27_PREFLIGHT(f, c, i) lift27_preflight( \
    (f), (int)(sizeof(f) / sizeof((f)[0])), \
    (c), (int)(sizeof(c) / sizeof((c)[0])), \
    (i), (int)(sizeof(i) / sizeof((i)[0])))

#define LIFT27_STK(k) LD64(X[31] + 8 * (k))
#define LIFT27_ARGS X[0], X[1], X[2], X[3], X[4], X[5], X[6], X[7], \
    FD(VR[0][0]), FD(VR[1][0]), FD(VR[2][0]), FD(VR[3][0]), \
    FD(VR[4][0]), FD(VR[5][0]), FD(VR[6][0]), FD(VR[7][0]), \
    LIFT27_STK(0), LIFT27_STK(1), LIFT27_STK(2), LIFT27_STK(3), \
    LIFT27_STK(4), LIFT27_STK(5), LIFT27_STK(6), LIFT27_STK(7), \
    LIFT27_STK(8), LIFT27_STK(9), LIFT27_STK(10), LIFT27_STK(11)
#define LIFT27_PARAMS uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, \
    double, double, double, double, double, double, double, double, \
    uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, \
    uint64_t, uint64_t, uint64_t, uint64_t

#define LIFT27_CALL_x(fn)      do { X[0] = ((uint64_t (*)(LIFT27_PARAMS))(fn))(LIFT27_ARGS); } while (0)
#define LIFT27_CALL_v(fn)      do { ((void (*)(LIFT27_PARAMS))(fn))(LIFT27_ARGS); } while (0)
#define LIFT27_CALL_d(fn)      do { double r_ = ((double (*)(LIFT27_PARAMS))(fn))(LIFT27_ARGS); VR[0][0] = DB(r_); VR[0][1] = 0; } while (0)
#define LIFT27_CALL_point(fn)  do { Lift27Point r_ = ((Lift27Point (*)(LIFT27_PARAMS))(fn))(LIFT27_ARGS); VR[0][0] = DB(r_.x); VR[1][0] = DB(r_.y); VR[0][1] = VR[1][1] = 0; } while (0)
#define LIFT27_CALL_size(fn)   do { Lift27Size r_ = ((Lift27Size (*)(LIFT27_PARAMS))(fn))(LIFT27_ARGS); VR[0][0] = DB(r_.w); VR[1][0] = DB(r_.h); VR[0][1] = VR[1][1] = 0; } while (0)
#define LIFT27_CALL_rect(fn)   do { Lift27Rect r_ = ((Lift27Rect (*)(LIFT27_PARAMS))(fn))(LIFT27_ARGS); VR[0][0] = DB(r_.x); VR[1][0] = DB(r_.y); VR[2][0] = DB(r_.w); VR[3][0] = DB(r_.h); VR[0][1] = VR[1][1] = VR[2][1] = VR[3][1] = 0; } while (0)
#define LIFT27_CALL_insets(fn) do { Lift27Insets r_ = ((Lift27Insets (*)(LIFT27_PARAMS))(fn))(LIFT27_ARGS); VR[0][0] = DB(r_.top); VR[1][0] = DB(r_.left); VR[2][0] = DB(r_.bottom); VR[3][0] = DB(r_.right); VR[0][1] = VR[1][1] = VR[2][1] = VR[3][1] = 0; } while (0)
#define LIFT27_CALL_pair(fn)   do { Lift27Pair r_ = ((Lift27Pair (*)(LIFT27_PARAMS))(fn))(LIFT27_ARGS); X[0] = r_.a; X[1] = r_.b; } while (0)
#define LIFT27_CALL_sret24(fn) do { Lift27SRet24 *dst_ = (Lift27SRet24 *)(uintptr_t)X[8]; *dst_ = ((Lift27SRet24 (*)(LIFT27_PARAMS))(fn))(LIFT27_ARGS); } while (0)
#define LIFT27_CALL_sret32(fn) do { Lift27SRet32 *dst_ = (Lift27SRet32 *)(uintptr_t)X[8]; *dst_ = ((Lift27SRet32 (*)(LIFT27_PARAMS))(fn))(LIFT27_ARGS); } while (0)
#define LIFT27_CALL_sret48(fn) do { Lift27SRet48 *dst_ = (Lift27SRet48 *)(uintptr_t)X[8]; *dst_ = ((Lift27SRet48 (*)(LIFT27_PARAMS))(fn))(LIFT27_ARGS); } while (0)
#define LIFT27_CALL_sret64(fn) do { Lift27SRet64 *dst_ = (Lift27SRet64 *)(uintptr_t)X[8]; *dst_ = ((Lift27SRet64 (*)(LIFT27_PARAMS))(fn))(LIFT27_ARGS); } while (0)
#define LIFT27_CALL_sret80(fn) do { Lift27SRet80 *dst_ = (Lift27SRet80 *)(uintptr_t)X[8]; *dst_ = ((Lift27SRet80 (*)(LIFT27_PARAMS))(fn))(LIFT27_ARGS); } while (0)

#define CALLPTR(fn, kind) LIFT27_CALL_##kind(fn)
#define CALLLOCAL(fn, kind) LIFT27_CALL_##kind((void *)(fn))
#define CALLMSG(kind) do { lift27_msg_fix(X); LIFT27_CALL_##kind((void *)lift27_objc_msgSend); } while (0)
#define CALLSUPER(kind) do { lift27_super_fix(X); LIFT27_CALL_##kind((void *)lift27_objc_msgSendSuper2); } while (0)
#define CALLFN(t, i, kind) do { void *f_ = lift27_gsym((t)[i]); if (f_) LIFT27_CALL_##kind(f_); } while (0)

extern void *__dso_handle;
#define LIFT27_DSO() ((void *)&__dso_handle)
#define RT_RETAIN(p) lift27_objc_retain(p)
#define RT_RELEASE(p) lift27_objc_release(p)
#define RT_CLAIM(p) lift27_objc_retainAutoreleasedReturnValue(p)
#define RT_UNSAFECLAIM(p) lift27_objc_unsafeClaimAutoreleasedReturnValue(p)
#define RT_AUTORELEASE(p) lift27_objc_autorelease(p)
#define RT_RETAINAUTORELEASE(p) lift27_objc_retainAutorelease(p)
#define RT_AUTORELEASERV(p) lift27_objc_autoreleaseReturnValue(p)
#define RT_RETAINAUTORELEASERV(p) lift27_objc_retainAutoreleaseReturnValue(p)
#define RT_STORESTRONG(a, b) lift27_objc_storeStrong((a), (b))
#define RT_ENUMMUT(p) lift27_objc_enumerationMutation(p)
#define STACKFAIL() lift27_stack_chk_fail()

#endif // BP27_LIFTDEV_H
