// liftcommon27.h - Shared C macros for code emitted by Backport27/tools/a2c27/a2c27.py.
// One ARM64(e) instruction = one C statement (register file X[32], VR[32][2], NZCV flags, byte-array stack).
// Modeled on Backport162's proven liftcommon.h, extended with full NEON 2d/4s and CGPoint/UIEdgeInsets helpers.
#ifndef BP27_LIFTCOMMON_H
#define BP27_LIFTCOMMON_H

#pragma clang diagnostic ignored "-Wunused-label"
#pragma clang diagnostic ignored "-Wunused-variable"
#pragma clang diagnostic ignored "-Wunused-but-set-variable"
#pragma clang diagnostic ignored "-Wunused-function"
#pragma clang diagnostic ignored "-Wunused-value"
#pragma clang diagnostic ignored "-Wparentheses-equality"

#include <math.h>
#include <stdint.h>
#include <string.h>

static uint64_t lift27_guard_cell = 0x5a17c0de2731c0deULL;

typedef struct { double x, y; } Lift27Point;
typedef struct { double w, h; } Lift27Size;
typedef struct { double x, y, w, h; } Lift27Rect;
typedef struct { double top, left, bottom, right; } Lift27Insets;
typedef struct { uint64_t a, b; } Lift27Pair;
typedef struct { uint64_t w[3]; } Lift27SRet24;
typedef struct { uint64_t w[4]; } Lift27SRet32;
typedef struct { uint64_t w[6]; } Lift27SRet48;
typedef struct { uint64_t w[8]; } Lift27SRet64;
typedef struct { uint64_t w[10]; } Lift27SRet80;

static inline uint64_t lift27_ld(uint64_t a, int n) { uint64_t v = 0; memcpy(&v, (const void *)(uintptr_t)a, (size_t)n); return v; }
static inline void lift27_st(uint64_t a, uint64_t v, int n) { memcpy((void *)(uintptr_t)a, &v, (size_t)n); }
#define LD8(a)  lift27_ld((a), 1)
#define LD16(a) lift27_ld((a), 2)
#define LD32(a) lift27_ld((a), 4)
#define LD64(a) lift27_ld((a), 8)
#define ST8(a, v)  lift27_st((a), (uint64_t)(v), 1)
#define ST16(a, v) lift27_st((a), (uint64_t)(v), 2)
#define ST32(a, v) lift27_st((a), (uint64_t)(v), 4)
#define ST64(a, v) lift27_st((a), (uint64_t)(v), 8)

static inline double lift27_fd(uint64_t b) { double d; memcpy(&d, &b, 8); return d; }
static inline uint64_t lift27_db(double d) { uint64_t b; memcpy(&b, &d, 8); return b; }
static inline float lift27_fs(uint64_t b) { uint32_t w = (uint32_t)b; float f; memcpy(&f, &w, 4); return f; }
static inline uint64_t lift27_sb(float f) { uint32_t w; memcpy(&w, &f, 4); return (uint64_t)w; }
#define FD(b) lift27_fd(b)
#define DB(d) lift27_db(d)
#define FS(b) lift27_fs(b)
#define SB(f) lift27_sb(f)

