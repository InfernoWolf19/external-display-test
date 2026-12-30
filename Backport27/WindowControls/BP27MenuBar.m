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
    Class acCls = objc_getClass("SBApplicationController");
    SEL sharedSel = NSSelectorFromString(@"sharedInstance");
    SEL appSel = NSSelectorFromString(@"applicationWithBundleIdentifier:");
    if (acCls && [acCls respondsToSelector:sharedSel]) {
        id ac = ((id (*)(id, SEL))objc_msgSend)(acCls, sharedSel);
        if (ac && [ac respondsToSelector:appSel]) {
            id app = ((id (*)(id, SEL, id))objc_msgSend)(ac, appSel, bundleID);
            SEL dnSel = NSSelectorFromString(@"displayName");
            if (app && [app respondsToSelector:dnSel]) {
                NSString *dn = ((id (*)(id, SEL))objc_msgSend)(app, dnSel);
                if ([dn isKindOfClass:[NSString class]] && dn.length) return dn;
            }
        }
    }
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
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesEnded:touches withEvent:event];
    CGPoint p = touches.anyObject ? [touches.anyObject locationInView:self] : CGPointZero;
    BP27_DebugLog("menubar", @"activationView touchesEnded pt=(%.1f,%.1f) b=%.0fx%.0f", p.x, p.y, self.bounds.size.width, self.bounds.size.height);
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

@interface BP27MenuBarViewController (BP27DropdownInternal)
- (BOOL)hasOpenDropdown;
- (BOOL)handleSystemTapAtWindowPoint:(CGPoint)p inWindow:(UIWindow *)srcWin;
@end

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
    BOOL rev = [root isKindOfClass:[BP27MenuBarViewController class]] && ((BP27MenuBarViewController *)root).isBarRevealed;
    if (rev) {
        BP27MenuBarViewController *mbvc = (BP27MenuBarViewController *)root;
        if ([mbvc hasOpenDropdown]) {
            return YES;
        }
        if (point.y <= _activeBarHeight + self.safeAreaInsets.top + 8.0) {
            return [super pointInside:point withEvent:event];
        }
        return NO;
    }
    // Pass all touches straight through when hidden; activation uses SBSystemGestureManager
    // (0xB2702 tap / 0xB2703 swipeDown in 40%..60% x 0..24pt), matching 27.3.1 SBMenuBarManager
    // <SBSystemGestureRecognizerDelegate> and leaving NC/CC/status bar untouched.
    return NO;
}
@end

