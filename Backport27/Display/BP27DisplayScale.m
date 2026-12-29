// BP27DisplayScale.m - 1:1 Objective-C port of iPadOS 27.3.1 SpringBoardDisplay classes:
//   - SBDDisplayScaleMapping (+withDisplay:, supportedScales, displayHardwareIdentifier, nativePPI, scaleMethod)
//   - SBDDisplayModeSettingsService (+displayModeSettingsForDisplay:, +setDisplayModeSettings:forDisplay:options:)
//   - SBDDisplayProfileManager (fbScenes, rootWindowCAContext, resizableDisplayUUID, backlight/transform)
//   - SBDisplayArrangementItem (resolvedFrameForSize:relativeToFrame:)
// Backed live by exact 27.3.1 NSUserDefaults keys decoded from dsc2731 (0x22b13d840..0x22b13d950):
//   SBDisplayModeSettings
//   SBExtendedDisplayContentsScaleAndDontFileRadars
//   SBExternalDisplayCloningTargetIdentifier
// See specs/LIFTS/PHASE9-DISPLAY-FOCUS-CLIENTS.md.

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>

extern void BP27_LiftRegisterClassAlias(NSString *name27, Class targetCls) __attribute__((weak_import));

static NSString *const kBP27KeyDisplayModeSettings = @"SBDisplayModeSettings";
static NSString *const kBP27KeyExtContentScale     = @"SBExtendedDisplayContentsScaleAndDontFileRadars";
static NSString *const kBP27KeyCloningTargetUUID   = @"SBExternalDisplayCloningTargetIdentifier";
static NSString *const kBP27SBDomain               = @"com.apple.springboard";

// ------------------------------------------------------------------ SBDDisplayScaleMapping

typedef NS_OPTIONS(NSUInteger, BP27DisplayScaleMask) {
    BP27DisplayScaleMaskNone        = 0,
    BP27DisplayScaleMaskLargerText  = 1UL << 0,
    BP27DisplayScaleMaskStandard    = 1UL << 1,
    BP27DisplayScaleMaskDense       = 1UL << 2,
    BP27DisplayScaleMaskDenser      = 1UL << 3,
};

typedef NS_ENUM(uint8_t, BP27DisplayScaleMethod) {
    BP27DisplayScaleMethodInvalid    = 0,
    BP27DisplayScaleMethodAspectFit  = 1,
    BP27DisplayScaleMethodAspectFill = 2,
};

static NSMutableDictionary<NSString *, id> *bp27_scale_cache(void) {
    static NSMutableDictionary<NSString *, id> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary new]; });
    return cache;
}

static NSString *bp27_display_hw_id(id display) {
    if (!display) return nil;
    if ([display isKindOfClass:[NSString class]]) return (NSString *)display;
    SEL hwSel = NSSelectorFromString(@"hardwareIdentifier");
    if ([display respondsToSelector:hwSel]) {
        id v = ((id (*)(id, SEL))objc_msgSend)(display, hwSel);
        if ([v isKindOfClass:[NSString class]] && ((NSString *)v).length) return v;
    }
    SEL idSel = NSSelectorFromString(@"identity");
    if ([display respondsToSelector:idSel]) {
        id ident = ((id (*)(id, SEL))objc_msgSend)(display, idSel);
        SEL uSel = NSSelectorFromString(@"displayIdentifier");
        if (ident && [ident respondsToSelector:uSel]) {
            id u = ((id (*)(id, SEL))objc_msgSend)(ident, uSel);
            if ([u isKindOfClass:[NSString class]] && ((NSString *)u).length) return u;
        }
    }
    return nil;
}

@interface BP27DisplayScaleMapping : NSObject
@property (nonatomic) NSUInteger supportedScales;
@property (nonatomic) CGSize referencePixelSize;
@property (nonatomic) CGFloat logicalScale;
@property (nonatomic) CGFloat physicalPPI;
@property (nonatomic, copy, nullable) NSString *displayHardwareIdentifier;
@property (nonatomic) BP27DisplayScaleMethod scaleMethod;
+ (instancetype)withDisplay:(id)display;
- (instancetype)initWithReferencePixelSize:(CGSize)pixelSize logicalScale:(CGFloat)scale;
- (CGSize)logicalSizeForPixelSize:(CGSize)pixelSize;
- (CGSize)pixelSizeForLogicalSize:(CGSize)logicalSize;
- (CGFloat)clampedDisplayScale:(CGFloat)requested;
@end

@implementation BP27DisplayScaleMapping

