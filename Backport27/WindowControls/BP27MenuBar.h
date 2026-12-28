// BP27MenuBar.h - Objective-C port of iPadOS 27.3.1 SBMenuBarWindow & SBMenuBarViewController.
// See specs/SLICE5-CONTROLS-MENUBAR.md.

#ifndef BP27_MENU_BAR_H
#define BP27_MENU_BAR_H

#import <UIKit/UIKit.h>
#import "WindowManager/BP27FlexibleLayout.h"

NS_ASSUME_NONNULL_BEGIN

@class BP27MenuBarViewController;

@protocol BP27MenuBarViewControllerDelegate <NSObject>
@optional
- (void)menuBarViewController:(BP27MenuBarViewController *)controller didSelectTilingZone:(BP27TilingZone)zone;
- (void)menuBarViewController:(BP27MenuBarViewController *)controller didSelectCommandIdentifier:(NSString *)identifier;
@end

// Mirrors 27.3.1 SBMenuBarWindow (touch-pass-through outside the bar height).
@interface BP27MenuBarWindow : UIWindow
@property (nonatomic) CGFloat activeBarHeight;
@end

// Mirrors 27.3.1 SBMenuBarViewController (app name + File/Edit/View/Window/Help + search).
@interface BP27MenuBarViewController : UIViewController
@property (nonatomic, copy) NSString *activeApplicationName;
@property (nonatomic, getter=isBarRevealed) BOOL barRevealed;
@property (nonatomic, weak, nullable) id<BP27MenuBarViewControllerDelegate> delegate;

- (void)setBarRevealed:(BOOL)revealed animated:(BOOL)animated;
- (NSArray<UIMenu *> *)standardMenus;
@end

NS_ASSUME_NONNULL_END

#endif // BP27_MENU_BAR_H