@interface BP27MenuBarViewController ()
@property (nonatomic, strong) BP27MenuBarBackgroundVariableBlurView *blurView;
@property (nonatomic, strong) BP27MenuBarBackgroundGradientView *gradientView;
@property (nonatomic, strong) BP27MenuBarHeaderContainerView *headerContainer;
@property (nonatomic, strong) UIButton *dismissButton;
@property (nonatomic, strong) UILabel *appNameLabel;
@property (nonatomic, strong) BP27MenuBarDemoMenuProvider *provider;
@property (nonatomic, copy) NSArray<UIMenu *> *cachedMenus;
@property (nonatomic, strong) UIView *dropdownBackdrop;
@property (nonatomic, strong) UIView *dropdownCard;
@property (nonatomic, strong) UIStackView *dropdownStack;
@property (nonatomic, copy) NSString *openMenuIdentifier;
@property (nonatomic, strong) NSMutableArray<UIAction *> *openMenuActions;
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
    _headerContainer.alpha = _barRevealed ? 1.0 : 0.0;
    // Add interactive header and dismiss button directly to root ABOVE _blurView
    // (never as direct subviews of UIVisualEffectView, which breaks hit-testing).
    [root addSubview:_headerContainer];

    _appNameLabel = [UILabel new];
    _appNameLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    _appNameLabel.textColor = [UIColor labelColor];
    _appNameLabel.text = _activeApplicationName;
    [_headerContainer.stackView addArrangedSubview:_appNameLabel];

    _cachedMenus = [self standardMenus];
    _openMenuActions = [NSMutableArray array];
    for (UIMenu *menu in _cachedMenus) {
        BP27MenuBarMainMenuView *btn = [BP27MenuBarMainMenuView buttonWithType:UIButtonTypeSystem];
        btn.menuIdentifier = menu.title.lowercaseString;
        [btn setTitle:menu.title forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
        [btn setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
        // Use a SpringBoard-safe anchored dropdown popover instead of UIButton.menu
        // (UIContextMenuInteraction silently drops popovers in non-key SpringBoard windows on 16.0).
        [btn addTarget:self action:@selector(_didTapMenuButton:) forControlEvents:UIControlEventTouchUpInside];
        [_headerContainer.stackView addArrangedSubview:btn];
    }

    _dismissButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_dismissButton setImage:[UIImage systemImageNamed:@"chevron.up"] forState:UIControlStateNormal];
    _dismissButton.tintColor = [UIColor secondaryLabelColor];
    _dismissButton.alpha = _barRevealed ? 1.0 : 0.0;
    [_dismissButton addTarget:self action:@selector(_didTapDismiss) forControlEvents:UIControlEventTouchUpInside];
    _dismissButton.translatesAutoresizingMaskIntoConstraints = NO;
    [root addSubview:_dismissButton];

    // Allow swiping up anywhere on the revealed bar to dismiss cleanly.
    UISwipeGestureRecognizer *swipeUp = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(_didTapDismiss)];
    swipeUp.direction = UISwipeGestureRecognizerDirectionUp;
    [_headerContainer addGestureRecognizer:swipeUp];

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
        [_headerContainer.trailingAnchor constraintLessThanOrEqualToAnchor:_dismissButton.leadingAnchor constant:-8.0],
        [_dismissButton.trailingAnchor constraintEqualToAnchor:_blurView.trailingAnchor constant:-2.0],
        [_dismissButton.centerYAnchor constraintEqualToAnchor:_blurView.centerYAnchor],
        [_dismissButton.widthAnchor constraintEqualToConstant:44.0],
        [_dismissButton.heightAnchor constraintEqualToConstant:32.0],
    ]];
    self.view = root;
}

- (BOOL)hasOpenDropdown {
    return _dropdownCard != nil;
}

- (void)_closeDropdown {
    [_dropdownCard removeFromSuperview];
    [_dropdownBackdrop removeFromSuperview];
    _dropdownCard = nil;
    _dropdownStack = nil;
    _dropdownBackdrop = nil;
    _openMenuIdentifier = nil;
    [_openMenuActions removeAllObjects];
}

- (void)_didTapDropdownItem:(UIButton *)sender {
    NSInteger idx = sender.tag;
    UIAction *act = (idx >= 0 && (NSUInteger)idx < _openMenuActions.count) ? _openMenuActions[(NSUInteger)idx] : nil;
    [self _closeDropdown];
    if (act) {
        BP27_Log("menubar", @"menu item tapped: %@", act.title);
        [act performWithSender:sender target:nil];
    }
}