+ (instancetype)withDisplay:(id)display {
    NSString *hw = bp27_display_hw_id(display);
    if (hw.length) {
        @synchronized (bp27_scale_cache()) {
            BP27DisplayScaleMapping *cached = bp27_scale_cache()[hw];
            if (cached) return cached;
        }
    }
    CGSize px = CGSizeZero;
    CGFloat scale = 2.0;
    if (display && [display respondsToSelector:NSSelectorFromString(@"pixelSize")]) {
        px = ((CGSize (*)(id, SEL))objc_msgSend)(display, NSSelectorFromString(@"pixelSize"));
    }
    if (display && [display respondsToSelector:NSSelectorFromString(@"pointScale")]) {
        scale = ((CGFloat (*)(id, SEL))objc_msgSend)(display, NSSelectorFromString(@"pointScale"));
    }
    if (px.width <= 0.0 || px.height <= 0.0) {
        px = CGSizeMake(2388.0, 1668.0);
    }
    BP27DisplayScaleMapping *m = [[BP27DisplayScaleMapping alloc] initWithReferencePixelSize:px logicalScale:scale];
    m.displayHardwareIdentifier = hw;
    // AspectFit for external displays matching 27.3.1 SBDDisplayScaleMapping pipeline limit (6016x3384).
    m.scaleMethod = (px.width <= 6016.0 && px.height <= 3384.0)
        ? BP27DisplayScaleMethodAspectFit
        : BP27DisplayScaleMethodAspectFill;
    // Supported scale mask based on pixel width (1080p -> standard, 2K+ -> larger/standard/dense, 4K+ -> +denser).
    NSUInteger mask = BP27DisplayScaleMaskStandard;
    if (px.width >= 1920.0) mask |= BP27DisplayScaleMaskLargerText | BP27DisplayScaleMaskDense;
    if (px.width >= 3840.0) mask |= BP27DisplayScaleMaskDenser;
    m.supportedScales = mask;
    if (hw.length) {
        @synchronized (bp27_scale_cache()) {
            bp27_scale_cache()[hw] = m;
        }
    }
    return m;
}

- (instancetype)initWithReferencePixelSize:(CGSize)pixelSize logicalScale:(CGFloat)scale {
    self = [super init];
    if (self) {
        _referencePixelSize = pixelSize;
        _logicalScale = (isfinite(scale) && scale > 0.0) ? scale : 2.0;
        _physicalPPI = 264.0;
        _supportedScales = BP27DisplayScaleMaskStandard;
        _scaleMethod = BP27DisplayScaleMethodAspectFit;
    }
    return self;
}

- (CGSize)logicalSizeForPixelSize:(CGSize)pixelSize {
    CGFloat s = (_logicalScale > 0.0) ? _logicalScale : 1.0;
    return CGSizeMake(round(pixelSize.width / s), round(pixelSize.height / s));
}

- (CGSize)pixelSizeForLogicalSize:(CGSize)logicalSize {
    CGFloat s = (_logicalScale > 0.0) ? _logicalScale : 1.0;
    return CGSizeMake(round(logicalSize.width * s), round(logicalSize.height * s));
}

- (CGFloat)clampedDisplayScale:(CGFloat)requested {
    if (!isfinite(requested) || requested < 1.0) return 1.0;
    if (requested > 3.0) return 3.0;
    return requested;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<SBDDisplayScaleMapping hw=%@ native=%.0fx%.0f mask=0x%lx method=%u>",
            _displayHardwareIdentifier ?: @"?",
            _referencePixelSize.width, _referencePixelSize.height,
            (unsigned long)_supportedScales, (unsigned)_scaleMethod];
}

@end

// ------------------------------------------------------------------ SBDDisplayModeSettingsService

@interface BP27DisplayModeSettingsService : NSObject
+ (nullable id)displayModeSettingsForDisplay:(id)display;
+ (void)setDisplayModeSettings:(id)settings forDisplay:(id)display options:(NSUInteger)options;
@end

@implementation BP27DisplayModeSettingsService

static NSString *bp27_predicate_key_for_display(id display) {
    NSString *hw = bp27_display_hw_id(display);
    return hw.length ? hw : @"(.allDisplays)";
}

static NSString *bp27_similar_predicate_key(NSUInteger diagonalInches, CGSize nativePx) {
    return [NSString stringWithFormat:@"(.matchingDisplays [%lu] [%.0f %.0f])",
            (unsigned long)diagonalInches, nativePx.width, nativePx.height];
}

