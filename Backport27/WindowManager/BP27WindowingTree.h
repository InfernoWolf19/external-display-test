// BP27WindowingTree.h - Complete Objective-C implementation of the iPadOS 27.3.1 (24C101)
// SBFlexibleWindowing* (10) & SBWindowing* (14) runtime tree + SBSwitcherWindowingSettings defaults.
// Pure Foundation + CoreGraphics: compiles cleanly for both Backport27Core (iOS) and macOS host tests.
// See specs/LIFTS/PHASE2-WINDOWING-TREE.md.

#ifndef BP27_WINDOWING_TREE_H
#define BP27_WINDOWING_TREE_H

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "WindowManager/BP27FlexibleLayout.h"

NS_ASSUME_NONNULL_BEGIN

// ------------------------------------------------------------------ SBSwitcherWindowingSettings (27.3.1)

@interface BP27WindowingSettings : NSObject
@property (nonatomic) double switcherCornerRadius;
@property (nonatomic) double minimumWindowWidthDuringPairResize;
@property (nonatomic) double pairResizeGestureTranslationBeforeMinimization;
@property (nonatomic) double pairResizeRubberbandingRangeWhenMinimizationIsPossible;
@property (nonatomic) double liveResizeSceneUpdateTimeThreshold;
@property (nonatomic) double butterflyPairResizeMaximizationThresholdScreenWidthPercentage;
@property (nonatomic) double splitResizeAnimationResponse;
@property (nonatomic) double splitResizeTrackingDampingRatio;
@property (nonatomic) double splitResizeTrackingResponse;
@property (nonatomic) double switcherPileCompactingFactor;
@property (nonatomic) double paddingAboveDockToDisallowDropBoundsHeightPercentage;
@property (nonatomic) double edgePadding;
@property (nonatomic) double fullScreenSnapPadding;
@property (nonatomic) double interItemPadding;
@property (nonatomic) double multiAppCenterPadding;
@property (nonatomic) double singleAppCenterPadding;
@property (nonatomic) double rimShadowOpacity;
@property (nonatomic) double rimShadowRadius;
@property (nonatomic) double diffuseShadowOpacity;
@property (nonatomic) double diffuseShadowRadius;
+ (instancetype)sharedSettings;
@end

// ------------------------------------------------------------------ Layout Format Parsing & Adaptation

@interface BP27WindowingLayoutItemRequest : NSObject
@property (nonatomic, copy) NSString *bundleIdentifier;
@property (nonatomic) NSInteger layoutRole;
@property (nonatomic) BP27TilingZone tilingZone;
@property (nonatomic) CGRect normalizedFrame; // [0..1] in stage coordinates
@property (nonatomic) BOOL wantsFullScreen;
- (instancetype)initWithBundleIdentifier:(NSString *)bundleIdentifier
                              layoutRole:(NSInteger)layoutRole
                         normalizedFrame:(CGRect)normalizedFrame;
@end

@interface BP27WindowingLayoutFormatParser : NSObject
+ (nullable NSArray<BP27WindowingLayoutItemRequest *> *)createLayoutRequestForArrangement:(NSString *)arrangement
                                                               bundleIdentifiersToLaunch:(NSArray<NSString *> *)bundleIDs
                                                                                   error:(NSError **)error;
+ (nullable NSArray<BP27WindowingLayoutItemRequest *> *)createLayoutRequestForFormat:(NSString *)format
                                                           bundleIdentifiersToLaunch:(NSArray<NSString *> *)bundleIDs
                                                                               error:(NSError **)error;
@end

@interface BP27WindowingLayoutFormatAdapter : NSObject
@property (nonatomic, readonly, copy) NSArray<BP27WindowingLayoutItemRequest *> *layoutRequests;
@property (nonatomic, readonly, copy) NSDictionary<NSNumber *, NSValue *> *layoutRoleToFrame;
- (BOOL)parse:(NSString *)format
  bundleIdentifiers:(NSArray<NSString *> *)bundleIDs
    containerBounds:(CGRect)bounds
        screenScale:(double)scale
              error:(NSError **)error;
@end

// ------------------------------------------------------------------ View Model & State Model