- (void)_didTapMenuButton:(BP27MenuBarMainMenuView *)btn {
    if (!btn.menuIdentifier) return;
    if (_openMenuIdentifier && [_openMenuIdentifier isEqualToString:btn.menuIdentifier]) {
        [self _closeDropdown];
        return;
    }
    [self _closeDropdown];
    UIMenu *matched = nil;
    for (UIMenu *m in _cachedMenus) {
        if ([m.title.lowercaseString isEqualToString:btn.menuIdentifier]) { matched = m; break; }
    }
    if (!matched) return;
    _openMenuIdentifier = [btn.menuIdentifier copy];

    UIView *bd = [[UIView alloc] initWithFrame:self.view.bounds];
    bd.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    bd.backgroundColor = [UIColor clearColor];
    UITapGestureRecognizer *tapOut = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_closeDropdown)];
    [bd addGestureRecognizer:tapOut];
    [self.view insertSubview:bd belowSubview:_headerContainer];
    _dropdownBackdrop = bd;

    UIVisualEffectView *card = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    card.layer.cornerRadius = 12.0;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.clipsToBounds = YES;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [[UIColor labelColor] colorWithAlphaComponent:0.14].CGColor;

    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 2.0;
    stack.layoutMargins = UIEdgeInsetsMake(6.0, 6.0, 6.0, 6.0);
    stack.layoutMarginsRelativeArrangement = YES;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card.contentView addSubview:stack];

    [_openMenuActions removeAllObjects];
    NSInteger idx = 0;
    for (UIMenuElement *el in matched.children) {
        if (![el isKindOfClass:[UIAction class]]) continue;
        UIAction *act = (UIAction *)el;
        [_openMenuActions addObject:act];
        UIButton *row = [UIButton buttonWithType:UIButtonTypeSystem];
        row.tag = idx++;
        row.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
        cfg.title = act.title;
        cfg.image = act.image;
        cfg.imagePadding = 8.0;
        cfg.baseForegroundColor = [UIColor labelColor];
        cfg.contentInsets = NSDirectionalEdgeInsetsMake(6.0, 10.0, 6.0, 12.0);
        cfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *inAttrs) {
            NSMutableDictionary *d = [inAttrs mutableCopy];
            d[NSFontAttributeName] = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
            return d;
        };
        row.configuration = cfg;
        [row addTarget:self action:@selector(_didTapDropdownItem:) forControlEvents:UIControlEventTouchUpInside];
        [stack addArrangedSubview:row];
    }

    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:card.contentView.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:card.contentView.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:card.contentView.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:card.contentView.trailingAnchor],
        [stack.widthAnchor constraintGreaterThanOrEqualToConstant:196.0],
    ]];

    CGRect btnRect = [btn convertRect:btn.bounds toView:self.view];
    CGSize fit = [card.contentView systemLayoutSizeFittingSize:UILayoutFittingCompressedSize];
    CGFloat x = MAX(8.0, MIN(btnRect.origin.x - 6.0, self.view.bounds.size.width - fit.width - 8.0));
    card.frame = CGRectMake(x, 34.0, fit.width, fit.height);
    [self.view addSubview:card];
    _dropdownCard = card;
    _dropdownStack = stack;
    BP27_Log("menubar", @"opened dropdown '%@' (%ld items) at x=%.0f w=%.0f h=%.0f",
             matched.title, (long)idx, x, fit.width, fit.height);
}

- (BOOL)handleSystemTapAtWindowPoint:(CGPoint)p inWindow:(UIWindow *)srcWin {
    if (!_barRevealed || !self.view.window) return NO;
    CGPoint local = srcWin
        ? [self.view convertPoint:[srcWin convertPoint:p toWindow:self.view.window] fromView:self.view.window]
        : p;
    if (_dropdownStack && _dropdownCard) {
        for (UIView *sub in _dropdownStack.arrangedSubviews) {
            if (![sub isKindOfClass:[UIButton class]]) continue;
            CGRect r = [sub convertRect:sub.bounds toView:self.view];
            if (CGRectContainsPoint(r, local)) {
                [self _didTapDropdownItem:(UIButton *)sub];
                return YES;
            }
        }
        if (local.y > 34.0) {
            [self _closeDropdown];
            return YES;
        }
    }
    if (local.y >= 0.0 && local.y <= 34.0) {
        CGRect dbR = CGRectInset([_dismissButton convertRect:_dismissButton.bounds toView:self.view], -6.0, -4.0);
        if (CGRectContainsPoint(dbR, local)) {
            [self _didTapDismiss];
            return YES;
        }
        for (UIView *sub in _headerContainer.stackView.arrangedSubviews) {
            if (![sub isKindOfClass:[BP27MenuBarMainMenuView class]]) continue;
            CGRect bR = CGRectInset([sub convertRect:sub.bounds toView:self.view], -6.0, -6.0);
            if (CGRectContainsPoint(bR, local)) {
                [self _didTapMenuButton:(BP27MenuBarMainMenuView *)sub];
                return YES;
            }
        }
    }
    return NO;
}

