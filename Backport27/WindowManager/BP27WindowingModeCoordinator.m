// BP27WindowingModeCoordinator.m - Canonical state machine for iPadOS 27.3.1 windowing modes.

#import "WindowManager/BP27WindowingModeCoordinator.h"

NSString *const kBP27KeyChamoisWindowingEnabled = @"SBChamoisWindowingEnabled";
NSString *const kBP27KeyMedusaMultitaskingEnabled = @"SBMedusaMultitaskingEnabled";
NSString *const kBP27KeyChamoisHideStrips = @"SBChamoisHideStrips";
NSString *const kBP27KeyChamoisHideDock = @"SBChamoisHideDock";
NSString *const kBP27KeyChamoisHideStripsExternal = @"SBChamoisHideStripsExternal";
NSString *const kBP27KeyChamoisHideDockExternal = @"SBChamoisHideDockExternal";
NSString *const kBP27KeyDoubleTapTopToZoom = @"SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled";
NSString *const kBP27KeyRestorePreviousWindows = @"SBFlexibleWindowingManualStageCreationShouldRestorePreviousOpenWindows";
NSString *const kBP27KeyAutoStageExternal = @"SBFlexibleWindowingAutomaticStageCreationEnabledExternal";
NSString *const kBP27KeySyncExternalMirroring = @"SBShouldToggleExternalDisplayMirroringWhenWindowManagementStyleUpdates";
NSString *const kBP27KeyPreviousNonStageMode = @"BP27PreviousNonStageWindowingMode";

@interface BP27WindowingModeCoordinator ()
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, readwrite) BP27WindowingMode currentMode;
@property (nonatomic, readwrite) BP27WindowingMode previousNonStageMode;
@property (nonatomic, readwrite, getter=isApplyingTransition) BOOL applyingTransition;
@end

@implementation BP27WindowingModeCoordinator

+ (BP27ModeResolution)resolutionForMode:(BP27WindowingMode)mode {
    BP27ModeResolution r = {0};
    r.mode = mode;
    switch (mode) {
        case BP27WindowingModeStageManager:
            r.medusaMultitaskingEnabled = YES;
            r.chamoisWindowingEnabled = YES;
            r.allowsClassicSplitView = NO;
            r.usesFlexibleWindowing = YES;
            break;
        case BP27WindowingModeWindowed:
            r.medusaMultitaskingEnabled = YES;
            r.chamoisWindowingEnabled = NO;
            r.allowsClassicSplitView = NO;
            r.usesFlexibleWindowing = YES;
            break;
        case BP27WindowingModeOff:
        default:
            r.mode = BP27WindowingModeOff;
            r.medusaMultitaskingEnabled = NO;
            r.chamoisWindowingEnabled = NO;
            r.allowsClassicSplitView = NO;
            r.usesFlexibleWindowing = NO;
            break;
    }
    return r;
}

+ (BP27ModeResolution)resolveFromMedusa:(BOOL)medusa chamois:(BOOL)chamois {
    // Contradictory state: chamois=YES while medusa=NO cannot occur on 27.3.1.
    // Canonicalize to StageManager so user's explicit Stage Manager toggle wins.
    if (chamois && !medusa) {
        BP27ModeResolution r = [self resolutionForMode:BP27WindowingModeStageManager];
        r.conflictRepaired = YES;
        return r;
    }
    if (chamois) {
        return [self resolutionForMode:BP27WindowingModeStageManager];
    }
    if (medusa) {
        return [self resolutionForMode:BP27WindowingModeWindowed];
    }
    return [self resolutionForMode:BP27WindowingModeOff];
}

+ (BP27ModeResolution)evaluateTransitionFrom:(BP27WindowingMode)fromMode
                                          to:(BP27WindowingMode)toMode
                    externalDisplayConnected:(BOOL)extConnected
                           syncMirroringPref:(BOOL)syncMirroring {
    BP27ModeResolution r = [self resolutionForMode:toMode];
    BOOL wasMultiWindow = (fromMode != BP27WindowingModeOff);
    BOOL isMultiWindow = (toMode != BP27WindowingModeOff);
    if (extConnected && syncMirroring && (wasMultiWindow != isMultiWindow)) {
        r.hasMirroringRecommendation = YES;
        // Leaving windowed/stage mode -> recommend mirroring; entering -> recommend extended display.
        r.recommendedMirroringEnabled = !isMultiWindow;
    }
    return r;
}

