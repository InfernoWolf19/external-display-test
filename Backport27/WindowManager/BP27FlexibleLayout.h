// BP27FlexibleLayout.h - Faithful Objective-C port of iPadOS 27.3.1 SBFlexibleWindowingAutoLayout*
// (SBFlexibleWindowingAutoLayoutItem, Group, Space, Controller, SBWindowingStrip).
// Pure Foundation + CoreGraphics: compiles on both iOS (Backport27Core) and macOS host tests.
// See specs/SLICE4-WINDOWMANAGER.md.

#ifndef BP27_FLEXIBLE_LAYOUT_H
#define BP27_FLEXIBLE_LAYOUT_H

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

// Display rect corner bitmask (matches UIRectCorner / 27.3.1 ownedDisplayRectCorners).
typedef NS_OPTIONS(NSUInteger, BP27RectCorner) {
    BP27RectCornerTopLeft     = 1UL << 0,
    BP27RectCornerTopRight    = 1UL << 1,
    BP27RectCornerBottomLeft  = 1UL << 2,
    BP27RectCornerBottomRight = 1UL << 3,
    BP27RectCornerAllCorners  = BP27RectCornerTopLeft | BP27RectCornerTopRight | BP27RectCornerBottomLeft | BP27RectCornerBottomRight,
};

// Snapped edge bitmask (27.3.1 snappedEdgesMask).
typedef NS_OPTIONS(NSInteger, BP27SnappedEdge) {
    BP27SnappedEdgeNone   = 0,
    BP27SnappedEdgeLeft   = 1 << 0,
    BP27SnappedEdgeRight  = 1 << 1,
    BP27SnappedEdgeTop    = 1 << 2,
    BP27SnappedEdgeBottom = 1 << 3,
};

// Auto-layout execution options.
typedef NS_OPTIONS(NSUInteger, BP27AutoLayoutOptions) {
    BP27AutoLayoutOptionNone            = 0,
    BP27AutoLayoutOptionUpdateExpose    = 1UL << 0,
    BP27AutoLayoutOptionAllowPairing    = 1UL << 1,
    BP27AutoLayoutOptionCompactFrames   = 1UL << 2,
};

// Tiling zones for Slice 5 traffic-light / edge-snap UX.
typedef NS_ENUM(NSInteger, BP27TilingZone) {
    BP27TilingZoneNone = 0,
    BP27TilingZoneFullScreen,
    BP27TilingZoneLeftHalf,
    BP27TilingZoneRightHalf,
    BP27TilingZoneTopHalf,
    BP27TilingZoneBottomHalf,
    BP27TilingZoneLeftThird,
    BP27TilingZoneCenterThird,
    BP27TilingZoneRightThird,
    BP27TilingZoneTopLeftQuarter,
    BP27TilingZoneTopRightQuarter,
    BP27TilingZoneBottomLeftQuarter,
    BP27TilingZoneBottomRightQuarter,
};

@interface BP27WindowingConfig : NSObject <NSCopying>
@property (nonatomic) CGRect containerBounds;
@property (nonatomic) double screenScale;
@property (nonatomic) double statusBarHeight;
@property (nonatomic) double dockHeightWithPadding;
@property (nonatomic) double slideOverBorderWidth;
@property (nonatomic) double stripWidth;
@property (nonatomic) double screenEdgePadding;
@property (nonatomic) double interItemSpacing;
@property (nonatomic) double minimumWindowWidth;
@property (nonatomic) double minimumWindowHeight;
@property (nonatomic) double minimumWindowWidthDuringPairResize;
@property (nonatomic) double switcherCornerRadius;
@property (nonatomic) double edgePadding;
@property (nonatomic) double fullScreenSnapPadding;
@property (nonatomic) double interItemPadding;
@property (nonatomic) double multiAppCenterPadding;
@property (nonatomic) double singleAppCenterPadding;
@property (nonatomic) double pileCompactingFactor;
@property (nonatomic) double paddingAboveDockToDisallowDropBoundsHeightPercentage;
@property (nonatomic) double snapDistance;
@property (nonatomic) double cornerSnapTolerance;
@property (nonatomic) double stripRevealClearance;
@property (nonatomic) double dockRevealClearance;
@property (nonatomic) double exposePadding;
@property (nonatomic) BOOL preferStripVisible;
@property (nonatomic) BOOL preferDockVisible;
@property (nonatomic) BOOL isRightToLeft;

+ (instancetype)defaultConfigForContainerBounds:(CGRect)bounds screenScale:(double)scale;
@end