- (void)_didTapDismiss {
    [self _closeDropdown];
    BP27_Log("menubar", @"dismissButton / swipeUp -> visible=0");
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
    if (!revealed) [self _closeDropdown];
    _barRevealed = revealed;
    if (!_blurView) return;
    BP27MenuBarSettings *st = [BP27MenuBarSettings sharedSettings];
    void (^apply)(void) = ^{
        CGFloat a = revealed ? 1.0 : 0.0;
        CGAffineTransform tf = revealed ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0, -10.0);
        self->_blurView.alpha = a;
        self->_gradientView.alpha = a;
        self->_headerContainer.alpha = a;
        self->_dismissButton.alpha = a;
        self->_blurView.transform = tf;
        self->_headerContainer.transform = tf;
        self->_dismissButton.transform = tf;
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

@interface BP27MenuBarManager (BP27ActiveVCInternal)
- (BP27MenuBarViewController *)activeViewController;
@end

@interface BP27MenuBarSystemGestureDelegate : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, weak) BP27MenuBarManager *manager;
@property (nonatomic, assign) CGPoint lastPoint;
@property (nonatomic, weak) UIWindow *lastWindow;
@end

static BOOL bp27_mb_can_activate_in_window(UIWindow *win) {
    Class lsCls = objc_getClass("SBLockScreenManager");
    SEL shared = NSSelectorFromString(@"sharedInstanceIfExists");
    if (lsCls && [lsCls respondsToSelector:shared]) {
        id ls = ((id (*)(id, SEL))objc_msgSend)(lsCls, shared);
        if (ls && [ls respondsToSelector:@selector(isUILocked)] &&
            ((BOOL (*)(id, SEL))objc_msgSend)(ls, @selector(isUILocked))) {
            return NO;
        }
    }
    Class csCls = objc_getClass("SBCoverSheetPresentationManager");
    if (csCls && [csCls respondsToSelector:@selector(sharedInstance)]) {
        id cs = ((id (*)(id, SEL))objc_msgSend)(csCls, @selector(sharedInstance));
        if (cs && [cs respondsToSelector:@selector(isVisible)] &&
            ((BOOL (*)(id, SEL))objc_msgSend)(cs, @selector(isVisible))) {
            return NO;
        }
    }
    Class ccCls = objc_getClass("SBControlCenterController");
    if (ccCls && [ccCls respondsToSelector:shared]) {
        id cc = ((id (*)(id, SEL))objc_msgSend)(ccCls, shared);
        if (cc && [cc respondsToSelector:@selector(isVisible)] &&
            ((BOOL (*)(id, SEL))objc_msgSend)(cc, @selector(isVisible))) {
            return NO;
        }
    }
    UIWindowScene *scene = (win && [win respondsToSelector:@selector(windowScene)]) ? win.windowScene : nil;
    if (!scene) {
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]] && s.activationState == UISceneActivationStateForegroundActive) {
                scene = (UIWindowScene *)s;
                break;
            }
        }
    }
    if (scene && [scene respondsToSelector:@selector(switcherController)]) {
        id sc = ((id (*)(id, SEL))objc_msgSend)(scene, @selector(switcherController));
        id ls = (sc && [sc respondsToSelector:@selector(layoutState)]) ? ((id (*)(id, SEL))objc_msgSend)(sc, @selector(layoutState)) : nil;
        SEL emSel = NSSelectorFromString(@"unlockedEnvironmentMode");
        if (ls && [ls respondsToSelector:emSel]) {
            long long em = ((long long (*)(id, SEL))objc_msgSend)(ls, emSel);
            if (em != 3) return NO;
        }
    }
    return YES;
}

