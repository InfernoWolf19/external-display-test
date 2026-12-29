// BP27WindowControls.h - Objective-C reimplementation of iPadOS 27.3.1
// SWKWindowControlsViewController (SystemUIWindowingKit) + SBWindowControlsWrapperView (SpringBoard).
// See specs/SLICE5-CONTROLS-MENUBAR.md.

#ifndef BP27_WINDOW_CONTROLS_H
#define BP27_WINDOW_CONTROLS_H

#import <UIKit/UIKit.h>
#import "WindowManager/BP27FlexibleLayout.h"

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
- (void)windowControlsViewControllerDidTapMoveToDisplay:(BP27WindowControlsViewController *)controller;
- (void)windowControlsViewController:(BP27WindowControlsViewController *)controller didSelectTilingZone:(BP27TilingZone)zone;
@end

// Mirrors 27.3.1 SBWindowControlsWrapperView (4 methods): hit-tests only the controls capsule.
@interface BP27WindowControlsWrapperView : UIView
@property (nonatomic, strong, readonly) UIView *windowControlsView;
- (instancetype)initWithWindowControlsView:(UIView *)view;
@end

// Mirrors 27.3.1 SWKWindowControlsViewController.
@interface BP27WindowControlsViewController : UIViewController
@property (nonatomic) CGPoint cornerOffset;
@property (nonatomic) BP27WindowControlElement elements;
@property (nonatomic, weak, nullable) UIView *contextMenuContainerView;
@property (nonatomic) BP27WindowControlPlacement placement;
@property (nonatomic) BOOL supportsHoverInteractions;
@property (nonatomic) BOOL supportsMoveToDisplay;
@property (nonatomic, weak, nullable) id<BP27WindowControlsViewControllerDelegate> delegate;

- (instancetype)initWithElements:(BP27WindowControlElement)elements;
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
