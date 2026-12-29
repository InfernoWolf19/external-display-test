// BP27WindowControls.m - Objective-C reimplementation of iPadOS 27.3.1 traffic-light window controls,
// long-press tiling menu (halves / thirds / quarters / full screen), and hit-test pass-through wrapper.

#import "WindowControls/BP27WindowControls.h"

// ------------------------------------------------------------------ BP27WindowControlsWrapperView

@implementation BP27WindowControlsWrapperView

- (instancetype)initWithWindowControlsView:(UIView *)view {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _windowControlsView = view;
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        [self addSubview:view];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (_windowControlsView) {
        CGSize s = [_windowControlsView sizeThatFits:self.bounds.size];
        if (s.width <= 0.0 || s.height <= 0.0) s = CGSizeMake(68.0, 26.0);
        _windowControlsView.frame = CGRectMake(8.0, 8.0, s.width, s.height);
    }
}

// Pass all touches outside the traffic-light capsule straight through to the app scene.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (!_windowControlsView || _windowControlsView.hidden || _windowControlsView.alpha <= 0.01) {
        return NO;
    }
    CGPoint local = [self convertPoint:point toView:_windowControlsView];
    return [_windowControlsView pointInside:local withEvent:event];
}

@end

// ------------------------------------------------------------------ BP27WindowControlsViewController

@interface BP27WindowControlsViewController ()
@property (nonatomic, strong) UIVisualEffectView *capsuleView;
@property (nonatomic, strong) UIStackView *stackView;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIButton *minimizeButton;
@property (nonatomic, strong) UIButton *zoomButton;
@end

@implementation BP27WindowControlsViewController

- (instancetype)initWithElements:(BP27WindowControlElement)elements {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _elements = elements;
        _cornerOffset = CGPointMake(12.0, 12.0);
        _placement = BP27WindowControlPlacementLeading;
        _supportsHoverInteractions = YES;
    }
    return self;
}

- (instancetype)initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil {
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    if (self) {
        _elements = BP27WindowControlElementAll;
        _cornerOffset = CGPointMake(12.0, 12.0);
        _placement = BP27WindowControlPlacementLeading;
        _supportsHoverInteractions = YES;
    }
    return self;
}

- (UIButton *)_dotButtonWithColor:(UIColor *)color accessibilityLabel:(NSString *)label action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    b.backgroundColor = color;
    b.layer.cornerRadius = 6.5;
    b.layer.borderWidth = 0.5;
    b.layer.borderColor = [[UIColor blackColor] colorWithAlphaComponent:0.18].CGColor;
    b.accessibilityLabel = label;
    [b.widthAnchor constraintEqualToConstant:13.0].active = YES;
    [b.heightAnchor constraintEqualToConstant:13.0].active = YES;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)loadView {
    UIVisualEffectView *capsule = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
    capsule.layer.cornerRadius = 13.0;
    capsule.layer.masksToBounds = YES;
    capsule.layer.borderWidth = 0.5;
    capsule.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.25].CGColor;
    _capsuleView = capsule;

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.spacing = 8.0;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    _stackView = stack;

    _closeButton = [self _dotButtonWithColor:[UIColor colorWithRed:1.0 green:0.37 blue:0.34 alpha:1.0]
                          accessibilityLabel:@"Close window"
                                      action:@selector(_didTapClose)];
    _minimizeButton = [self _dotButtonWithColor:[UIColor colorWithRed:1.0 green:0.74 blue:0.18 alpha:1.0]
                             accessibilityLabel:@"Minimize window"
                                         action:@selector(_didTapMinimize)];
    _zoomButton = [self _dotButtonWithColor:[UIColor colorWithRed:0.15 green:0.79 blue:0.25 alpha:1.0]
                         accessibilityLabel:@"Tile or full screen window"
                                     action:@selector(_didTapZoom)];
    _zoomButton.menu = [self tilingMenu];
    _zoomButton.showsMenuAsPrimaryAction = NO;

    [capsule.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:capsule.contentView.leadingAnchor constant:8.0],
        [stack.trailingAnchor constraintEqualToAnchor:capsule.contentView.trailingAnchor constant:-8.0],
        [stack.topAnchor constraintEqualToAnchor:capsule.contentView.topAnchor constant:6.0],
        [stack.bottomAnchor constraintEqualToAnchor:capsule.contentView.bottomAnchor constant:-6.0],
    ]];

    self.view = capsule;
    [self _rebuildButtons];
}