+ (NSString *)displayNameForMode:(BP27WindowingMode)mode {
    switch (mode) {
        case BP27WindowingModeStageManager: return @"Stage Manager";
        case BP27WindowingModeWindowed:     return @"Windowed Apps";
        case BP27WindowingModeOff:
        default:                            return @"Off";
    }
}

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults {
    self = [super init];
    if (self) {
        _defaults = defaults;
        _previousNonStageMode = BP27WindowingModeOff;
        [self syncAndRepairConflicts];
    }
    return self;
}

- (BOOL)_boolForKey:(NSString *)key defaultValue:(BOOL)dflt {
    id obj = [_defaults objectForKey:key];
    return obj ? [obj boolValue] : dflt;
}

- (BP27ModeResolution)syncAndRepairConflicts {
    BOOL medusa = [self _boolForKey:kBP27KeyMedusaMultitaskingEnabled defaultValue:NO];
    BOOL chamois = [self _boolForKey:kBP27KeyChamoisWindowingEnabled defaultValue:NO];
    BP27ModeResolution res = [[self class] resolveFromMedusa:medusa chamois:chamois];

    id prevObj = [_defaults objectForKey:kBP27KeyPreviousNonStageMode];
    if (prevObj) {
        NSInteger pv = [prevObj integerValue];
        _previousNonStageMode = (pv == BP27WindowingModeWindowed) ? BP27WindowingModeWindowed : BP27WindowingModeOff;
    } else if (res.mode == BP27WindowingModeWindowed) {
        _previousNonStageMode = BP27WindowingModeWindowed;
    }

    if (res.conflictRepaired && !_applyingTransition) {
        _applyingTransition = YES;
        [_defaults setBool:res.medusaMultitaskingEnabled forKey:kBP27KeyMedusaMultitaskingEnabled];
        [_defaults setBool:res.chamoisWindowingEnabled forKey:kBP27KeyChamoisWindowingEnabled];
        _applyingTransition = NO;
    }
    _currentMode = res.mode;
    return res;
}

- (BP27ModeResolution)applyMode:(BP27WindowingMode)mode
       externalDisplayConnected:(BOOL)extConnected
                       didApply:(BOOL *)outDidApply {
    if (_applyingTransition) {
        if (outDidApply) *outDidApply = NO;
        return [[self class] resolutionForMode:_currentMode];
    }

    BOOL syncMirror = [self _boolForKey:kBP27KeySyncExternalMirroring defaultValue:YES];
    BP27WindowingMode fromMode = _currentMode;
    BP27ModeResolution res = [[self class] evaluateTransitionFrom:fromMode
                                                               to:mode
                                         externalDisplayConnected:extConnected
                                                syncMirroringPref:syncMirror];

    _applyingTransition = YES;
    if (mode != BP27WindowingModeStageManager) {
        _previousNonStageMode = mode;
        [_defaults setInteger:mode forKey:kBP27KeyPreviousNonStageMode];
    } else if (fromMode != BP27WindowingModeStageManager) {
        _previousNonStageMode = fromMode;
        [_defaults setInteger:fromMode forKey:kBP27KeyPreviousNonStageMode];
    }
    [_defaults setBool:res.medusaMultitaskingEnabled forKey:kBP27KeyMedusaMultitaskingEnabled];
    [_defaults setBool:res.chamoisWindowingEnabled forKey:kBP27KeyChamoisWindowingEnabled];
    _currentMode = res.mode;
    _applyingTransition = NO;

    if (outDidApply) *outDidApply = YES;
    return res;
}

- (BP27ModeResolution)toggleStageManagerEnabled:(BOOL)enabled
                       externalDisplayConnected:(BOOL)extConnected
                                       didApply:(BOOL *)outDidApply {
    BP27WindowingMode target = enabled ? BP27WindowingModeStageManager : _previousNonStageMode;
    return [self applyMode:target externalDisplayConnected:extConnected didApply:outDidApply];
}

@end
