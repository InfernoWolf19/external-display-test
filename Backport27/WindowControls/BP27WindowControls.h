// BP27WindowControls.h - Objective-C port of iPadOS 27.3.1 (24C101)
// SWKWindowControlsViewController (SystemUIWindowingKit) + SBWindowControlsWrapperView (SpringBoard).
// See specs/LIFTS/PHASE3-TOP-AFFORDANCE.md.

#ifndef BP27_WINDOW_CONTROLS_H
#define BP27_WINDOW_CONTROLS_H

#import <UIKit/UIKit.h>
#import "WindowManager/BP27FlexibleLayout.h"
#import "WindowControls/BP27WindowControlsView.h"

NS_ASSUME_NONNULL_BEGIN

// 27.3.1 SWKWindowControlsViewController elements bitmask.
typedef NS_OPTIONS(NSUInteger, BP27WindowControlElement) {
    BP27WindowControlElementClose      = 1UL << 0,
    BP27WindowControlElementMinimize   = 1UL << 1,
    BP27WindowControlElementFullScreen = 1UL << 2,
    BP27WindowControlElementAll        = BP27WindowControlElementClose | BP27WindowControlElementMinimize | BP27WindowControlElementFullScreen,
};

typedef NS_ENUM(NSUInteger, BP27WindowControlPlacement) {
    BP27WindowControlPlacementLeading = 0,
    BP27WindowControlPlacementTrailing = 1,
};

@class BP27WindowControlsViewController;

@protocol BP27WindowControlsViewControllerDelegate <NSObject>
@optional
- (void)windowControlsViewControllerDidTapClose:(BP27WindowControlsViewController *)controller;
- (void)windowControlsViewControllerDidTapMinimize:(BP27WindowControlsViewController *)controller;
- (void)windowControlsViewControllerDidTapAddWindow:(BP27WindowControlsViewController *)controller;
- (void)windowControlsViewControllerDidTapMoveToDisplay:(BP27WindowControlsViewController *)controller;
- (void)windowControlsViewController:(BP27WindowControlsViewController *)controller didSelectTilingZone:(BP27TilingZone)zone;
@end

// Mirrors 27.3.1 SBWindowControlsWrapperView (4 methods): hit-tests only the controls capsule.
@interface BP27WindowControlsWrapperView : UIView
@property (nonatomic, strong, readonly) UIView *windowControlsView;
- (instancetype)initWithWindowControlsView:(UIView *)view;
@end

// Mirrors 27.3.1 SWKWindowControlsViewController (full API surface).
@interface BP27WindowControlsViewController : UIViewController <BP27WindowControlsViewDelegate>
@property (nonatomic) CGPoint cornerOffset;
@property (nonatomic) BP27WindowControlElement elements;
@property (nonatomic, weak, nullable) UIView *contextMenuContainerView;
@property (nonatomic) BP27WindowControlPlacement placement;
@property (nonatomic) BOOL supportsHoverInteractions;
@property (nonatomic) BOOL supportsAddWindow;
@property (nonatomic) BOOL supportsMoveToDisplay;
@property (nonatomic) BOOL isZoomed;
@property (nonatomic, strong, readonly) BP27WindowControlsView *windowControlsView;
@property (nonatomic, weak, nullable) id<BP27WindowControlsViewControllerDelegate> delegate;

- (instancetype)initWithElements:(BP27WindowControlElement)elements;
- (instancetype)initWithElements:(BP27WindowControlElement)elements delegate:(nullable id<BP27WindowControlsViewControllerDelegate>)delegate;
- (instancetype)initWithElements:(BP27WindowControlElement)elements placement:(BP27WindowControlPlacement)placement delegate:(nullable id<BP27WindowControlsViewControllerDelegate>)delegate;
- (void)focus;
- (void)unfocus;
- (BOOL)isPresentingMenu;
- (void)dismissMenuIfPresented;
- (void)resetInteractionState;
- (void)setHighlightedIfNeeded:(BOOL)needed animated:(BOOL)animated;
- (void)updateAdaptiveStyle:(UIUserInterfaceStyle)style adaptive:(BOOL)adaptive;
- (void)transitionMenuBarControlsToPresented:(BOOL)presented animated:(BOOL)animated completion:(nullable void (^)(void))completion;
- (UIMenu *)tilingMenu;
@end

#ifdef __cplusplus
extern "C" {
#endif
void BP27_RegisterWindowControlsAndMenuBarSlice(void);
void BP27_RegisterLiveWiring(void);
void BP27_RegisterSystemUISlice(void);
#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END

#endif // BP27_WINDOW_CONTROLS_H