- (void)_rebuildButtons {
    if (!_stackView) return;
    for (UIView *v in [_stackView.arrangedSubviews copy]) {
        [_stackView removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    if (_elements & BP27WindowControlElementClose)      [_stackView addArrangedSubview:_closeButton];
    if (_elements & BP27WindowControlElementMinimize)   [_stackView addArrangedSubview:_minimizeButton];
    if (_elements & BP27WindowControlElementFullScreen) [_stackView addArrangedSubview:_zoomButton];
}

- (void)setElements:(BP27WindowControlElement)elements {
    _elements = elements;
    [self _rebuildButtons];
}

- (void)_didTapClose {
    if ([_delegate respondsToSelector:@selector(windowControlsViewControllerDidTapClose:)]) {
        [_delegate windowControlsViewControllerDidTapClose:self];
    }
}

- (void)_didTapMinimize {
    if ([_delegate respondsToSelector:@selector(windowControlsViewControllerDidTapMinimize:)]) {
        [_delegate windowControlsViewControllerDidTapMinimize:self];
    }
}

- (void)_didTapZoom {
    if ([_delegate respondsToSelector:@selector(windowControlsViewController:didSelectTilingZone:)]) {
        [_delegate windowControlsViewController:self didSelectTilingZone:BP27TilingZoneFullScreen];
    }
}

- (UIAction *)_tileAction:(NSString *)title symbol:(NSString *)symbol zone:(BP27TilingZone)zone {
    __weak typeof(self) weakSelf = self;
    UIImage *img = [UIImage systemImageNamed:symbol];
    return [UIAction actionWithTitle:title image:img identifier:nil handler:^(__kindof UIAction *action) {
        (void)action;
        __strong typeof(weakSelf) s = weakSelf;
        if (s && [s.delegate respondsToSelector:@selector(windowControlsViewController:didSelectTilingZone:)]) {
            [s.delegate windowControlsViewController:s didSelectTilingZone:zone];
        }
    }];
}

- (UIMenu *)tilingMenu {
    UIMenu *halves = [UIMenu menuWithTitle:@"Halves" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
        [self _tileAction:@"Left Half"   symbol:@"rectangle.lefthalf.filled"   zone:BP27TilingZoneLeftHalf],
        [self _tileAction:@"Right Half"  symbol:@"rectangle.righthalf.filled"  zone:BP27TilingZoneRightHalf],
        [self _tileAction:@"Top Half"    symbol:@"rectangle.tophalf.filled"    zone:BP27TilingZoneTopHalf],
        [self _tileAction:@"Bottom Half" symbol:@"rectangle.bottomhalf.filled" zone:BP27TilingZoneBottomHalf],
    ]];
    UIMenu *thirds = [UIMenu menuWithTitle:@"Thirds" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
        [self _tileAction:@"Left Third"   symbol:@"rectangle.split.3x1" zone:BP27TilingZoneLeftThird],
        [self _tileAction:@"Center Third" symbol:@"rectangle.center.inset.filled" zone:BP27TilingZoneCenterThird],
        [self _tileAction:@"Right Third"  symbol:@"rectangle.split.3x1.fill" zone:BP27TilingZoneRightThird],
    ]];
    UIMenu *quarters = [UIMenu menuWithTitle:@"Quarters" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
        [self _tileAction:@"Top Left"     symbol:@"rectangle.split.2x2" zone:BP27TilingZoneTopLeftQuarter],
        [self _tileAction:@"Top Right"    symbol:@"rectangle.split.2x2" zone:BP27TilingZoneTopRightQuarter],
        [self _tileAction:@"Bottom Left"  symbol:@"rectangle.split.2x2" zone:BP27TilingZoneBottomLeftQuarter],
        [self _tileAction:@"Bottom Right" symbol:@"rectangle.split.2x2" zone:BP27TilingZoneBottomRightQuarter],
    ]];
    UIAction *full = [self _tileAction:@"Enter Full Screen" symbol:@"arrow.up.left.and.arrow.down.right" zone:BP27TilingZoneFullScreen];
    NSMutableArray<UIMenuElement *> *items = [NSMutableArray arrayWithObjects:full, halves, thirds, quarters, nil];
    if (_supportsMoveToDisplay) {
        __weak typeof(self) weakSelf = self;
        UIAction *move = [UIAction actionWithTitle:@"Move to Display"
                                             image:[UIImage systemImageNamed:@"display"]
                                        identifier:nil
                                           handler:^(__kindof UIAction *action) {
            (void)action;
            __strong typeof(weakSelf) s = weakSelf;
            if (s && [s.delegate respondsToSelector:@selector(windowControlsViewControllerDidTapMoveToDisplay:)]) {
                [s.delegate windowControlsViewControllerDidTapMoveToDisplay:s];
            }
        }];
        [items addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[move]]];
    }
    return [UIMenu menuWithTitle:@"Move & Resize" children:items];
}

@end
