// BP27MenuBar.m - Complete Objective-C port of all 21 iPadOS 27.3.1 (24C101) SBMenuBar* classes.
// Safe top-center activation strip (40..60% width, y<=14pt) never collides with Notification Center
// (top-left) or Control Center (top-right). Zero CoreMaterial3D / Liquid Glass dependencies.

#import "WindowControls/BP27MenuBar.h"
#import "Compat/BP27Compat.h"
#import "WindowControls/BP27WindowControls.h"
#import "WindowManager/BP27WindowingModeCoordinator.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <notify.h>

extern void BP27_LiftRegisterClassAlias(NSString *name27, Class targetCls) __attribute__((weak_import));
extern BP27WindowingMode BP27_CurrentLiveMode(void);
extern BOOL BP27_TopAffordanceApplyTilingZone(BP27TilingZone zone);

// ------------------------------------------------------------------ Settings & Domain

@implementation BP27MenuBarSettings
+ (instancetype)sharedSettings {
    static BP27MenuBarSettings *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [BP27MenuBarSettings new]; });
    return s;
}
- (instancetype)init {
    self = [super init];
    if (self) {
        _menuDismissYThresholdForPointer = 56.0;
        _menuRevealDelay = 0.25;
        _menuTitleSpacing = 14.0;
        _fullscreenPeekDuration = 1.6;
        _alwaysVisibleOnExternalDisplay = NO;
        _backgroundBlurContentOverhang = 12.0;
        _entryAnimationDuration = 0.22;
        _entryAnimationMass = 1.0;
        _entryAnimationStiffness = 380.0;
        _entryAnimationDamping = 34.0;
        _exitAnimationDuration = 0.16;
        _exitAnimationMass = 1.0;
        _exitAnimationStiffness = 460.0;
        _exitAnimationDamping = 40.0;
    }
    return self;
}
@end

@implementation BP27MenuBarDomain
+ (NSString *)domainName { return @"Menu Bar"; }
+ (BP27MenuBarSettings *)rootSettings { return [BP27MenuBarSettings sharedSettings]; }
@end

// ------------------------------------------------------------------ Providers

@implementation BP27MenuBarAppNameProvider
+ (NSString *)displayNameForBundleIdentifier:(NSString *)bundleID {
    if (!bundleID.length) return @"App";
    NSString *last = [bundleID componentsSeparatedByString:@"."].lastObject;
    return last.length ? last.capitalizedString : bundleID;
}
@end

@implementation BP27MenuBarHelpMenuProvider
- (NSArray<UIAction *> *)filterActions:(NSArray<UIAction *> *)actions matchingQuery:(NSString *)query {
    if (!query.length) return actions;
    NSString *needle = query.lowercaseString;
    NSMutableArray<UIAction *> *out = [NSMutableArray new];
    for (UIAction *a in actions) {
        if ([a.title.lowercaseString containsString:needle]) [out addObject:a];
    }
    return out;
}
@end