@interface BP27AutoLayoutItem : NSObject <NSCopying>
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic) CGSize size;
@property (nonatomic) CGPoint position; // center point in container coordinates (matches 27.3.1)
@property (nonatomic) CGPoint compactedPosition;
@property (nonatomic) CGPoint exposePosition;
@property (nonatomic) double exposeScale;
@property (nonatomic) BOOL positionIsSystemManaged;
@property (nonatomic, getter=isOverlapped) BOOL overlapped;
@property (nonatomic, getter=isFullyOccluded) BOOL fullyOccluded;
@property (nonatomic) BP27RectCorner ownedDisplayRectCorners;
@property (nonatomic) BP27RectCorner intersectedDisplayRectCorners;
@property (nonatomic, getter=isInSlideOver) BOOL inSlideOver;
@property (nonatomic) NSInteger sceneRelevancyHint;

- (instancetype)initWithIdentifier:(NSString *)identifier size:(CGSize)size position:(CGPoint)position;
- (CGRect)frame;
- (void)setFrame:(CGRect)frame;
@end

@interface BP27AutoLayoutGroup : NSObject <NSCopying>
@property (nonatomic, readonly, copy) NSArray<BP27AutoLayoutItem *> *itemsInGroup;
@property (nonatomic, readonly) CGPoint resizeGrabberPosition;
@property (nonatomic, readonly) double intersectionHeight;

- (instancetype)initWithItems:(NSArray<BP27AutoLayoutItem *> *)items
        resizeGrabberPosition:(CGPoint)grabberPosition
           intersectionHeight:(double)intersectionHeight;
@end

@interface BP27AutoLayoutSpace : NSObject <NSCopying>
@property (nonatomic, copy) NSArray<BP27AutoLayoutItem *> *autoLayoutItems;
@property (nonatomic, strong, nullable) BP27WindowingConfig *configuration;
@property (nonatomic) CGRect boundingBox;
@property (nonatomic) CGRect stageArea;
@property (nonatomic) CGRect compactedBoundingBox;
@property (nonatomic) CGRect exposeBoundingBox;
@property (nonatomic, getter=isStripVisible) BOOL stripVisible;
@property (nonatomic, getter=isDockVisible) BOOL dockVisible;
@property (nonatomic, copy) NSSet<BP27AutoLayoutGroup *> *groups;
@property (nonatomic, strong, nullable) BP27AutoLayoutGroup *stageSpanningSplit;
@property (nonatomic) BP27RectCorner ownedDisplayRectCorners;
@property (nonatomic) double occupiedAreaPercentage;

- (instancetype)initWithItems:(NSArray<BP27AutoLayoutItem *> *)items;
- (nullable BP27AutoLayoutItem *)itemWithIdentifier:(NSString *)identifier;
@end

@interface BP27WindowingStrip : NSObject <NSCopying>
@property (nonatomic, readonly, copy) NSArray<NSString *> *identifiersInStrip;
+ (instancetype)emptyStrip;
- (instancetype)initWithIdentifiers:(NSArray<NSString *> *)identifiers;
- (BOOL)containsIdentifier:(NSString *)identifier;
@end

@interface BP27FlexibleWindowingAutoLayoutController : NSObject

// Full 27.3.1 auto-layout pass (returns a new laid-out space without mutating input).
- (BP27AutoLayoutSpace *)spaceByPerformingFlexibleAutoLayoutWithSpace:(BP27AutoLayoutSpace *)space
                                                        configuration:(BP27WindowingConfig *)config
                                                              options:(BP27AutoLayoutOptions)options
                                         itemsNeedingPositionSnapping:(nullable NSSet<NSString *> *)positionSnapIDs
                                             itemsNeedingSizeSnapping:(nullable NSSet<NSString *> *)sizeSnapIDs;

// Exposed 27.3.1 helpers (directly testable on macOS host).
- (CGRect)boundingBoxForSpace:(BP27AutoLayoutSpace *)space configuration:(BP27WindowingConfig *)config;
- (BOOL)isStripVisibleForBoundingBox:(CGRect)box configuration:(BP27WindowingConfig *)config effectiveStripWidth:(double)stripWidth slideOverItem:(nullable BP27AutoLayoutItem *)slideOver;
- (BOOL)isDockVisibleForBoundingBox:(CGRect)box configuration:(BP27WindowingConfig *)config slideOverItem:(nullable BP27AutoLayoutItem *)slideOver;
- (CGRect)stageAreaForBoundingBox:(CGRect)box configuration:(BP27WindowingConfig *)config effectiveStripWidth:(double)stripWidth slideOverItem:(nullable BP27AutoLayoutItem *)slideOver;
- (CGRect)frameForTilingZone:(BP27TilingZone)zone inStageArea:(CGRect)stageArea configuration:(BP27WindowingConfig *)config;

@end

#ifdef __cplusplus
extern "C" {
#endif
void BP27_RegisterWindowManagerSlice(void);
#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END

#endif // BP27_FLEXIBLE_LAYOUT_H