@implementation BP27MenuBarSystemGestureDelegate
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldReceiveTouch:(UITouch *)touch {
    BP27MenuBarManager *m = self.manager;
    if (!m || !BP27_SwitchEnabled("menu_bar") || BP27_CurrentLiveMode() == BP27WindowingModeOff) return NO;
    UIWindow *win = touch.view.window;
    if (!win) return NO;
    if (!m.isMenuBarVisible && !bp27_mb_can_activate_in_window(win)) return NO;
    CGPoint p = [touch locationInView:win];
    CGFloat w = win.bounds.size.width;
    if (m.isMenuBarVisible) {
        if ([gr isKindOfClass:[UISwipeGestureRecognizer class]]) return NO;
        // When revealed, accept taps on top bar (0..34pt) or anywhere while a dropdown is open.
        BP27MenuBarViewController *vc = [m activeViewController];
        BOOL dd = vc ? [vc hasOpenDropdown] : NO;
        BOOL hit = dd || (p.y >= 0.0 && p.y <= 34.0);
        if (hit) {
            self.lastPoint = p;
            self.lastWindow = win;
        }
        return hit;
    }
    BOOL hit = (w > 100.0 && p.y >= 0.0 && p.y <= 24.0 && p.x >= w * 0.40 && p.x <= w * 0.60);
    if (hit) {
        self.lastPoint = p;
        self.lastWindow = win;
    }
    static int sLog;
    if (hit || (p.y <= 28.0 && sLog < 12)) {
        sLog++;
        BP27_DebugLog("menubar", @"sgm shouldReceive wp=(%.1f,%.1f) w=%.0f hit=%d", p.x, p.y, w, hit ? 1 : 0);
    }
    return hit;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr
shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    (void)gr; (void)other;
    return YES;
}
- (void)handleTap:(UITapGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateEnded) return;
    BP27MenuBarManager *m = self.manager;
    if (!m || !BP27_SwitchEnabled("menu_bar") || BP27_CurrentLiveMode() == BP27WindowingModeOff) return;
    if (!m.isMenuBarVisible) {
        if (!bp27_mb_can_activate_in_window(self.lastWindow)) return;
        BP27_Log("menubar", @"activation SGM tap -> visible=1");
        [m setMenuBarVisible:YES animated:YES source:@"statusBarCenterTap"];
        return;
    }
    BP27MenuBarViewController *vc = [m activeViewController];
    if (vc) {
        CGPoint p = self.lastPoint;
        UIWindow *w = self.lastWindow;
        [vc handleSystemTapAtWindowPoint:p inWindow:w];
    }
}
- (void)handleSwipeDown:(UISwipeGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateEnded) return;
    BP27MenuBarManager *m = self.manager;
    if (!m || !BP27_SwitchEnabled("menu_bar") || BP27_CurrentLiveMode() == BP27WindowingModeOff) return;
    if (m.isMenuBarVisible || !bp27_mb_can_activate_in_window(self.lastWindow)) return;
    BP27_Log("menubar", @"activation SGM centerSwipeDown -> visible=1");
    [m setMenuBarVisible:YES animated:YES source:@"statusBarCenterSwipeDown"];
}
@end

static IMP gOrigMBSGMIsTouch;
static IMP gOrigMBSGMShouldEnable;
static BP27MenuBarSystemGestureDelegate *gMBSGMDelegate;
static UITapGestureRecognizer *gMBSGMTapGR;
static UISwipeGestureRecognizer *gMBSGMSwipeGR;

static BOOL bp27_mb_sgm_isTouch(id self, SEL _cmd, unsigned long long type) {
    if (type == 0xB2702ULL || type == 0xB2703ULL) return YES;
    return gOrigMBSGMIsTouch ? ((BOOL (*)(id, SEL, unsigned long long))gOrigMBSGMIsTouch)(self, _cmd, type) : NO;
}
static BOOL bp27_mb_sgm_shouldEnable(id self, SEL _cmd, unsigned long long type) {
    if (type == 0xB2702ULL || type == 0xB2703ULL) {
        return BP27_SwitchEnabled("menu_bar") && BP27_CurrentLiveMode() != BP27WindowingModeOff;
    }
    return gOrigMBSGMShouldEnable ? ((BOOL (*)(id, SEL, unsigned long long))gOrigMBSGMShouldEnable)(self, _cmd, type) : NO;
}