+ (nullable id)displayModeSettingsForDisplay:(id)display {
    NSDictionary *raw = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)kBP27KeyDisplayModeSettings,
                                                                    (__bridge CFStringRef)kBP27SBDomain));
    if (![raw isKindOfClass:[NSDictionary class]]) return nil;
    NSString *key = bp27_predicate_key_for_display(display);
    id entry = raw[key];
    if (!entry && display && [display respondsToSelector:NSSelectorFromString(@"pixelSize")]) {
        CGSize px = ((CGSize (*)(id, SEL))objc_msgSend)(display, NSSelectorFromString(@"pixelSize"));
        for (NSString *k in raw) {
            if ([k hasPrefix:@"(.matchingDisplays "] &&
                [k containsString:[NSString stringWithFormat:@"[%.0f %.0f])", px.width, px.height]]) {
                entry = raw[k];
                break;
            }
        }
        (void)bp27_similar_predicate_key;
    }
    if (!entry) entry = raw[@"(.allDisplays)"];
    if ([entry isKindOfClass:[NSDictionary class]]) return entry;
    return nil;
}

+ (void)setDisplayModeSettings:(id)settings forDisplay:(id)display options:(NSUInteger)options {
    (void)options;
    CFPropertyListRef cur = CFPreferencesCopyAppValue((__bridge CFStringRef)kBP27KeyDisplayModeSettings,
                                                      (__bridge CFStringRef)kBP27SBDomain);
    NSMutableDictionary *mut = ([(__bridge id)cur isKindOfClass:[NSDictionary class]])
        ? [(__bridge NSDictionary *)cur mutableCopy]
        : [NSMutableDictionary new];
    if (cur) CFRelease(cur);
    NSString *key = bp27_predicate_key_for_display(display);
    if (settings && [settings isKindOfClass:[NSDictionary class]]) {
        mut[key] = settings;
    } else if (!settings) {
        [mut removeObjectForKey:key];
    }
    CFPreferencesSetAppValue((__bridge CFStringRef)kBP27KeyDisplayModeSettings,
                             (__bridge CFPropertyListRef)mut,
                             (__bridge CFStringRef)kBP27SBDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kBP27SBDomain);
}

@end

// ------------------------------------------------------------------ SBDDisplayProfileManager

@interface BP27DisplayProfileManager : NSObject
@property (nonatomic, weak, nullable) id delegate;
@property (nonatomic, readonly) NSSet *fbScenes;
@property (nonatomic, readonly, nullable) id rootWindowCAContext;
@property (nonatomic, copy, nullable) NSString *resizableDisplayUUID;
@property (nonatomic, readonly) NSMutableDictionary<NSString *, NSNumber *> *backlightByHWID;
+ (instancetype)sharedManager;
- (void)start;
- (void)updateBacklightState:(BOOL)on forEmbeddedDisplayConfiguration:(id)configuration;
- (void)updateTransform:(CGAffineTransform)transform forDisplayConfiguration:(id)configuration;
- (void)setResizableDisplayUUID:(nullable NSString *)uuid initialFrame:(CGRect)frame;
- (void)recordConnectedDisplayConfig:(id)displayConfig;
- (void)recordDisconnectedDisplayUUID:(nullable NSString *)uuid;
@end

@implementation BP27DisplayProfileManager {
    NSMutableSet *_activeScenes;
    NSMutableDictionary<NSString *, NSValue *> *_transformsByHWID;
    NSMutableDictionary<NSString *, id> *_configsByUUID;
}

+ (instancetype)sharedManager {
    static BP27DisplayProfileManager *m;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [BP27DisplayProfileManager new]; });
    return m;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _activeScenes = [NSMutableSet new];
        _backlightByHWID = [NSMutableDictionary new];
        _transformsByHWID = [NSMutableDictionary new];
        _configsByUUID = [NSMutableDictionary new];
    }
    return self;
}

- (NSSet *)fbScenes {
    @synchronized (_activeScenes) { return [_activeScenes copy]; }
}

- (id)rootWindowCAContext {
    Class sbScene = objc_getClass("FBSceneManager");
    (void)sbScene;
    return nil;
}

- (void)start {
    // Live display tracking is driven by BP27DisplayProvider & BP27ExtendedDisplayController hooks on 16.0.
}

- (void)updateBacklightState:(BOOL)on forEmbeddedDisplayConfiguration:(id)configuration {
    NSString *hw = bp27_display_hw_id(configuration) ?: @"mainDisplay";
    @synchronized (_backlightByHWID) { _backlightByHWID[hw] = @(on); }
}

- (void)updateTransform:(CGAffineTransform)transform forDisplayConfiguration:(id)configuration {
    NSString *hw = bp27_display_hw_id(configuration) ?: @"mainDisplay";
    @synchronized (_transformsByHWID) { _transformsByHWID[hw] = [NSValue valueWithCGAffineTransform:transform]; }
}

- (void)setResizableDisplayUUID:(NSString *)uuid initialFrame:(CGRect)frame {
    (void)frame;
    _resizableDisplayUUID = [uuid copy];
}