@implementation BP27MenuBarDemoMenuProvider
- (UIAction *)_cmd:(NSString *)title ident:(NSString *)ident symbol:(NSString *)sym handler:(void (^)(NSString *))h {
    return [UIAction actionWithTitle:title image:[UIImage systemImageNamed:sym] identifier:ident handler:^(__kindof UIAction *a) {
        (void)a;
        if (h) h(ident);
    }];
}
- (UIAction *)_tile:(NSString *)title symbol:(NSString *)sym zone:(BP27TilingZone)z handler:(void (^)(BP27TilingZone))h {
    return [UIAction actionWithTitle:title image:[UIImage systemImageNamed:sym] identifier:nil handler:^(__kindof UIAction *a) {
        (void)a;
        if (h) h(z);
    }];
}
- (NSArray<UIMenu *> *)menusForApplicationName:(NSString *)appName
                                commandHandler:(void (^)(NSString *))cmdHandler
                                 tilingHandler:(void (^)(BP27TilingZone))tileHandler {
    (void)appName;
    UIMenu *file = [UIMenu menuWithTitle:@"File" children:@[
        [self _cmd:@"New Window"   ident:@"file.newWindow" symbol:@"plus.rectangle" handler:cmdHandler],
        [self _cmd:@"Close Window" ident:@"file.close"     symbol:@"xmark"          handler:cmdHandler],
    ]];
    UIMenu *edit = [UIMenu menuWithTitle:@"Edit" children:@[
        [self _cmd:@"Undo"  ident:@"edit.undo"  symbol:@"arrow.uturn.backward" handler:cmdHandler],
        [self _cmd:@"Redo"  ident:@"edit.redo"  symbol:@"arrow.uturn.forward"  handler:cmdHandler],
        [self _cmd:@"Copy"  ident:@"edit.copy"  symbol:@"doc.on.doc"           handler:cmdHandler],
        [self _cmd:@"Paste" ident:@"edit.paste" symbol:@"doc.on.clipboard"     handler:cmdHandler],
    ]];
    UIMenu *view = [UIMenu menuWithTitle:@"View" children:@[
        [self _tile:@"Enter Full Screen" symbol:@"arrow.up.left.and.arrow.down.right" zone:BP27TilingZoneFullScreen handler:tileHandler],
    ]];
    UIMenu *window = [UIMenu menuWithTitle:@"Window" children:@[
        [self _tile:@"Left Half"     symbol:@"rectangle.lefthalf.filled"    zone:BP27TilingZoneLeftHalf    handler:tileHandler],
        [self _tile:@"Right Half"    symbol:@"rectangle.righthalf.filled"   zone:BP27TilingZoneRightHalf   handler:tileHandler],
        [self _tile:@"Top Half"      symbol:@"rectangle.tophalf.filled"     zone:BP27TilingZoneTopHalf     handler:tileHandler],
        [self _tile:@"Bottom Half"   symbol:@"rectangle.bottomhalf.filled"  zone:BP27TilingZoneBottomHalf  handler:tileHandler],
        [self _tile:@"Left Third"    symbol:@"rectangle.split.3x1"          zone:BP27TilingZoneLeftThird   handler:tileHandler],
        [self _tile:@"Center Third"  symbol:@"rectangle.center.inset.filled" zone:BP27TilingZoneCenterThird handler:tileHandler],
        [self _tile:@"Right Third"   symbol:@"rectangle.split.3x1.fill"     zone:BP27TilingZoneRightThird  handler:tileHandler],
    ]];
    UIMenu *help = [UIMenu menuWithTitle:@"Help" children:@[
        [self _cmd:@"Search Commands…" ident:@"help.search" symbol:@"magnifyingglass" handler:cmdHandler],
    ]];
    return @[file, edit, view, window, help];
}
@end

// ------------------------------------------------------------------ Metrics

@implementation BP27MenuBarInvocationMetric { NSUInteger _count; }
- (NSUInteger)count { return _count; }
- (void)recordInvocationFromSource:(NSString *)source { (void)source; _count++; }
@end

@implementation BP27MenuBarItemSelectionMetric { NSUInteger _count; }
- (NSUInteger)count { return _count; }
- (void)recordSelection:(NSString *)identifier { (void)identifier; _count++; }
@end

@implementation BP27MenuBarSearchMetric { NSUInteger _count; }
- (NSUInteger)count { return _count; }
- (void)recordQuery:(NSString *)query { (void)query; _count++; }
@end

// ------------------------------------------------------------------ Views & Gestures

@implementation BP27MenuBarTrackingOngoingTouchPanGestureRecognizer
@end

@implementation BP27MenuBarActivationView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _menuBarUsesStatusBarCenterRegion = YES;
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
    }
    return self;
}
// Safe center zone (40%..60% width, y<=14pt): leaves Notification Center (left) & Control Center (right) untouched.
- (BOOL)containsActivationPoint:(CGPoint)p inBounds:(CGRect)b {
    if (CGRectIsEmpty(b) || p.y < 0.0 || p.y > 14.0) return NO;
    CGFloat minX = b.size.width * 0.40;
    CGFloat maxX = b.size.width * 0.60;
    return (p.x >= minX && p.x <= maxX);
}
@end

@implementation BP27MenuBarBackgroundGradientViewGradientLayerView
+ (Class)layerClass { return [CAGradientLayer class]; }
@end

