// BP27WindowingModeCoordinator.h - Single canonical state machine resolving conflicts between
// Full Screen Apps (Off), Windowed Apps, Stage Manager, classic Split View / Slide Over, and
// Extended Display mirroring sync, using exact iPadOS 27.3.1 (24C101) SBAppSwitcherDefaults keys.
//
// Pure Foundation: compiles on both iOS (Backport27Core) and macOS host tests.

#ifndef BP27_WINDOWING_MODE_COORDINATOR_H
#define BP27_WINDOWING_MODE_COORDINATOR_H

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, BP27WindowingMode) {
    BP27WindowingModeOff = 0,           // Full Screen Apps (medusa=NO,  chamois=NO)
    BP27WindowingModeWindowed = 1,      // Windowed Apps    (medusa=YES, chamois=NO)
    BP27WindowingModeStageManager = 2,  // Stage Manager    (medusa=YES, chamois=YES)
};

typedef struct {
    BOOL medusaMultitaskingEnabled;
    BOOL chamoisWindowingEnabled;
    BOOL allowsClassicSplitView;
    BOOL usesFlexibleWindowing;
    BOOL conflictRepaired;
    BOOL hasMirroringRecommendation;
    BOOL recommendedMirroringEnabled;
    BP27WindowingMode mode;
} BP27ModeResolution;

// Exact com.apple.springboard keys extracted from iPadOS 27.3.1 SBAppSwitcherDefaults (0x1bc98d440).
extern NSString *const kBP27KeyChamoisWindowingEnabled;
extern NSString *const kBP27KeyMedusaMultitaskingEnabled;
extern NSString *const kBP27KeyChamoisHideStrips;
extern NSString *const kBP27KeyChamoisHideDock;
extern NSString *const kBP27KeyChamoisHideStripsExternal;
extern NSString *const kBP27KeyChamoisHideDockExternal;
extern NSString *const kBP27KeyDoubleTapTopToZoom;
extern NSString *const kBP27KeyRestorePreviousWindows;
extern NSString *const kBP27KeyAutoStageExternal;
extern NSString *const kBP27KeySyncExternalMirroring;
extern NSString *const kBP27KeyPreviousNonStageMode;

@interface BP27WindowingModeCoordinator : NSObject

@property (nonatomic, readonly) BP27WindowingMode currentMode;
@property (nonatomic, readonly) BP27WindowingMode previousNonStageMode;
@property (nonatomic, readonly, getter=isApplyingTransition) BOOL applyingTransition;

// Pure stateless helpers (unit-testable without defaults side effects).
+ (BP27ModeResolution)resolveFromMedusa:(BOOL)medusa chamois:(BOOL)chamois;
+ (BP27ModeResolution)resolutionForMode:(BP27WindowingMode)mode;
+ (BP27ModeResolution)evaluateTransitionFrom:(BP27WindowingMode)fromMode
                                          to:(BP27WindowingMode)toMode
                    externalDisplayConnected:(BOOL)extConnected
                           syncMirroringPref:(BOOL)syncMirroring;
+ (NSString *)displayNameForMode:(BP27WindowingMode)mode;

// Stateful coordinator bound to any NSUserDefaults (pass suite/temp defaults in host tests).
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;
- (BP27ModeResolution)syncAndRepairConflicts;
- (BP27ModeResolution)applyMode:(BP27WindowingMode)mode
       externalDisplayConnected:(BOOL)extConnected
                       didApply:(nullable BOOL *)outDidApply;
- (BP27ModeResolution)toggleStageManagerEnabled:(BOOL)enabled
                       externalDisplayConnected:(BOOL)extConnected
                                       didApply:(nullable BOOL *)outDidApply;

@end

NS_ASSUME_NONNULL_END

#endif // BP27_WINDOWING_MODE_COORDINATOR_H
