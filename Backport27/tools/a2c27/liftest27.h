// liftest27.h - macOS host-test harness header for a2c27-generated C code.
// Routes every msgSend / C call / selector / ivar lookup through Python ctypes callbacks
// so lifted C can be diff-tested bit-for-bit against Unicorn executing the original 27.3.1 ARM64e bytes.
#ifndef BP27_LIFTEST_H
#define BP27_LIFTEST_H

#define LIFT27_TEST_HOOKS 1
#define LIFT27_BSS
#include <stdio.h>
#include <stdlib.h>
#include "liftcommon27.h"

typedef void (*lift27_cb_t)(int isMsg, const char *name, uint64_t *X, uint64_t (*VR)[2]);
typedef long (*lift27_iv_t)(const char *name);
typedef void (*lift27_ev_t)(const char *what, uint64_t a, uint64_t b);

static lift27_cb_t lift27_cb;
static lift27_iv_t lift27_iv;
static lift27_ev_t lift27_evcb;
static uint64_t lift27_sp0;
static const char *lift27_kind;

void lift27_set(lift27_cb_t cb, lift27_iv_t iv) { lift27_cb = cb; lift27_iv = iv; }
void lift27_set_ev(lift27_ev_t ev) { lift27_evcb = ev; }

#define LIFT27_ENTRY() (lift27_sp0 = X[31])
#define LIFT27_STKINIT(p) memset((p), 0, sizeof(p))
#define SEL(t, i) ((void *)(t)[i])
#define lift27_sel_registerName(s) ((void *)(s))
#define CLS(t, i) ((void *)(t)[i])
#define IVOFF(t, i) (lift27_iv ? lift27_iv((t)[i]) : 0)

static uint64_t lift27_cells[128][2];
static int lift27_ncells;
static inline void *lift27_gcell(const char *nm) {
    for (int i = 0; i < lift27_ncells; i++) {
        if (lift27_cells[i][1] == (uint64_t)(uintptr_t)nm) return &lift27_cells[i][0];
    }
    if (lift27_ncells < 128) {
        lift27_cells[lift27_ncells][0] = (uint64_t)(uintptr_t)nm;
        lift27_cells[lift27_ncells][1] = (uint64_t)(uintptr_t)nm;
        return &lift27_cells[lift27_ncells++][0];
    }
    return &lift27_cells[0][0];
}
#define GSYM(t, i) lift27_gcell((t)[i])

static char *lift27_cfs_tab[256];
static int lift27_ncfs;
static inline void *lift27_cfs(const char *s) {
    for (int i = 0; i < lift27_ncfs; i++) {
        if (strcmp(lift27_cfs_tab[i], s) == 0) return lift27_cfs_tab[i];
    }
    if (lift27_ncfs < 256) {
        lift27_cfs_tab[lift27_ncfs] = strdup(s);
        return lift27_cfs_tab[lift27_ncfs++];
    }
    return lift27_cfs_tab[0];
}
#define CFSTR_(t, i) lift27_cfs((t)[i])
#define LIFT27_CSTR(s) (s)
static const uint32_t lift27_dummy_dso[4] = { 0xfeedfacfu, 0, 0, 0 };
#define LIFT27_DSO_HANDLE ((uint64_t)(uintptr_t)lift27_dummy_dso)
#define LIFT27_DSO() ((void *)(uintptr_t)0xd50d50ULL)
#define LIFT27_EV(w, a, b) ((void)(lift27_evcb ? (lift27_evcb((w), (uint64_t)(a), (uint64_t)(b)), 0) : 0))
#define LIFT27_PAC(key, p, m) ((uint64_t)(p))
#define LIFT27_AUT(key, p, m) ((uint64_t)(p))
#define LIFT27_STRIP(p) ((uint64_t)(p))
#define LIFT27_FNADDR(fn) ((uint64_t)(uintptr_t)(fn))
#define LIFT27_CALLRAW(p) ((void *)(uintptr_t)(p))
#define LIFT27_CALLPTR_IA(p, m) ((void *)(uintptr_t)(p))
#define LIFT27_CALLPTR_IB(p, m) ((void *)(uintptr_t)(p))
#define LIFT27_CALLPTR(p, key, m) ((void *)(uintptr_t)(p))
#define LIFT27_DESC(p, sig, size) (p)

#define CALLLOCAL(fn, kind) (lift27_kind = #kind, lift27_cb ? lift27_cb(0, "L:" #fn, X, VR) : (void)0)
#define CALLPTR(fn, kind)   (lift27_kind = #kind, lift27_cb ? lift27_cb(0, "indirect", X, VR) : (void)0)
#define CALLMSG(kind)       (lift27_kind = #kind, lift27_cb ? lift27_cb(1, (const char *)(uintptr_t)X[1], X, VR) : (void)0)
#define CALLSUPER(kind)     (lift27_kind = #kind, lift27_cb ? lift27_cb(2, (const char *)(uintptr_t)X[1], X, VR) : (void)0)
#define CALLFN(t, i, kind)  (lift27_kind = #kind, lift27_cb ? lift27_cb(0, (t)[i], X, VR) : (void)0)
#define LIFT27_PREFLIGHT(f, c, i) ((const char *)0)

#define RT_RETAIN(p) (LIFT27_EV("retain", (p), 0), (p))
#define RT_RELEASE(p) LIFT27_EV("release", (p), 0)
#define RT_CLAIM(p) (LIFT27_EV("claim", (p), 0), (p))
#define RT_UNSAFECLAIM(p) (LIFT27_EV("unsafeclaim", (p), 0), (p))
#define RT_AUTORELEASE(p) (LIFT27_EV("autorelease", (p), 0), (p))
#define RT_RETAINAUTORELEASE(p) (LIFT27_EV("retainAutorelease", (p), 0), (p))
#define RT_AUTORELEASERV(p) (LIFT27_EV("autoreleaseRV", (p), 0), (p))
#define RT_RETAINAUTORELEASERV(p) (LIFT27_EV("retainAutoreleaseRV", (p), 0), (p))
#define RT_STORESTRONG(a, b) do { LIFT27_EV("storeStrong", (a), (b)); *(void **)(a) = (b); } while (0)
#define RT_ENUMMUT(p) (lift27_cb ? lift27_cb(0, "objc_enumerationMutation", X, VR) : (void)0)
#define STACKFAIL()   (lift27_cb ? lift27_cb(0, "___stack_chk_fail", X, VR) : (void)0)

#endif // BP27_LIFTEST_H
