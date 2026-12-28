// BP27MenuBar.m - Objective-C port of iPadOS 27.3.1 SBMenuBarWindow & SBMenuBarViewController.
// Uses UIVisualEffectView (clean 16.0 blur mapping without CoreMaterial3D).

#import "WindowControls/BP27MenuBar.h"
#import "Compat/BP27Compat.h"
#import "WindowControls/BP27WindowControls.h"

// ------------------------------------------------------------------ BP27MenuBarWindow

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
    if ([root isKindOfClass:[BP27MenuBarViewController class]]) {
        BP27MenuBarViewController *mb = (BP27MenuBarViewController *)root;
        if (!mb.isBarRevealed) return NO;
    }
    if (point.y > _activeBarHeight + self.safeAreaInsets.top) return NO;
    return [super pointInside:point withEvent:event];
}

@end

// ------------------------------------------------------------------ BP27MenuBarViewController

@interface BP27MenuBarViewController ()
@property (nonatomic, strong) UIVisualEffectView *barView;
@property (nonatomic, strong) UIStackView *itemsStack;
@property (nonatomic, strong) UILabel *appNameLabel;
@end

@implementation BP27MenuBarViewController

- (instancetype)initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil {
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    if (self) {
        _activeApplicationName = @"App";
        _barRevealed = NO;
    }
    return self;
}

- (void)loadView {
    UIView *root = [[UIView alloc] initWithFrame:CGRectZero];
    root.backgroundColor = [UIColor clearColor];
    root.opaque = NO;

    UIVisualEffectView *bar = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial]];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    bar.alpha = _barRevealed ? 1.0 : 0.0;
    _barView = bar;

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.spacing = 14.0;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    _itemsStack = stack;

    UILabel *appLabel = [[UILabel alloc] init];
    appLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    appLabel.textColor = [UIColor labelColor];
    appLabel.text = _activeApplicationName;
    _appNameLabel = appLabel;
    [stack addArrangedSubview:appLabel];

    for (UIMenu *menu in [self standardMenus]) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
        [btn setTitle:menu.title forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
        [btn setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
        btn.menu = menu;
        btn.showsMenuAsPrimaryAction = YES;
        [stack addArrangedSubview:btn];
    }

    [bar.contentView addSubview:stack];
    [root addSubview:bar];

    [NSLayoutConstraint activateConstraints:@[
        [bar.topAnchor constraintEqualToAnchor:root.topAnchor],
        [bar.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [bar.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [bar.heightAnchor constraintEqualToConstant:32.0],
        [stack.leadingAnchor constraintEqualToAnchor:bar.contentView.leadingAnchor constant:16.0],
        [stack.centerYAnchor constraintEqualToAnchor:bar.contentView.centerYAnchor],
    ]];

    self.view = root;
}

- (void)setActiveApplicationName:(NSString *)activeApplicationName {
    _activeApplicationName = [activeApplicationName copy] ?: @"App";
    if (_appNameLabel) _appNameLabel.text = _activeApplicationName;
}

- (void)setBarRevealed:(BOOL)revealed animated:(BOOL)animated {
    _barRevealed = revealed;
    if (!_barView) return;
    void (^apply)(void) = ^{
        self->_barView.alpha = revealed ? 1.0 : 0.0;
    };
    if (animated) {
        [UIView animateWithDuration:0.18 delay:0.0 options:UIViewAnimationOptionCurveEaseInOut animations:apply completion:nil];
    } else {
        apply();
    }
}

- (UIAction *)_cmdAction:(NSString *)title identifier:(NSString *)ident symbol:(NSString *)symbol {
    __weak typeof(self) weakSelf = self;
    return [UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:ident handler:^(__kindof UIAction *action) {
        (void)action;
        __strong typeof(weakSelf) s = weakSelf;
        if (s && [s.delegate respondsToSelector:@selector(menuBarViewController:didSelectCommandIdentifier:)]) {
            [s.delegate menuBarViewController:s didSelectCommandIdentifier:ident];
        }
    }];
}

- (UIAction *)_tileAction:(NSString *)title symbol:(NSString *)symbol zone:(BP27TilingZone)zone {
    __weak typeof(self) weakSelf = self;
    return [UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:nil handler:^(__kindof UIAction *action) {
        (void)action;
        __strong typeof(weakSelf) s = weakSelf;
        if (s && [s.delegate respondsToSelector:@selector(menuBarViewController:didSelectTilingZone:)]) {
            [s.delegate menuBarViewController:s didSelectTilingZone:zone];
        }
    }];
}

- (NSArray<UIMenu *> *)standardMenus {
    UIMenu *file = [UIMenu menuWithTitle:@"File" children:@[
        [self _cmdAction:@"New Window"   identifier:@"file.newWindow" symbol:@"plus.rectangle"],
        [self _cmdAction:@"Close Window" identifier:@"file.close"     symbol:@"xmark"],
    ]];
    UIMenu *edit = [UIMenu menuWithTitle:@"Edit" children:@[
        [self _cmdAction:@"Undo"  identifier:@"edit.undo"  symbol:@"arrow.uturn.backward"],
        [self _cmdAction:@"Redo"  identifier:@"edit.redo"  symbol:@"arrow.uturn.forward"],
        [self _cmdAction:@"Copy"  identifier:@"edit.copy"  symbol:@"doc.on.doc"],
        [self _cmdAction:@"Paste" identifier:@"edit.paste" symbol:@"doc.on.clipboard"],
    ]];
    UIMenu *view = [UIMenu menuWithTitle:@"View" children:@[
        [self _tileAction:@"Enter Full Screen" symbol:@"arrow.up.left.and.arrow.down.right" zone:BP27TilingZoneFullScreen],
    ]];
    UIMenu *window = [UIMenu menuWithTitle:@"Window" children:@[
        [self _tileAction:@"Left Half"     symbol:@"rectangle.lefthalf.filled"   zone:BP27TilingZoneLeftHalf],
        [self _tileAction:@"Right Half"    symbol:@"rectangle.righthalf.filled"  zone:BP27TilingZoneRightHalf],
        [self _tileAction:@"Top Half"      symbol:@"rectangle.tophalf.filled"    zone:BP27TilingZoneTopHalf],
        [self _tileAction:@"Bottom Half"   symbol:@"rectangle.bottomhalf.filled" zone:BP27TilingZoneBottomHalf],
        [self _tileAction:@"Left Third"    symbol:@"rectangle.split.3x1"         zone:BP27TilingZoneLeftThird],
        [self _tileAction:@"Center Third"  symbol:@"rectangle.center.inset.filled" zone:BP27TilingZoneCenterThird],
        [self _tileAction:@"Right Third"   symbol:@"rectangle.split.3x1.fill"    zone:BP27TilingZoneRightThird],
    ]];
    UIMenu *help = [UIMenu menuWithTitle:@"Help" children:@[
        [self _cmdAction:@"Search Commands…" identifier:@"help.search" symbol:@"magnifyingglass"],
    ]];
    return @[file, edit, view, window, help];
}

@end

// ------------------------------------------------------------------ Slice 5 registration

void BP27_RegisterWindowControlsAndMenuBarSlice(void) {
    if (!BP27_SwitchEnabled("window_controls") && !BP27_SwitchEnabled("menu_bar")) {
        BP27_DebugLog("ui", @"window_controls and menu_bar disabled by kill switch");
        return;
    }
    BP27_Log("ui", @"Slice 5 ready (controls=%s, menubar=%s)",
             class_getName([BP27WindowControlsViewController class]),
             class_getName([BP27MenuBarViewController class]));
}