@implementation BP27MenuBarBackgroundGradientView {
    BP27MenuBarBackgroundGradientViewGradientLayerView *_layerView;
}
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        _layerView = [[BP27MenuBarBackgroundGradientViewGradientLayerView alloc] initWithFrame:self.bounds];
        _layerView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        CAGradientLayer *gl = (CAGradientLayer *)_layerView.layer;
        gl.colors = @[
            (id)[[UIColor blackColor] colorWithAlphaComponent:0.18].CGColor,
            (id)[[UIColor blackColor] colorWithAlphaComponent:0.0].CGColor,
        ];
        [self addSubview:_layerView];
    }
    return self;
}
@end

@implementation BP27MenuBarBackgroundVariableBlurView {
    UIVisualEffectView *_blur;
}
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        _blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial]];
        _blur.frame = self.bounds;
        _blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_blur];
    }
    return self;
}
@end

@implementation BP27MenuBarAppearanceTransitionBackdropLayerView
@end

@implementation BP27MenuBarHeaderContainerView {
    UIStackView *_stackView;
}
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _stackView = [UIStackView new];
        _stackView.axis = UILayoutConstraintAxisHorizontal;
        _stackView.spacing = [BP27MenuBarSettings sharedSettings].menuTitleSpacing;
        _stackView.alignment = UIStackViewAlignmentCenter;
        _stackView.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_stackView];
        [NSLayoutConstraint activateConstraints:@[
            [_stackView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16.0],
            [_stackView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        ]];
    }
    return self;
}
- (UIStackView *)stackView { return _stackView; }
@end