static void bp27_mb_register_system_gestures(BP27MenuBarManager *mgr) {
    if (gMBSGMTapGR) return;
    Class sgmCls = objc_getClass("SBSystemGestureManager");
    SEL mdSel = NSSelectorFromString(@"mainDisplayManager");
    SEL addSel = NSSelectorFromString(@"addGestureRecognizer:withType:");
    if (!sgmCls || ![sgmCls respondsToSelector:mdSel]) return;
    if (!gOrigMBSGMIsTouch) {
        SEL itSel = NSSelectorFromString(@"_isTouchGestureWithType:");
        if (class_getInstanceMethod(sgmCls, itSel))
            BP27_ReplaceMethod(sgmCls, itSel, (IMP)bp27_mb_sgm_isTouch, "B@:Q", &gOrigMBSGMIsTouch);
        SEL seSel = NSSelectorFromString(@"shouldEnableSystemGestureWithType:");
        if (class_getInstanceMethod(sgmCls, seSel))
            BP27_ReplaceMethod(sgmCls, seSel, (IMP)bp27_mb_sgm_shouldEnable, "B@:Q", &gOrigMBSGMShouldEnable);
    }
    id sgm = ((id (*)(id, SEL))objc_msgSend)(sgmCls, mdSel);
    if (!sgm || ![sgm respondsToSelector:addSel]) return;
    gMBSGMDelegate = [BP27MenuBarSystemGestureDelegate new];
    gMBSGMDelegate.manager = mgr;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:gMBSGMDelegate action:@selector(handleTap:)];
    tap.numberOfTapsRequired = 1;
    tap.cancelsTouchesInView = NO;
    tap.delaysTouchesBegan = NO;
    tap.delegate = gMBSGMDelegate;
    ((void (*)(id, SEL, id, unsigned long long))objc_msgSend)(sgm, addSel, tap, 0xB2702ULL);
    gMBSGMTapGR = tap;
    UISwipeGestureRecognizer *sw = [[UISwipeGestureRecognizer alloc] initWithTarget:gMBSGMDelegate action:@selector(handleSwipeDown:)];
    sw.direction = UISwipeGestureRecognizerDirectionDown;
    sw.cancelsTouchesInView = NO;
    sw.delaysTouchesBegan = NO;
    sw.delegate = gMBSGMDelegate;
    ((void (*)(id, SEL, id, unsigned long long))objc_msgSend)(sgm, addSel, sw, 0xB2703ULL);
    gMBSGMSwipeGR = sw;
    BP27_Log("menubar", @"registered SBSystemGestureManager top-center gestures (0xB2702 tap, 0xB2703 swipeDown)");
}

@implementation BP27MenuBarManager {
    BOOL _menuBarVisible;
    NSTimer *_visibilityGuardTimer;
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
        int lockTok = 0;
        notify_register_dispatch("com.apple.springboard.lockstate", &lockTok, dispatch_get_main_queue(), ^(int token) {
            uint64_t state = 0;
            notify_get_state(token, &state);
            if (state != 0) {
                BP27MenuBarManager *m = [BP27MenuBarManager sharedManager];
                if (m.isMenuBarVisible) [m setMenuBarVisible:NO animated:NO source:@"lockstate"];
            }
        });
    }
    return self;
}

- (void)_bp27_visibilityGuardTick {
    if (!_menuBarVisible) {
        [_visibilityGuardTimer invalidate];
        _visibilityGuardTimer = nil;
        return;
    }
    if (!bp27_mb_can_activate_in_window(_activeWindow)) {
        [self setMenuBarVisible:NO animated:NO source:@"autoGuard"];
    }
}

- (BOOL)isMenuBarVisible { return _menuBarVisible; }
- (BOOL)menuBarUsesStatusBarCenterRegion { return YES; }
- (BP27MenuBarViewController *)activeViewController { return _activeVC; }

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
    if (!_menuBarVisible && !bp27_mb_can_activate_in_window(_activeWindow)) return;
    BOOL next = !_menuBarVisible;
    BP27_Log("menubar", @"activation statusBarCenterTap -> visible=%d", next ? 1 : 0);
    [self setMenuBarVisible:next animated:YES source:@"statusBarCenterTap"];
}

- (void)_handleCenterSwipeDown:(UISwipeGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateEnded) return;
    if (!BP27_SwitchEnabled("menu_bar") || BP27_CurrentLiveMode() == BP27WindowingModeOff) return;
    if (_menuBarVisible || !bp27_mb_can_activate_in_window(_activeWindow)) return;
    BP27_Log("menubar", @"activation statusBarCenterSwipeDown -> visible=1");
    [self setMenuBarVisible:YES animated:YES source:@"statusBarCenterSwipeDown"];
}

