// BP27PerDisplayChrome.m - Per-display chrome class registry & aliases for iPadOS 27.3.1:
//   - SBStatusBarWindow / _SBStatusBarWindowRootViewController / SBWindowSceneStatusBarModeAssertion
//   - SBRecordingIndicatorDisplayPowerManager / SBRecordingIndicatorAboveBlankingWindow
// Safely aliases missing 27.3.1 classes to 16.0 equivalents or lightweight NSObject shims.
// See specs/LIFTS/PHASE9-DISPLAY-FOCUS-CLIENTS.md.

#import "Compat/BP27Compat.h"
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

extern void BP27_LiftRegisterClassAlias(NSString *name27, Class targetCls) __attribute__((weak_import));

@interface BP27RecordingIndicatorDisplayPowerManager : NSObject
@property (nonatomic) BOOL externalDisplayPowered;
@end
@implementation BP27RecordingIndicatorDisplayPowerManager
@end

@interface BP27WindowSceneStatusBarModeAssertion : NSObject
@property (nonatomic, copy) NSString *reason;
@property (nonatomic) NSInteger mode;
@property (nonatomic, getter=isInvalidated) BOOL invalidated;
- (void)invalidate;
@end
@implementation BP27WindowSceneStatusBarModeAssertion
- (void)invalidate { _invalidated = YES; }
@end

void BP27_RegisterPerDisplayChrome(void) {
    if (!BP27_LiftRegisterClassAlias) return;
    Class sbWin = objc_getClass("SBStatusBarWindow");
    if (sbWin) BP27_LiftRegisterClassAlias(@"SBStatusBarWindow", sbWin);
    Class sbRoot = objc_getClass("_SBStatusBarWindowRootViewController");
    if (sbRoot) BP27_LiftRegisterClassAlias(@"_SBStatusBarWindowRootViewController", sbRoot);
    BP27_LiftRegisterClassAlias(@"SBWindowSceneStatusBarModeAssertion", [BP27WindowSceneStatusBarModeAssertion class]);
    BP27_LiftRegisterClassAlias(@"SBRecordingIndicatorDisplayPowerManager", [BP27RecordingIndicatorDisplayPowerManager class]);
    Class recWin = objc_getClass("SBRecordingIndicatorWindow");
    if (recWin) BP27_LiftRegisterClassAlias(@"SBRecordingIndicatorAboveBlankingWindow", recWin);
    BP27_Log("chrome", @"registered per-display status bar & recording indicator aliases");
}