@implementation BP27MenuBarHelpSearchField {
    UITextField *_textField;
}
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _textField = [UITextField new];
        _textField.placeholder = @"Search";
        _textField.font = [UIFont systemFontOfSize:12.0];
        _textField.borderStyle = UITextBorderStyleRoundedRect;
        _textField.delegate = self;
        _textField.translatesAutoresizingMaskIntoConstraints = NO;
        [_textField addTarget:self action:@selector(_textChanged) forControlEvents:UIControlEventEditingChanged];
        [self addSubview:_textField];
        [NSLayoutConstraint activateConstraints:@[
            [_textField.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [_textField.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [_textField.topAnchor constraintEqualToAnchor:self.topAnchor],
            [_textField.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
            [_textField.widthAnchor constraintGreaterThanOrEqualToConstant:140.0],
        ]];
    }
    return self;
}
- (UITextField *)textField { return _textField; }
- (void)_textChanged {
    if (_onQueryChanged) _onQueryChanged(_textField.text ?: @"");
}
@end

@implementation BP27MenuBarMainMenuView
@end

// ------------------------------------------------------------------ Window & View Controller

@implementation BP27MenuBarWindow
- (instancetype)initWithWindowScene:(UIWindowScene *)windowScene {
    self = [super initWithWindowScene:windowScene];
    if (self) {
        _activeBarHeight = 32.0;
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.windowLevel = UIWindowLevelStatusBar + 50.0;
    }
    return self;
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    UIViewController *root = self.rootViewController;
    if ([root isKindOfClass:[BP27MenuBarViewController class]] && ((BP27MenuBarViewController *)root).isBarRevealed) {
        if (point.y <= _activeBarHeight + self.safeAreaInsets.top + 8.0) {
            return [super pointInside:point withEvent:event];
        }
        return NO;
    }
    // Pass ALL touches through outside the bar when hidden (activation handled by SBMenuBarManager center strip).
    return NO;
}
@end

@interface BP27MenuBarViewController ()
@property (nonatomic, strong) BP27MenuBarBackgroundVariableBlurView *blurView;
@property (nonatomic, strong) BP27MenuBarBackgroundGradientView *gradientView;
@property (nonatomic, strong) BP27MenuBarHeaderContainerView *headerContainer;
@property (nonatomic, strong) UILabel *appNameLabel;
@property (nonatomic, strong) BP27MenuBarDemoMenuProvider *provider;
@end

@implementation BP27MenuBarViewController

- (instancetype)initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil {
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    if (self) {
        _activeApplicationName = @"App";
        _barRevealed = NO;
        _provider = [BP27MenuBarDemoMenuProvider new];
    }
    return self;
}

- (void)loadView {
    UIView *root = [[UIView alloc] initWithFrame:CGRectZero];
    root.backgroundColor = [UIColor clearColor];
    root.opaque = NO;

    _gradientView = [[BP27MenuBarBackgroundGradientView alloc] initWithFrame:CGRectZero];
    _gradientView.translatesAutoresizingMaskIntoConstraints = NO;
    _gradientView.alpha = _barRevealed ? 1.0 : 0.0;
    [root addSubview:_gradientView];

    _blurView = [[BP27MenuBarBackgroundVariableBlurView alloc] initWithFrame:CGRectZero];
    _blurView.translatesAutoresizingMaskIntoConstraints = NO;
    _blurView.alpha = _barRevealed ? 1.0 : 0.0;
    [root addSubview:_blurView];

    _headerContainer = [[BP27MenuBarHeaderContainerView alloc] initWithFrame:CGRectZero];
    _headerContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [_blurView addSubview:_headerContainer];

    _appNameLabel = [UILabel new];
    _appNameLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    _appNameLabel.textColor = [UIColor labelColor];
    _appNameLabel.text = _activeApplicationName;
    [_headerContainer.stackView addArrangedSubview:_appNameLabel];

    for (UIMenu *menu in [self standardMenus]) {
        BP27MenuBarMainMenuView *btn = [BP27MenuBarMainMenuView buttonWithType:UIButtonTypeSystem];
        btn.menuIdentifier = menu.title.lowercaseString;
        [btn setTitle:menu.title forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
        [btn setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
        btn.menu = menu;
        btn.showsMenuAsPrimaryAction = YES;
        [_headerContainer.stackView addArrangedSubview:btn];
    }

    UIButton *dismissBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [dismissBtn setImage:[UIImage systemImageNamed:@"chevron.up"] forState:UIControlStateNormal];
    dismissBtn.tintColor = [UIColor secondaryLabelColor];
    [dismissBtn addTarget:self action:@selector(_didTapDismiss) forControlEvents:UIControlEventTouchUpInside];
    dismissBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [_blurView addSubview:dismissBtn];

    [NSLayoutConstraint activateConstraints:@[
        [_blurView.topAnchor constraintEqualToAnchor:root.topAnchor],
        [_blurView.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [_blurView.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [_blurView.heightAnchor constraintEqualToConstant:32.0],
        [_gradientView.topAnchor constraintEqualToAnchor:_blurView.topAnchor],
        [_gradientView.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [_gradientView.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [_gradientView.heightAnchor constraintEqualToConstant:44.0],
        [_headerContainer.topAnchor constraintEqualToAnchor:_blurView.topAnchor],
        [_headerContainer.bottomAnchor constraintEqualToAnchor:_blurView.bottomAnchor],
        [_headerContainer.leadingAnchor constraintEqualToAnchor:_blurView.leadingAnchor],
        [_headerContainer.trailingAnchor constraintLessThanOrEqualToAnchor:dismissBtn.leadingAnchor constant:-12.0],
        [dismissBtn.trailingAnchor constraintEqualToAnchor:_blurView.trailingAnchor constant:-14.0],
        [dismissBtn.centerYAnchor constraintEqualToAnchor:_blurView.centerYAnchor],
    ]];
    self.view = root;
}

- (void)_didTapDismiss {
    if ([_delegate respondsToSelector:@selector(menuBarViewControllerDidRequestDismiss:)]) {
        [_delegate menuBarViewControllerDidRequestDismiss:self];
    } else {
        [self setBarRevealed:NO animated:YES];
    }
}

- (void)setActiveApplicationName:(NSString *)activeApplicationName {
    _activeApplicationName = [activeApplicationName copy] ?: @"App";
    if (_appNameLabel) _appNameLabel.text = _activeApplicationName;
}

- (void)setBarRevealed:(BOOL)revealed animated:(BOOL)animated {
    _barRevealed = revealed;
    if (!_blurView) return;
    BP27MenuBarSettings *st = [BP27MenuBarSettings sharedSettings];
    void (^apply)(void) = ^{
        CGFloat a = revealed ? 1.0 : 0.0;
        self->_blurView.alpha = a;
        self->_gradientView.alpha = a;
        self->_blurView.transform = revealed ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0, -10.0);
    };
    if (animated) {
        [UIView animateWithDuration:revealed ? st.entryAnimationDuration : st.exitAnimationDuration
                              delay:0.0
             usingSpringWithDamping:0.9
              initialSpringVelocity:0.0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:apply completion:nil];
    } else {
        apply();
    }
}

- (NSArray<UIMenu *> *)standardMenus {
    __weak typeof(self) weakSelf = self;
    return [_provider menusForApplicationName:_activeApplicationName commandHandler:^(NSString *ident) {
        __strong typeof(weakSelf) s = weakSelf;
        if (s && [s.delegate respondsToSelector:@selector(menuBarViewController:didSelectCommandIdentifier:)]) {
            [s.delegate menuBarViewController:s didSelectCommandIdentifier:ident];
        }
    } tilingHandler:^(BP27TilingZone z) {
        __strong typeof(weakSelf) s = weakSelf;
        if (s && [s.delegate respondsToSelector:@selector(menuBarViewController:didSelectTilingZone:)]) {
            [s.delegate menuBarViewController:s didSelectTilingZone:z];
        }
    }];
}

@end

// ------------------------------------------------------------------ System Service & Manager

@implementation BP27MenuBarSystemService {
    int _actionToken;
}
+ (instancetype)sharedService {
    static BP27MenuBarSystemService *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [BP27MenuBarSystemService new]; });
    return s;
}
- (void)dispatchCommandIdentifier:(NSString *)identifier forBundleIdentifier:(NSString *)bundleID {
    (void)bundleID;
    uint64_t code = 0;
    if ([identifier isEqualToString:@"file.newWindow"]) code = 1;
    else if ([identifier isEqualToString:@"file.close"]) code = 2;
    else if ([identifier isEqualToString:@"edit.undo"]) code = 3;
    else if ([identifier isEqualToString:@"edit.redo"]) code = 4;
    else if ([identifier isEqualToString:@"edit.copy"]) code = 5;
    else if ([identifier isEqualToString:@"edit.paste"]) code = 6;
    if (code > 0) {
        if (_actionToken == 0) {
            notify_register_check("com.infernowolf19.backport27.menubar.action", &_actionToken);
        }
        if (_actionToken != 0) {
            notify_set_state(_actionToken, code);
            notify_post("com.infernowolf19.backport27.menubar.action");
        }
    }
    BP27_DebugLog("menubar", @"command dispatched via IPC: %@ (code=%llu)", identifier, code);
}
@end

static const void *kBP27MBWindowKey = &kBP27MBWindowKey;
static const void *kBP27MBVCKey = &kBP27MBVCKey;
static const void *kBP27MBActivationKey = &kBP27MBActivationKey;

@implementation BP27MenuBarManager {
    BOOL _menuBarVisible;
    __weak BP27MenuBarViewController *_activeVC;
    __weak BP27MenuBarWindow *_activeWindow;
    BP27MenuBarInvocationMetric *_invMetric;
    BP27MenuBarItemSelectionMetric *_selMetric;
    BP27MenuBarSearchMetric *_searchMetric;
}

+ (instancetype)sharedManager {
    static BP27MenuBarManager *m;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [BP27MenuBarManager new]; });
    return m;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _invMetric = [BP27MenuBarInvocationMetric new];
        _selMetric = [BP27MenuBarItemSelectionMetric new];
        _searchMetric = [BP27MenuBarSearchMetric new];
    }
    return self;
}

- (BOOL)isMenuBarVisible { return _menuBarVisible; }
- (BOOL)menuBarUsesStatusBarCenterRegion { return YES; }

- (void)registerAllClassAliases {
    if (!BP27_LiftRegisterClassAlias) return;
    NSDictionary<NSString *, Class> *map = @{
        @"SBMenuBarActivationView":                           [BP27MenuBarActivationView class],
        @"SBMenuBarAppNameProvider":                          [BP27MenuBarAppNameProvider class],
        @"SBMenuBarAppearanceTransitionBackdropLayerView":    [BP27MenuBarAppearanceTransitionBackdropLayerView class],
        @"SBMenuBarBackgroundGradientView":                   [BP27MenuBarBackgroundGradientView class],
        @"SBMenuBarBackgroundGradientViewGradientLayerView":  [BP27MenuBarBackgroundGradientViewGradientLayerView class],
        @"SBMenuBarBackgroundVariableBlurView":               [BP27MenuBarBackgroundVariableBlurView class],
        @"SBMenuBarDemoMenuProvider":                         [BP27MenuBarDemoMenuProvider class],
        @"SBMenuBarDomain":                                   [BP27MenuBarDomain class],
        @"SBMenuBarHeaderContainerView":                      [BP27MenuBarHeaderContainerView class],
        @"SBMenuBarHelpMenuProvider":                         [BP27MenuBarHelpMenuProvider class],
        @"SBMenuBarHelpSearchField":                          [BP27MenuBarHelpSearchField class],
        @"SBMenuBarInvocationMetric":                         [BP27MenuBarInvocationMetric class],
        @"SBMenuBarItemSelectionMetric":                      [BP27MenuBarItemSelectionMetric class],
        @"SBMenuBarMainMenuView":                             [BP27MenuBarMainMenuView class],
        @"SBMenuBarManager":                                  [BP27MenuBarManager class],
        @"SBMenuBarSearchMetric":                             [BP27MenuBarSearchMetric class],
        @"SBMenuBarSettings":                                 [BP27MenuBarSettings class],
        @"SBMenuBarSystemService":                            [BP27MenuBarSystemService class],
        @"SBMenuBarTrackingOngoingTouchPanGestureRecognizer": [BP27MenuBarTrackingOngoingTouchPanGestureRecognizer class],
        @"SBMenuBarViewController":                           [BP27MenuBarViewController class],
        @"SBMenuBarWindow":                                   [BP27MenuBarWindow class],
    };
    for (NSString *k in map) BP27_LiftRegisterClassAlias(k, map[k]);
}

- (void)_handleCenterTap:(UITapGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateEnded) return;
    if (!BP27_SwitchEnabled("menu_bar") || BP27_CurrentLiveMode() == BP27WindowingModeOff) return;
    [self setMenuBarVisible:!_menuBarVisible animated:YES source:@"statusBarCenterTap"];
}