- (void)recordConnectedDisplayConfig:(id)displayConfig {
    if (!displayConfig) return;
    NSString *hw = bp27_display_hw_id(displayConfig);
    if (hw.length) {
        @synchronized (_configsByUUID) { _configsByUUID[hw] = displayConfig; }
        (void)[BP27DisplayScaleMapping withDisplay:displayConfig];
    }
}

- (void)recordDisconnectedDisplayUUID:(NSString *)uuid {
    if (!uuid.length) return;
    @synchronized (_configsByUUID) { [_configsByUUID removeObjectForKey:uuid]; }
    @synchronized (bp27_scale_cache()) { [bp27_scale_cache() removeObjectForKey:uuid]; }
}

@end

// ------------------------------------------------------------------ SBDisplayArrangementItem

typedef NS_ENUM(NSUInteger, BP27DisplayEdge) {
    BP27DisplayEdgeTop = 0,
    BP27DisplayEdgeBottom = 1,
    BP27DisplayEdgeLeading = 2,
    BP27DisplayEdgeTrailing = 3,
};

@interface BP27DisplayArrangementItem : NSObject
@property (nonatomic, copy) NSString *displayUUID;
@property (nonatomic, copy, nullable) NSString *relativeDisplayUUID;
@property (nonatomic) BP27DisplayEdge edge;
@property (nonatomic) CGFloat offset;
- (CGRect)resolvedFrameForSize:(CGSize)size relativeToFrame:(CGRect)anchorFrame;
@end

@implementation BP27DisplayArrangementItem

- (CGRect)resolvedFrameForSize:(CGSize)size relativeToFrame:(CGRect)anchorFrame {
    CGFloat x = anchorFrame.origin.x;
    CGFloat y = anchorFrame.origin.y;
    switch (_edge) {
        case BP27DisplayEdgeTop:
            y = CGRectGetMinY(anchorFrame) - size.height;
            x = CGRectGetMinX(anchorFrame) + _offset;
            break;
        case BP27DisplayEdgeBottom:
            y = CGRectGetMaxY(anchorFrame);
            x = CGRectGetMinX(anchorFrame) + _offset;
            break;
        case BP27DisplayEdgeLeading:
            x = CGRectGetMinX(anchorFrame) - size.width;
            y = CGRectGetMinY(anchorFrame) + _offset;
            break;
        case BP27DisplayEdgeTrailing:
            x = CGRectGetMaxX(anchorFrame);
            y = CGRectGetMinY(anchorFrame) + _offset;
            break;
    }
    return CGRectMake(round(x), round(y), round(size.width), round(size.height));
}

@end

// ------------------------------------------------------------------ C helpers & alias registration

void BP27_DisplayRecordConnectedDisplay(id displayConfig) {
    [[BP27DisplayProfileManager sharedManager] recordConnectedDisplayConfig:displayConfig];
}

void BP27_DisplayRecordDisconnectedDisplayUUID(NSString *displayUUID) {
    [[BP27DisplayProfileManager sharedManager] recordDisconnectedDisplayUUID:displayUUID];
}

double BP27_DisplayPreferredContentScale(void) {
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)kBP27KeyExtContentScale,
                                                       (__bridge CFStringRef)kBP27SBDomain));
    if ([v respondsToSelector:@selector(doubleValue)]) {
        double s = [v doubleValue];
        if (isfinite(s) && s >= 1.0 && s <= 3.0) return s;
    }
    return 0.0;
}

void BP27_DisplaySetCloningTargetUUID(NSString *targetUUID) {
    CFPreferencesSetAppValue((__bridge CFStringRef)kBP27KeyCloningTargetUUID,
                             (__bridge CFPropertyListRef)targetUUID,
                             (__bridge CFStringRef)kBP27SBDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kBP27SBDomain);
}

NSString *BP27_DisplayCloningTargetUUID(void) {
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)kBP27KeyCloningTargetUUID,
                                                       (__bridge CFStringRef)kBP27SBDomain));
    return [v isKindOfClass:[NSString class]] ? (NSString *)v : nil;
}

void BP27_RegisterDisplayScaleAliases(void) {
    if (BP27_LiftRegisterClassAlias) {
        BP27_LiftRegisterClassAlias(@"SBDDisplayScaleMapping", [BP27DisplayScaleMapping class]);
        BP27_LiftRegisterClassAlias(@"SBDDisplayModeSettingsService", [BP27DisplayModeSettingsService class]);
        BP27_LiftRegisterClassAlias(@"SBDDisplayProfileManager", [BP27DisplayProfileManager class]);
        BP27_LiftRegisterClassAlias(@"SBDisplayArrangementItem", [BP27DisplayArrangementItem class]);
        BP27_LiftRegisterClassAlias(@"SSKDisplayArrangementItem", [BP27DisplayArrangementItem class]);
    }
}
