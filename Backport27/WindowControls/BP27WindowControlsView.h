// BP27WindowControlsView.h - Objective-C port of iPadOS 27.3.1 SystemUIWindowingKit views:
//   - WindowControlsPrototypeSettings  (exact decoded springs: 0.72/0.30, 0.86/0.15, bounceScale=0.96)
//   - WindowControlView                (close/minimize/zoom dot with hover/press/glyph states)
//   - WindowControlsView               (capsule with hover+tap morphing & UIContextMenuInteraction)
//   - WindowControlsContextMenuAccessoryView
// Pure UIKit (16.0+ safe, zero Swift 6.x ABI dependencies). See specs/LIFTS/PHASE3-TOP-AFFORDANCE.md.

#ifndef BP27_WINDOW_CONTROLS_VIEW_H
#define BP27_WINDOW_CONTROLS_VIEW_H

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, BP27WindowControlVariant) {
    BP27WindowControlVariantClose = 0,
    BP27WindowControlVariantMinimize = 1,
    BP27WindowControlVariantZoom = 2,
    BP27WindowControlVariantUnzoom = 3,
};

// Exact 4-state enum from 27.3.1 SystemUIWindowingKit.WindowControlsView.InteractionState.
typedef NS_ENUM(NSUInteger, BP27WindowControlsInteractionState) {
    BP27WindowControlsInteractionStateDim       = 0,
    BP27WindowControlsInteractionStateCompact   = 1,
    BP27WindowControlsInteractionStateHover     = 2,
    BP27WindowControlsInteractionStateActive    = 3,
    BP27WindowControlsInteractionStateCollapsed = BP27WindowControlsInteractionStateCompact,
    BP27WindowControlsInteractionStateHovered   = BP27WindowControlsInteractionStateHover,
    BP27WindowControlsInteractionStateExpanded  = BP27WindowControlsInteractionStateActive,
};

// Exact 4-case enum from 27.3.1 SystemUIWindowingKit.HorizontalDistribution.
typedef NS_ENUM(NSUInteger, BP27HorizontalDistribution) {
    BP27HorizontalDistributionEqualCentering             = 0,
    BP27HorizontalDistributionSpaceEvenly                = 1,
    BP27HorizontalDistributionSpaceAround                = 2,
    BP27HorizontalDistributionEqualSpaceBetweenItemsOnly = 3,
};

typedef NS_OPTIONS(NSUInteger, BP27WCElements) {
    BP27WCElementClose      = 1UL << 0,
    BP27WCElementMinimize   = 1UL << 1,
    BP27WCElementFullScreen = 1UL << 2,
};

// Exact decoded 27.3.1 SystemUIWindowingKit.WindowControlsPrototypeSettings (0x2bbdee0ac).
@interface BP27WindowControlsPrototypeSettings : NSObject
@property (nonatomic) double tapMorphDampingRatio;
@property (nonatomic) double tapMorphResponse;
@property (nonatomic) double tapMorphRetargetImpulse;
@property (nonatomic) double hoverMorphDampingRatio;
@property (nonatomic) double hoverMorphResponse;
@property (nonatomic) double hoverMorphRetargetImpulse;
@property (nonatomic) double bounceExpansionDampingRatio;
@property (nonatomic) double bounceExpansionResponse;
@property (nonatomic) double bounceCollapseDampingRatio;
@property (nonatomic) double bounceCollapseResponse;
@property (nonatomic) double bounceScale;
+ (instancetype)sharedSettings;
@end

@class BP27WindowControlsView;
@protocol BP27WindowControlsViewDelegate <NSObject>
@optional
- (void)windowControlsViewDidTapClose:(BP27WindowControlsView *)view;
- (void)windowControlsViewDidTapMinimize:(BP27WindowControlsView *)view;
- (void)windowControlsViewDidTapZoom:(BP27WindowControlsView *)view;
- (nullable UIMenu *)contextMenuForWindowControlsView:(BP27WindowControlsView *)view;
@end

@interface BP27WindowControlView : UIView
@property (nonatomic) BP27WindowControlVariant variant;
@property (nonatomic) BOOL enabled;
@property (nonatomic) BOOL inMenuBar;
@property (nonatomic, getter=isWindowFocused) BOOL windowFocused;
@property (nonatomic) BP27WindowControlsInteractionState interactionState;
@property (nonatomic, copy, nullable) void (^tapHandler)(BP27WindowControlView *control);
- (instancetype)initWithVariant:(BP27WindowControlVariant)variant;
- (void)updateGlyphVisibilityAnimated:(BOOL)animated;
@end

@interface BP27WindowControlsView : UIControl <UIContextMenuInteractionDelegate, UIGestureRecognizerDelegate>
@property (nonatomic) BP27WCElements elements;
@property (nonatomic) NSUInteger placement; // 0=leading, 1=trailing
@property (nonatomic) CGPoint cornerOffset;
@property (nonatomic) BOOL supportsHoverInteractions;
@property (nonatomic) BP27WindowControlsInteractionState interactionState;
@property (nonatomic, readonly) BP27WindowControlsInteractionState lastCollapsedInteractionState;
@property (nonatomic) BP27HorizontalDistribution distribution;
@property (nonatomic, getter=isWindowFocused) BOOL windowFocused;
@property (nonatomic) BOOL highlightedState;
@property (nonatomic) UIUserInterfaceStyle adaptiveStyle;
@property (nonatomic, readonly, getter=isPresentingMenu) BOOL presentingMenu;
@property (nonatomic, weak, nullable) id<BP27WindowControlsViewDelegate> delegate;
- (instancetype)initWithElements:(BP27WCElements)elements placement:(NSUInteger)placement;
- (void)setInteractionState:(BP27WindowControlsInteractionState)state animated:(BOOL)animated;
- (void)setWindowFocused:(BOOL)focused animated:(BOOL)animated;
- (void)setHighlightedIfNeeded:(BOOL)highlighted animated:(BOOL)animated;
- (void)updateAdaptiveStyle:(UIUserInterfaceStyle)style adaptive:(BOOL)adaptive;
- (CGPoint)menuAttachmentPointForConfiguration:(nullable UIContextMenuConfiguration *)configuration;
- (CGPoint)translationForInteractionState:(BP27WindowControlsInteractionState)state;
- (void)dismissMenuIfPresented;
- (void)resetInteractionState;
@end

@interface BP27WindowControlsContextMenuAccessoryView : UIView
@property (nonatomic, weak, nullable) BP27WindowControlsView *sourceView;
@property (nonatomic, getter=isVisible) BOOL visible;
- (void)setVisible:(BOOL)visible animated:(BOOL)animated;
@end

NS_ASSUME_NONNULL_END

#endif // BP27_WINDOW_CONTROLS_VIEW_H
