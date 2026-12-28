// BP27Compat.h - Layer 0 shared helpers for Backport27 (iPadOS 27.3.1 -> 16.0 / 20A8372).
// Enforces the hard invariants learned from Backport162:
//   1. Single explicit BP27_InitPaths() before any kill-switch or log call (no constructor(101) races).
//   2. Cached lock-free kill switches (<jbroot>/tmp/Backport27.off.<name>); never stale across runtime toggles.
//   3. Safe runtime subclass builder: preflight() runs BEFORE objc_allocateClassPair / registration;
//      dealloc / .cxx_destruct IMPs are added BEFORE objc_registerClassPair and must take __unsafe_unretained id self.
//   4. ptrauth_strip() for PAC stripping (never magic bitmasks).
//   5. Zero SpringBoard singleton calls during constructors.

#ifndef BP27_COMPAT_H
#define BP27_COMPAT_H

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <stdbool.h>
#include <stdint.h>

#if __has_feature(ptrauth_calls)
#include <ptrauth.h>
#define BP27_STRIP_PTR(p) ((uintptr_t)ptrauth_strip((void *)(p), ptrauth_key_asia))
#else
#define BP27_STRIP_PTR(p) ((uintptr_t)(p))
#endif

#ifdef __cplusplus
extern "C" {
#endif

extern const char *const kBP27TargetBuild;  // "20A8372"

// Initializes <jbroot>/tmp paths, debug flag, and OS build check. Idempotent and safe from constructor.
void BP27_InitPaths(void);
const char *BP27_RootDir(void);
const char *BP27_TmpDir(void);
bool BP27_IsTargetBuild(void);
bool BP27_DebugEnabled(void);

// Kill switch check for "<jbroot>/tmp/Backport27.off.<name>". Returns true when enabled (off file absent).
// Also returns false if Backport27.off.all exists.
bool BP27_SwitchEnabled(const char *name);

// Logging (always appends single atomic line to <jbroot>/tmp/Backport27.log).
void BP27_Log(const char *tag, NSString *fmt, ...) NS_FORMAT_FUNCTION(2, 3);
void BP27_DebugLog(const char *tag, NSString *fmt, ...) NS_FORMAT_FUNCTION(2, 3);
void BP27_Anomaly(const char *tag, NSString *fmt, ...) NS_FORMAT_FUNCTION(2, 3);

// Safe runtime class creation spec: preflight() runs BEFORE class allocation or any registration side-effect.
typedef struct {
    const char *className;
    const char *superclassName;
    bool (*preflight)(void);
    bool (*populate)(Class cls);  // add ivars, methods, dealloc, .cxx_destruct BEFORE objc_registerClassPair
} BP27_ClassSpec;

// Returns the registered class, or Nil if preflight() returned false, superclass was missing, or populate() failed.
// Never leaves a half-registered class behind; never adds methods like .cxx_destruct after registration.
Class BP27_RegisterClassSafely(const BP27_ClassSpec *spec);

// Adds a method strictly BEFORE objc_registerClassPair. Fails loudly on null IMP/types.
bool BP27_AddMethod(Class cls, SEL sel, IMP imp, const char *types);

// Safe method replacement on an existing class (saves original IMP if outOrig != NULL).
bool BP27_ReplaceMethod(Class cls, SEL sel, IMP imp, const char *fallbackTypes, IMP *outOrig);

// Safe object-typed ivar getter/setter (checks type encoding begins with '@' before calling object_getIvar/setIvar).
id BP27_GetObjIvar(id obj, const char *name);
bool BP27_SetObjIvar(id obj, const char *name, id value);

#ifdef __cplusplus
}
#endif

#endif // BP27_COMPAT_H