// ARM64 NZCV helpers
static inline void lift27_set_nzcv_add64(uint64_t a, uint64_t b, uint64_t r, int *N, int *Z, int *C, int *V) {
    *N = (int)(r >> 63);
    *Z = (r == 0);
    *C = (r < a);
    *V = (int)((~(a ^ b) & (a ^ r)) >> 63);
}
static inline void lift27_set_nzcv_sub64(uint64_t a, uint64_t b, uint64_t r, int *N, int *Z, int *C, int *V) {
    *N = (int)(r >> 63);
    *Z = (r == 0);
    *C = (a >= b);
    *V = (int)(((a ^ b) & (a ^ r)) >> 63);
}
static inline void lift27_set_nzcv_add32(uint32_t a, uint32_t b, uint32_t r, int *N, int *Z, int *C, int *V) {
    *N = (int)(r >> 31);
    *Z = (r == 0);
    *C = (r < a);
    *V = (int)((~(a ^ b) & (a ^ r)) >> 31);
}
static inline void lift27_set_nzcv_sub32(uint32_t a, uint32_t b, uint32_t r, int *N, int *Z, int *C, int *V) {
    *N = (int)(r >> 31);
    *Z = (r == 0);
    *C = (a >= b);
    *V = (int)(((a ^ b) & (a ^ r)) >> 31);
}
static inline void lift27_set_nzcv_log64(uint64_t r, int *N, int *Z, int *C, int *V) {
    *N = (int)(r >> 63); *Z = (r == 0); *C = 0; *V = 0;
}
static inline void lift27_set_nzcv_log32(uint32_t r, int *N, int *Z, int *C, int *V) {
    *N = (int)(r >> 31); *Z = (r == 0); *C = 0; *V = 0;
}

// IEEE-754 fcmp: unordered N=0 Z=0 C=1 V=1, equal 0110, less 1000, greater 0010
#define FCMP(a, b) do { double a_ = (a), b_ = (b); \
    if (a_ != a_ || b_ != b_) { N = 0; Z = 0; C = 1; V = 1; } \
    else if (a_ == b_)        { N = 0; Z = 1; C = 1; V = 0; } \
    else if (a_ < b_)         { N = 1; Z = 0; C = 0; V = 0; } \
    else                      { N = 0; Z = 0; C = 1; V = 0; } } while (0)

static inline double lift27_fmax(double a, double b) { return (a != a || b != b) ? NAN : (a > b ? a : b); }
static inline double lift27_fmin(double a, double b) { return (a != a || b != b) ? NAN : (a < b ? a : b); }
static inline double lift27_fmaxnm(double a, double b) { return (a != a) ? b : ((b != b) ? a : (a > b ? a : b)); }
static inline double lift27_fminnm(double a, double b) { return (a != a) ? b : ((b != b) ? a : (a < b ? a : b)); }
#define FMAX_(a, b)   lift27_fmax((a), (b))
#define FMIN_(a, b)   lift27_fmin((a), (b))
#define FMAXNM_(a, b) lift27_fmaxnm((a), (b))
#define FMINNM_(a, b) lift27_fminnm((a), (b))
#define FMA_(a, b, c) fma((a), (b), (c))

static inline uint64_t lift27_cvts64(double d) {
    if (d != d) return 0;
    if (d >= 9223372036854775808.0) return 0x7fffffffffffffffULL;
    if (d <= -9223372036854775808.0) return 0x8000000000000000ULL;
    return (uint64_t)(int64_t)d;
}
static inline uint64_t lift27_cvts32(double d) {
    if (d != d) return 0;
    if (d >= 2147483648.0) return 0x7fffffffU;
    if (d <= -2147483649.0) return 0x80000000U;
    return (uint32_t)(int32_t)d;
}
static inline uint64_t lift27_cvtu64(double d) {
    if (d != d || d <= 0.0) return 0;
    if (d >= 18446744073709551616.0) return ~0ULL;
    return (uint64_t)d;
}
static inline uint64_t lift27_sdiv64(uint64_t a, uint64_t b) {
    int64_t x = (int64_t)a, y = (int64_t)b;
    if (y == 0) return 0;
    if (x == INT64_MIN && y == -1) return (uint64_t)x;
    return (uint64_t)(x / y);
}
static inline uint32_t lift27_sdiv32(uint64_t a, uint64_t b) {
    int32_t x = (int32_t)a, y = (int32_t)b;
    if (y == 0) return 0;
    if (x == INT32_MIN && y == -1) return (uint32_t)x;
    return (uint32_t)(x / y);
}
static inline uint64_t lift27_ror64(uint64_t v, unsigned s) { s &= 63; return s ? ((v >> s) | (v << (64 - s))) : v; }
static inline uint32_t lift27_ror32(uint32_t v, unsigned s) { s &= 31; return s ? ((v >> s) | (v << (32 - s))) : v; }
static inline uint64_t lift27_rbit64(uint64_t v) {
    v = ((v >> 1) & 0x5555555555555555ULL) | ((v & 0x5555555555555555ULL) << 1);
    v = ((v >> 2) & 0x3333333333333333ULL) | ((v & 0x3333333333333333ULL) << 2);
    v = ((v >> 4) & 0x0f0f0f0f0f0f0f0fULL) | ((v & 0x0f0f0f0f0f0f0f0fULL) << 4);
    return __builtin_bswap64(v);
}

