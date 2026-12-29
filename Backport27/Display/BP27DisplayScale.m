// BP27DisplayScale.m - Objective-C port of iPadOS 27.3.1 SBDDisplayScaleMapping &
// SBDisplayArrangementItem geometry helpers (pure CoreGraphics, 16.0+ safe).
// See specs/LIFTS/PHASE9-DISPLAY-FOCUS-CLIENTS.md.

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>

extern void BP27_LiftRegisterClassAlias(NSString *name27, Class targetCls) __attribute__((weak_import));

@interface BP27DisplayScaleMapping : NSObject
@property (nonatomic) CGSize referencePixelSize;
@property (nonatomic) CGFloat logicalScale;
@property (nonatomic) CGFloat physicalPPI;
- (instancetype)initWithReferencePixelSize:(CGSize)pixelSize logicalScale:(CGFloat)scale;
- (CGSize)logicalSizeForPixelSize:(CGSize)pixelSize;
- (CGSize)pixelSizeForLogicalSize:(CGSize)logicalSize;
- (CGFloat)clampedDisplayScale:(CGFloat)requested;
@end

@implementation BP27DisplayScaleMapping

- (instancetype)initWithReferencePixelSize:(CGSize)pixelSize logicalScale:(CGFloat)scale {
    self = [super init];
    if (self) {
        _referencePixelSize = pixelSize;
        _logicalScale = (scale > 0.0) ? scale : 2.0;
        _physicalPPI = 264.0;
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
    if (requested < 1.0) return 1.0;
    if (requested > 3.0) return 3.0;
    return requested;
}

@end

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

void BP27_RegisterDisplayScaleAliases(void) {
    if (BP27_LiftRegisterClassAlias) {
        BP27_LiftRegisterClassAlias(@"SBDDisplayScaleMapping", [BP27DisplayScaleMapping class]);
        BP27_LiftRegisterClassAlias(@"SBDisplayArrangementItem", [BP27DisplayArrangementItem class]);
    }
}