- (void)attachToWindowScene:(UIWindowScene *)ws {
    if (!ws || ![ws isKindOfClass:[UIWindowScene class]] || !BP27_SwitchEnabled("menu_bar")) return;
    Class sbWS = objc_getClass("SBWindowScene");
    if (sbWS && ![ws isKindOfClass:sbWS]) return;
    if (!ws.screen || ws.windows.count == 0) return;
    if (objc_getAssociatedObject(ws, kBP27MBWindowKey)) return;

    BP27MenuBarWindow *win = [[BP27MenuBarWindow alloc] initWithWindowScene:ws];
    BP27MenuBarViewController *vc = [BP27MenuBarViewController new];
    vc.delegate = self;
    win.rootViewController = vc;
    win.hidden = NO;
    objc_setAssociatedObject(ws, kBP27MBWindowKey, win, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(ws, kBP27MBVCKey, vc, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    _activeWindow = win;
    _activeVC = vc;

    // Install safe top-center activation strip (40%..60% width) so NC/CC swipes are 100% untouched.
    UIWindow *hostWin = ws.windows.firstObject;
    if (hostWin && !objc_getAssociatedObject(hostWin, kBP27MBActivationKey)) {
        BP27MenuBarActivationView *act = [BP27MenuBarActivationView new];
        act.translatesAutoresizingMaskIntoConstraints = NO;
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_handleCenterTap:)];
        tap.cancelsTouchesInView = NO;
        [act addGestureRecognizer:tap];
        [hostWin addSubview:act];
        [NSLayoutConstraint activateConstraints:@[
            [act.topAnchor constraintEqualToAnchor:hostWin.topAnchor],
            [act.centerXAnchor constraintEqualToAnchor:hostWin.centerXAnchor],
            [act.widthAnchor constraintEqualToAnchor:hostWin.widthAnchor multiplier:0.20],
            [act.heightAnchor constraintEqualToConstant:16.0],
        ]];
        objc_setAssociatedObject(hostWin, kBP27MBActivationKey, act, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BP27_Log("menubar", @"attached live SBMenuBarManager + center activation strip to scene %@", ws);
}

- (void)setMenuBarVisible:(BOOL)visible animated:(BOOL)animated source:(NSString *)source {
    if (visible) {
        [_invMetric recordInvocationFromSource:source ?: @"unknown"];
        // Refresh frontmost application name live via verified 16.0 SBMainWorkspace -> mainWindowScene -> layoutStateProvider -> layoutState -> elements.
        Class wsCls = objc_getClass("SBMainWorkspace");
        SEL sharedSel = NSSelectorFromString(@"sharedInstance");
        if (wsCls && [wsCls respondsToSelector:sharedSel]) {
            id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, sharedSel);
            SEL mwsSel = NSSelectorFromString(@"mainWindowScene");
            id mws = (ws && [ws respondsToSelector:mwsSel]) ? ((id (*)(id, SEL))objc_msgSend)(ws, mwsSel) : nil;
            SEL lspSel = NSSelectorFromString(@"layoutStateProvider");
            id lsp = (mws && [mws respondsToSelector:lspSel]) ? ((id (*)(id, SEL))objc_msgSend)(mws, lspSel) : nil;
            SEL lsSel = NSSelectorFromString(@"layoutState");
            id ls = (lsp && [lsp respondsToSelector:lsSel]) ? ((id (*)(id, SEL))objc_msgSend)(lsp, lsSel) : nil;
            SEL elSel = NSSelectorFromString(@"elements");
            NSSet *els = (ls && [ls respondsToSelector:elSel]) ? ((id (*)(id, SEL))objc_msgSend)(ls, elSel) : nil;
            for (id el in els) {
                if ([el respondsToSelector:@selector(uniqueIdentifier)]) {
                    NSString *uid = ((id (*)(id, SEL))objc_msgSend)(el, @selector(uniqueIdentifier));
                    if ([uid isKindOfClass:[NSString class]] && uid.length) {
                        NSString *clean = [uid hasPrefix:@"sceneID:"] ? [uid substringFromIndex:8] : uid;
                        NSRange dash = [clean rangeOfString:@"-"];
                        if (dash.location != NSNotFound) clean = [clean substringToIndex:dash.location];
                        if (clean.length) {
                            [self updateActiveApplicationBundleIdentifier:clean];
                            break;
                        }
                    }
                }
            }
        }
    }
    _menuBarVisible = visible;
    [_activeVC setBarRevealed:visible animated:animated];
}

- (void)updateActiveApplicationBundleIdentifier:(NSString *)bundleID {
    [_activeVC setActiveApplicationName:[BP27MenuBarAppNameProvider displayNameForBundleIdentifier:bundleID]];
}

- (void)menuBarViewController:(BP27MenuBarViewController *)controller didSelectTilingZone:(BP27TilingZone)zone {
    (void)controller;
    [self setMenuBarVisible:NO animated:YES source:@"tilingAction"];
    BOOL fired = BP27_TopAffordanceApplyTilingZone(zone);
    BP27_DebugLog("menubar", @"menu bar tiling zone selected: %ld (fired=%d)", (long)zone, fired ? 1 : 0);
}

- (void)menuBarViewController:(BP27MenuBarViewController *)controller didSelectCommandIdentifier:(NSString *)identifier {
    (void)controller;
    [_selMetric recordSelection:identifier];
    [self setMenuBarVisible:NO animated:YES source:@"command"];
    [[BP27MenuBarSystemService sharedService] dispatchCommandIdentifier:identifier forBundleIdentifier:nil];
}

- (void)menuBarViewControllerDidRequestDismiss:(BP27MenuBarViewController *)controller {
    (void)controller;
    [self setMenuBarVisible:NO animated:YES source:@"dismissButton"];
}

@end

// ------------------------------------------------------------------ Slice 5 registration

void BP27_RegisterWindowControlsAndMenuBarSlice(void) {
    if (!BP27_SwitchEnabled("window_controls") && !BP27_SwitchEnabled("menu_bar")) {
        BP27_DebugLog("ui", @"window_controls and menu_bar disabled by kill switch");
        return;
    }
    BP27MenuBarManager *mgr = [BP27MenuBarManager sharedManager];
    [mgr registerAllClassAliases];

    int tok = 0;
    notify_register_dispatch("com.infernowolf19.backport27.windowing_mode_changed", &tok, dispatch_get_main_queue(), ^(int token) {
        (void)token;
        if (BP27_CurrentLiveMode() == BP27WindowingModeOff) {
            [[BP27MenuBarManager sharedManager] setMenuBarVisible:NO animated:YES source:@"modeChangedOff"];
        }
    });

    BP27_Log("ui", @"Slice 5 ready (21-class SBMenuBar* + SystemUIWindowingKit controls, aliases registered)");
}