@interface BP27WindowingItemViewModel : NSObject <NSCopying, NSMutableCopying>
@property (nonatomic, copy) NSString *displayItemIdentifier;
@property (nonatomic) CGRect frame;
@property (nonatomic) CGPoint position;
@property (nonatomic) CGSize size;
@property (nonatomic) double scale;
@property (nonatomic) double opacity;
@property (nonatomic) double cornerRadius;
@property (nonatomic) double shadowOpacity;
@property (nonatomic) double titleAndIconOpacity;
@property (nonatomic) double dimmingAlpha;
@property (nonatomic) BP27RectCorner ownedDisplayRectCorners;
@property (nonatomic, getter=isOccluded) BOOL occluded;
@property (nonatomic, getter=isOverlapped) BOOL overlapped;
@property (nonatomic, getter=isInSlideOver) BOOL inSlideOver;
@property (nonatomic) BOOL wantsPointerInteractions;
@property (nonatomic) BOOL userResizeEnabled;
@property (nonatomic) NSInteger sceneRelevancyHint;
- (instancetype)initWithIdentifier:(NSString *)identifier frame:(CGRect)frame;
@end

@interface BP27WindowingStateModel : NSObject
@property (nonatomic, strong, nullable) BP27WindowingStrip *strip;
@property (nonatomic, copy, nullable) NSArray<BP27WindowingItemViewModel *> *appsRegionModel;
@property (nonatomic, copy, nullable) NSArray<BP27WindowingItemViewModel *> *deckRegionModel;
@property (nonatomic, copy, nullable) NSArray<NSString *> *spacesBeforeAppsRegion;
@property (nonatomic, copy, nullable) NSArray<NSString *> *spacesAfterAppsRegion;
@property (nonatomic, copy, nullable) NSString *arcSwipeInitialAppLayout;
@property (nonatomic, copy, nullable) NSString *arcSwipeNextDisplayItem;
@property (nonatomic, copy, nullable) NSString *arcSwipePreviousDisplayItem;
@end

// ------------------------------------------------------------------ Modifier Infrastructure

@interface BP27WindowingModifierActivity : NSObject
@property (nonatomic, copy) NSString *activityType;
@property (nonatomic, copy, nullable) NSString *targetIdentifier;
@property (nonatomic) CGPoint location;
@property (nonatomic) CGPoint translation;
@property (nonatomic) CGPoint velocity;
@property (nonatomic) NSInteger phase; // 0=began, 1=changed, 2=ended, 3=cancelled
@property (nonatomic) BP27SnappedEdge resizeEdges;
+ (instancetype)activityWithType:(NSString *)type target:(nullable NSString *)target phase:(NSInteger)phase;
@end

@interface BP27WindowingModifierResponse : NSObject
@property (nonatomic, copy) NSString *responseType;
@property (nonatomic, strong, nullable) NSDictionary<NSString *, id> *payload;
@property (nonatomic, strong, nullable) BP27WindowingModifierResponse *nextResponse;
+ (instancetype)responseWithType:(NSString *)type payload:(nullable NSDictionary<NSString *, id> *)payload;
+ (nullable BP27WindowingModifierResponse *)responseByAppendingResponse:(nullable BP27WindowingModifierResponse *)resp
                                                             toResponse:(nullable BP27WindowingModifierResponse *)base;
@end

@interface BP27WindowingModifierBase : NSObject
@property (nonatomic, strong, readonly) NSMutableArray<BP27WindowingModifierBase *> *childModifiers;
@property (nonatomic, weak, nullable) BP27WindowingModifierBase *parentModifier;
- (void)addChildModifier:(BP27WindowingModifierBase *)child;
- (void)removeChildModifier:(BP27WindowingModifierBase *)child;
- (nullable BP27WindowingModifierResponse *)handleEvent:(BP27WindowingModifierActivity *)activity;
@end

@interface BP27WindowingModifier : BP27WindowingModifierBase
@property (nonatomic, strong, nullable) BP27AutoLayoutSpace *activeSpace;
@property (nonatomic, strong, nullable) BP27WindowingConfig *windowingConfiguration;
@property (nonatomic) NSInteger updateMode;
- (void)performWithUpdateMode:(NSInteger)mode block:(dispatch_block_t)block;
@end

@interface BP27WindowingItemViewModelModifier : BP27WindowingModifier
- (BP27WindowingItemViewModel *)viewModelForItem:(BP27AutoLayoutItem *)item inSpace:(BP27AutoLayoutSpace *)space;
@end

// ------------------------------------------------------------------ Personality & 7 Concrete Modifiers