#define CVTS64(d) lift27_cvts64(d)
#define CVTS32(d) lift27_cvts32(d)
#define CVTU64(d) lift27_cvtu64(d)
#define SDIV64(a, b) lift27_sdiv64((a), (b))
#define SDIV32(a, b) lift27_sdiv32((a), (b))
#define UDIV64(a, b) ((b) ? ((a) / (b)) : 0ULL)
#define UDIV32(a, b) (((uint32_t)(b)) ? ((uint32_t)(a) / (uint32_t)(b)) : 0U)

// ARM64e Pointer Authentication (identity off arm64e / in host test harness)
#ifndef LIFT27_TEST_HOOKS
#define LIFT27_BSS static
#define LIFT27_CSTR(s) (s)
#define LIFT27_DESC(p, sig, size) (p)
#if defined(__arm64e__) && defined(__has_feature) && __has_feature(ptrauth_intrinsics)
#include <ptrauth.h>
#define LIFT27_PAC(key, p, m) ((uint64_t)__builtin_ptrauth_sign_unauthenticated((void *)(uintptr_t)(p), (key), (uint64_t)(m)))
#define LIFT27_AUT(key, p, m) ((uint64_t)__builtin_ptrauth_auth((void *)(uintptr_t)(p), (key), (uint64_t)(m)))
#define LIFT27_STRIP(p) ((uint64_t)__builtin_ptrauth_strip((void *)(uintptr_t)(p), 0))
#define LIFT27_FNADDR(fn) ((uint64_t)__builtin_ptrauth_strip((void *)(fn), 0))
#define LIFT27_CALLRAW(p) ((void *)(uintptr_t)(p))
#define LIFT27_CALLPTR_IA(p, m) ((void *)__builtin_ptrauth_auth_and_resign((void *)(uintptr_t)(p), 0, (uint64_t)(m), 0, 0))
#define LIFT27_CALLPTR_IB(p, m) ((void *)__builtin_ptrauth_auth_and_resign((void *)(uintptr_t)(p), 1, (uint64_t)(m), 0, 0))
#define LIFT27_CALLPTR(p, key, m) ((void *)__builtin_ptrauth_auth_and_resign((void *)(uintptr_t)(p), (key), (uint64_t)(m), 0, 0))
#else
#define LIFT27_PAC(key, p, m) ((uint64_t)(p))
#define LIFT27_AUT(key, p, m) ((uint64_t)(p))
#define LIFT27_STRIP(p) ((uint64_t)(p))
#define LIFT27_FNADDR(fn) ((uint64_t)(uintptr_t)(fn))
#define LIFT27_CALLRAW(p) ((void *)(uintptr_t)(p))
#define LIFT27_CALLPTR_IA(p, m) ((void *)(uintptr_t)(p))
#define LIFT27_CALLPTR_IB(p, m) ((void *)(uintptr_t)(p))
#define LIFT27_CALLPTR(p, key, m) ((void *)(uintptr_t)(p))
#endif
#endif // LIFT27_TEST_HOOKS

#endif // BP27_LIFTCOMMON_H
