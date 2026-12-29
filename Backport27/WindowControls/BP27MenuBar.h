// BP27MenuBar.h - Complete Objective-C port of all 21 iPadOS 27.3.1 (24C101) SBMenuBar* classes.
// See specs/LIFTS/PHASE4-MENUBAR.md.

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
- (void)menuBarViewControllerDidRequestDismiss:(BP27MenuBarViewController *)controller;
@end

// Settings & Domain
@interface BP27MenuBarSettings : NSObject
@property (nonatomic) double menuDismissYThresholdForPointer;
@property (nonatomic) double menuRevealDelay;
@property (nonatomic) double menuTitleSpacing;
@property (nonatomic) double fullscreenPeekDuration;
@property (nonatomic) BOOL alwaysVisibleOnExternalDisplay;
@property (nonatomic) double backgroundBlurContentOverhang;
@property (nonatomic) double entryAnimationDuration;
@property (nonatomic) double entryAnimationMass;
@property (nonatomic) double entryAnimationStiffness;
@property (nonatomic) double entryAnimationDamping;
@property (nonatomic) double exitAnimationDuration;
@property (nonatomic) double exitAnimationMass;
@property (nonatomic) double exitAnimationStiffness;
@property (nonatomic) double exitAnimationDamping;
+ (instancetype)sharedSettings;
@end

@interface BP27MenuBarDomain : NSObject
+ (NSString *)domainName;
+ (BP27MenuBarSettings *)rootSettings;
@end

// Providers
@interface BP27MenuBarAppNameProvider : NSObject
+ (NSString *)displayNameForBundleIdentifier:(nullable NSString *)bundleID;
@end

@interface BP27MenuBarHelpMenuProvider : NSObject
- (NSArray<UIAction *> *)filterActions:(NSArray<UIAction *> *)actions matchingQuery:(NSString *)query;
@end

@interface BP27MenuBarDemoMenuProvider : NSObject
- (NSArray<UIMenu *> *)menusForApplicationName:(NSString *)appName
                                commandHandler:(void (^)(NSString *identifier))cmdHandler
                                 tilingHandler:(void (^)(BP27TilingZone zone))tileHandler;
@end

// Metrics (full state machine, no-op CA sink)
@interface BP27MenuBarInvocationMetric : NSObject
@property (nonatomic, readonly) NSUInteger count;
- (void)recordInvocationFromSource:(NSString *)source;
@end

@interface BP27MenuBarItemSelectionMetric : NSObject
@property (nonatomic, readonly) NSUInteger count;
- (void)recordSelection:(NSString *)identifier;
@end

@interface BP27MenuBarSearchMetric : NSObject
@property (nonatomic, readonly) NSUInteger count;
- (void)recordQuery:(NSString *)query;
@end

// Views & Gestures
@interface BP27MenuBarTrackingOngoingTouchPanGestureRecognizer : UIPanGestureRecognizer
@end

@interface BP27MenuBarActivationView : UIView
@property (nonatomic) BOOL menuBarUsesStatusBarCenterRegion;
- (BOOL)containsActivationPoint:(CGPoint)point inBounds:(CGRect)bounds;
@end

@interface BP27MenuBarBackgroundGradientViewGradientLayerView : UIView
@end

@interface BP27MenuBarBackgroundGradientView : UIView
@end

@interface BP27MenuBarBackgroundVariableBlurView : UIView
@end

@interface BP27MenuBarAppearanceTransitionBackdropLayerView : UIView
@end

@interface BP27MenuBarHeaderContainerView : UIView
@property (nonatomic, strong, readonly) UIStackView *stackView;
@end

@interface BP27MenuBarHelpSearchField : UIView <UITextFieldDelegate>
@property (nonatomic, strong, readonly) UITextField *textField;
@property (nonatomic, copy, nullable) void (^onQueryChanged)(NSString *query);
@end

@interface BP27MenuBarMainMenuView : UIButton
@property (nonatomic, copy) NSString *menuIdentifier;
@end

// Window & View Controller
@interface BP27MenuBarWindow : UIWindow
@property (nonatomic) CGFloat activeBarHeight;
@end

@interface BP27MenuBarViewController : UIViewController
@property (nonatomic, copy) NSString *activeApplicationName;
@property (nonatomic, getter=isBarRevealed) BOOL barRevealed;
@property (nonatomic, weak, nullable) id<BP27MenuBarViewControllerDelegate> delegate;
- (void)setBarRevealed:(BOOL)revealed animated:(BOOL)animated;
- (NSArray<UIMenu *> *)standardMenus;
@end

// System Service & Manager
@interface BP27MenuBarSystemService : NSObject
+ (instancetype)sharedService;
- (void)dispatchCommandIdentifier:(NSString *)identifier forBundleIdentifier:(nullable NSString *)bundleID;
@end

@interface BP27MenuBarManager : NSObject <BP27MenuBarViewControllerDelegate>
@property (nonatomic, readonly, getter=isMenuBarVisible) BOOL menuBarVisible;
@property (nonatomic, readonly) BOOL menuBarUsesStatusBarCenterRegion;
+ (instancetype)sharedManager;
- (void)attachToWindowScene:(UIWindowScene *)windowScene;
- (void)setMenuBarVisible:(BOOL)visible animated:(BOOL)animated source:(NSString *)source;
- (void)updateActiveApplicationBundleIdentifier:(nullable NSString *)bundleID;
- (void)registerAllClassAliases;
@end

NS_ASSUME_NONNULL_END

#endif // BP27_MENU_BAR_H