@interface BP27WindowingSwitcherPersonality : BP27WindowingModifier
@property (nonatomic) CGRect bounds;
@property (nonatomic) double screenScale;
@property (nonatomic) NSInteger environmentMode; // 0=home, 1=switcher, 2=windowed/app
@property (nonatomic, strong) BP27WindowingStateModel *stateModel;
@property (nonatomic, strong) BP27FlexibleWindowingAutoLayoutController *layoutController;
@property (nonatomic, copy) NSArray<NSString *> *recentAppLayouts;
- (instancetype)initWithBounds:(CGRect)bounds screenScale:(double)scale;
- (CGSize)sceneFittingSize:(CGSize)size minimumSize:(CGSize)minimumSize;
- (CGSize)preferredSceneSizeThatFits:(CGSize)size displayItem:(NSString *)identifier;
- (nullable BP27WindowingItemViewModel *)windowingViewModelForAppLayout:(NSString *)identifier;
- (void)rebuildStateModelForItems:(NSArray<BP27AutoLayoutItem *> *)items
                stripIdentifiers:(NSArray<NSString *> *)stripIDs
              preferStripHidden:(BOOL)hideStrip
               preferDockHidden:(BOOL)hideDock;
@end

@interface BP27FlexibleWindowingWindowDragSwitcherModifier : BP27WindowingModifier
@property (nonatomic, copy) NSString *draggedIdentifier;
@property (nonatomic) CGRect initialFrame;
@property (nonatomic) CGRect currentFrame;
@property (nonatomic) BP27SnappedEdge snappedEdges;
@property (nonatomic) BP27TilingZone previewTilingZone;
- (instancetype)initWithIdentifier:(NSString *)identifier initialFrame:(CGRect)frame space:(BP27AutoLayoutSpace *)space config:(BP27WindowingConfig *)config;
- (BP27TilingZone)tilingZoneForPointerLocation:(CGPoint)location inStageArea:(CGRect)stage;
@end

@interface BP27FlexibleWindowingItemResizeGestureSwitcherModifier : BP27WindowingModifier
@property (nonatomic, copy) NSString *resizedIdentifier;
@property (nonatomic, copy, nullable) NSString *pairedIdentifier;
@property (nonatomic) CGRect initialFrame;
@property (nonatomic) CGRect currentFrame;
@property (nonatomic) BOOL wantsMinimization;
- (instancetype)initWithIdentifier:(NSString *)identifier
                      initialFrame:(CGRect)frame
                  pairedIdentifier:(nullable NSString *)paired
                             space:(BP27AutoLayoutSpace *)space
                            config:(BP27WindowingConfig *)config;
@end

@interface BP27FlexibleWindowingHomeGestureSwitcherModifier : BP27WindowingModifier
@property (nonatomic) NSInteger finalDestination; // 0=stay, 1=home, 2=switcher, 3=app-expose
@property (nonatomic) double cardScale;
- (NSInteger)computeDestinationForTranslation:(CGPoint)translation velocity:(CGPoint)velocity bounds:(CGRect)bounds;
@end

@interface BP27FlexibleWindowingArcSwipeSwitcherModifier : BP27WindowingModifier
@property (nonatomic, copy, nullable) NSString *initialIdentifier;
@property (nonatomic, copy, nullable) NSString *selectedIdentifier;
@property (nonatomic, copy) NSArray<NSString *> *orderedIdentifiers;
- (instancetype)initWithIdentifiers:(NSArray<NSString *> *)identifiers initial:(NSString *)initial;
@end

@interface BP27FlexibleWindowingToAppExposeWindowingModifier : BP27WindowingModifier
@property (nonatomic, getter=isExposeActive) BOOL exposeActive;
- (NSDictionary<NSString *, NSValue *> *)exposedFramesForSpace:(BP27AutoLayoutSpace *)space config:(BP27WindowingConfig *)config;
@end

@interface BP27FlexibleWindowingExposeToHomePeekWindowingModifier : BP27WindowingModifier
@property (nonatomic) double peekProgress;
@end

@interface BP27DockToStageZoomWindowingModifier : BP27WindowingModifier
@property (nonatomic) double zoomProgress;
@property (nonatomic) CGRect sourceDockFrame;
@property (nonatomic) CGRect targetStageFrame;
- (CGRect)interpolatedFrame;
@end

// ------------------------------------------------------------------ Usage Metrics (No-op CA sink)

@interface BP27WindowingUsageStageItem : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic) CGRect frame;
@property (nonatomic) NSTimeInterval activeDuration;
@end

@interface BP27WindowingUsageMetric : NSObject
@property (nonatomic, readonly) NSUInteger transitionCount;
@property (nonatomic, readonly, copy) NSArray<BP27WindowingUsageStageItem *> *trackedItems;
- (void)recordStageItems:(NSArray<BP27AutoLayoutItem *> *)items;
- (void)reset;
@end

// ------------------------------------------------------------------ Registration

#ifdef __cplusplus
extern "C" {
#endif
void BP27_RegisterWindowingTreeClasses(void);
#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END

#endif // BP27_WINDOWING_TREE_H