- (void)attachToWindowScene:(UIWindowScene *)ws {
    if (!ws || ![ws isKindOfClass:[UIWindowScene class]] || !BP27_SwitchEnabled("menu_bar")) return;
    Class sbWS = objc_getClass("SBWindowScene");
    if (sbWS && ![ws isKindOfClass:sbWS]) return;
    if (!ws.screen || ws.windows.count == 0) return;
    if (objc_getAssociatedObject(ws, kBP27MBWindowKey)) return;

    BP27MenuBarWindow *win = [[BP27MenuBarWindow alloc] initWithWindowScene:ws];
    win.frame = ws.coordinateSpace.bounds;
    win.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    BP27MenuBarViewController *vc = [BP27MenuBarViewController new];
    vc.delegate = self;
    win.rootViewController = vc;
    win.hidden = NO;

    // Install safe top-center activation strip (40%..60% width, y<=24pt) directly inside
    // BP27MenuBarWindow (windowLevel = StatusBar + 50), not ws.windows.firstObject which sits
    // buried beneath SBMainSwitcherWindow / UIStatusBarWindow.
    BP27MenuBarActivationView *act = [BP27MenuBarActivationView new];
    act.translatesAutoresizingMaskIntoConstraints = NO;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_handleCenterTap:)];
    tap.cancelsTouchesInView = NO;
    [act addGestureRecognizer:tap];
    UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(_handleCenterSwipeDown:)];
    swipe.direction = UISwipeGestureRecognizerDirectionDown;
    swipe.cancelsTouchesInView = NO;
    [act addGestureRecognizer:swipe];
    [vc.view insertSubview:act atIndex:0];
    [NSLayoutConstraint activateConstraints:@[
        [act.topAnchor constraintEqualToAnchor:vc.view.topAnchor],
        [act.centerXAnchor constraintEqualToAnchor:vc.view.centerXAnchor],
        [act.widthAnchor constraintEqualToAnchor:vc.view.widthAnchor multiplier:0.20],
        [act.heightAnchor constraintEqualToConstant:24.0],
    ]];

    objc_setAssociatedObject(ws, kBP27MBWindowKey, win, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(ws, kBP27MBVCKey, vc, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    _activeWindow = win;
    _activeVC = vc;
    bp27_mb_register_system_gestures(self);
    BP27_Log("menubar", @"attached live SBMenuBarManager + SGM center activation frame=%.0f,%.0f %.0fx%.0f lvl=%.0f scene=%@",
             win.frame.origin.x, win.frame.origin.y, win.frame.size.width, win.frame.size.height, win.windowLevel, ws);
}

- (void)setMenuBarVisible:(BOOL)visible animated:(BOOL)animated source:(NSString *)source {
    if (visible && !bp27_mb_can_activate_in_window(_activeWindow)) {
        return;
    }
    if (visible) {
        if (_activeWindow && _activeWindow.windowScene) {
            _activeWindow.frame = _activeWindow.windowScene.coordinateSpace.bounds;
        }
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
    if (visible) {
        if (!_visibilityGuardTimer) {
            _visibilityGuardTimer = [NSTimer scheduledTimerWithTimeInterval:0.12
                                                                     target:self
                                                                   selector:@selector(_bp27_visibilityGuardTick)
                                                                   userInfo:nil
                                                                    repeats:YES];
        }
    } else {
        [_visibilityGuardTimer invalidate];
        _visibilityGuardTimer = nil;
    }
    [_activeVC setBarRevealed:visible animated:animated];
}

- (void)updateActiveApplicationBundleIdentifier:(NSString *)bundleID {
    [_activeVC setActiveApplicationName:[BP27MenuBarAppNameProvider displayNameForBundleIdentifier:bundleID]];
}

- (void)menuBarViewController:(BP27MenuBarViewController *)controller didSelectTilingZone:(BP27TilingZone)zone {
    (void)controller;
    [self setMenuBarVisible:NO animated:YES source:@"tilingAction"];
    BOOL fired = BP27_TopAffordanceApplyTilingZone(zone);
    BP27_Log("menubar", @"menu bar tiling zone selected: %ld (fired=%d)", (long)zone, fired ? 1 : 0);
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
