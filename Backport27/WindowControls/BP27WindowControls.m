// BP27WindowControls.m - Full Objective-C port of iPadOS 27.3.1 (24C101)
// SWKWindowControlsViewController backed by BP27WindowControlsView (exact 27.3.1 springs & hover/glyph morphing)
// and SBWindowControlsWrapperView (pass-through hit-testing).

#import "Compat/BP27Compat.h"
#import "WindowControls/BP27WindowControls.h"

extern void BP27_LiftRegisterClassAlias(NSString *name27, Class targetCls) __attribute__((weak_import));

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
        // Let BP27WindowControlsView own the full 124x48 wrapper bounds so tap-to-expand
        // (41x22 -> 116x44) never clips outside its own frame or breaks hit-testing.
        _windowControlsView.frame = self.bounds;
    }
}

// Pass all touches outside the traffic-light capsule straight through to the app scene.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (!_windowControlsView || _windowControlsView.hidden || _windowControlsView.alpha <= 0.01) {
        return NO;
    }
    CGPoint local = [self convertPoint:point toView:_windowControlsView];
    BOOL hit = [_windowControlsView pointInside:local withEvent:event];
    if (hit || (point.x >= -20.0 && point.x <= 150.0 && point.y >= -20.0 && point.y <= 80.0)) {
        static CFAbsoluteTime sLastPI;
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (hit || now - sLastPI > 0.25) {
            sLastPI = now;
            BP27_DebugLog("wc", @"wrapper.pointInside (%.1f,%.1f) -> %d wf=%.0f,%.0f %.0fx%.0f sup=%@",
                     point.x, point.y, hit ? 1 : 0,
                     self.frame.origin.x, self.frame.origin.y, self.frame.size.width, self.frame.size.height,
                     self.superview ? NSStringFromClass(self.superview.class) : @"nil");
        }
    }
    return hit;
}

@end

// ------------------------------------------------------------------ BP27WindowControlsViewController

@interface BP27WindowControlsViewController ()
@property (nonatomic, strong, readwrite) BP27WindowControlsView *windowControlsView;
@end

@implementation BP27WindowControlsViewController

- (instancetype)initWithElements:(BP27WindowControlElement)elements {
    return [self initWithElements:elements placement:BP27WindowControlPlacementLeading delegate:nil];
}

- (instancetype)initWithElements:(BP27WindowControlElement)elements delegate:(id<BP27WindowControlsViewControllerDelegate>)delegate {
    return [self initWithElements:elements placement:BP27WindowControlPlacementLeading delegate:delegate];
}

- (instancetype)initWithElements:(BP27WindowControlElement)elements
                       placement:(BP27WindowControlPlacement)placement
                        delegate:(id<BP27WindowControlsViewControllerDelegate>)delegate {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _elements = elements;
        _placement = placement;
        _delegate = delegate;
        _cornerOffset = CGPointMake(12.0, 12.0);
        _supportsHoverInteractions = YES;
        if (BP27_LiftRegisterClassAlias) {
            BP27_LiftRegisterClassAlias(@"SWKWindowControlsViewController", [BP27WindowControlsViewController class]);
            BP27_LiftRegisterClassAlias(@"SBWindowControlsWrapperView", [BP27WindowControlsWrapperView class]);
        }
    }
    return self;
}

- (instancetype)initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil {
    (void)nibNameOrNil; (void)nibBundleOrNil;
    return [self initWithElements:BP27WindowControlElementAll placement:BP27WindowControlPlacementLeading delegate:nil];
}

- (void)loadView {
    _windowControlsView = [[BP27WindowControlsView alloc] initWithElements:(BP27WCElements)_elements placement:(NSUInteger)_placement];
    _windowControlsView.cornerOffset = _cornerOffset;
    _windowControlsView.supportsHoverInteractions = _supportsHoverInteractions;
    _windowControlsView.delegate = self;
    self.view = _windowControlsView;
}

- (void)setElements:(BP27WindowControlElement)elements {
    _elements = elements;
    if (_windowControlsView) _windowControlsView.elements = (BP27WCElements)elements;
}

- (void)setPlacement:(BP27WindowControlPlacement)placement {
    _placement = placement;
    if (_windowControlsView) _windowControlsView.placement = (NSUInteger)placement;
}

- (void)setCornerOffset:(CGPoint)cornerOffset {
    _cornerOffset = cornerOffset;
    if (_windowControlsView) _windowControlsView.cornerOffset = cornerOffset;
}

- (void)setSupportsHoverInteractions:(BOOL)supportsHoverInteractions {
    _supportsHoverInteractions = supportsHoverInteractions;
    if (_windowControlsView) _windowControlsView.supportsHoverInteractions = supportsHoverInteractions;
}

- (void)focus {
    [_windowControlsView setWindowFocused:YES animated:YES];
}

- (void)unfocus {
    [_windowControlsView setWindowFocused:NO animated:YES];
}

- (BOOL)isPresentingMenu {
    return _windowControlsView.isPresentingMenu;
}

- (void)dismissMenuIfPresented {
    [_windowControlsView dismissMenuIfPresented];
}

- (void)resetInteractionState {
    [_windowControlsView resetInteractionState];
}

- (void)setHighlightedIfNeeded:(BOOL)needed animated:(BOOL)animated {
    [_windowControlsView setHighlightedIfNeeded:needed animated:animated];
}

- (void)updateAdaptiveStyle:(UIUserInterfaceStyle)style adaptive:(BOOL)adaptive {
    [_windowControlsView updateAdaptiveStyle:style adaptive:adaptive];
}

- (void)transitionMenuBarControlsToPresented:(BOOL)presented animated:(BOOL)animated completion:(void (^)(void))completion {
    BP27WindowControlsInteractionState target = presented
        ? BP27WindowControlsInteractionStateExpanded
        : BP27WindowControlsInteractionStateCollapsed;
    [_windowControlsView setInteractionState:target animated:animated];
    if (completion) completion();
}

#pragma mark - BP27WindowControlsViewDelegate

- (void)windowControlsViewDidTapClose:(BP27WindowControlsView *)view {
    (void)view;
    if ([_delegate respondsToSelector:@selector(windowControlsViewControllerDidTapClose:)]) {
        [_delegate windowControlsViewControllerDidTapClose:self];
    }
}

- (void)windowControlsViewDidTapMinimize:(BP27WindowControlsView *)view {
    (void)view;
    if ([_delegate respondsToSelector:@selector(windowControlsViewControllerDidTapMinimize:)]) {
        [_delegate windowControlsViewControllerDidTapMinimize:self];
    }
}

- (void)windowControlsViewDidTapZoom:(BP27WindowControlsView *)view {
    (void)view;
    if ([_delegate respondsToSelector:@selector(windowControlsViewController:didSelectTilingZone:)]) {
        [_delegate windowControlsViewController:self didSelectTilingZone:BP27TilingZoneFullScreen];
    }
}

- (UIMenu *)contextMenuForWindowControlsView:(BP27WindowControlsView *)view {
    (void)view;
    return [self tilingMenu];
}

- (UIAction *)_tileAction:(NSString *)title symbol:(NSString *)symbol fallback:(nullable NSString *)fallback zone:(BP27TilingZone)zone {
    __weak typeof(self) weakSelf = self;
    UIImage *img = [UIImage systemImageNamed:symbol];
    if (!img && fallback) img = [UIImage systemImageNamed:fallback];
    return [UIAction actionWithTitle:title image:img identifier:nil handler:^(__kindof UIAction *action) {
        (void)action;
        __weak typeof(self) innerWeak = weakSelf;
        // Let UIContextMenuInteraction finish dismissing its dimming/portal overlay before
        // SBWorkspace commits the resize/tile transition (eliminates p44_set_lthird #037 blink;
        // p45_menu_outside proved pure menu dismissal itself has zero blink).
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.08 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            __strong typeof(innerWeak) s = innerWeak;
            if (s && [s.delegate respondsToSelector:@selector(windowControlsViewController:didSelectTilingZone:)]) {
                [s.delegate windowControlsViewController:s didSelectTilingZone:zone];
            }
        });
    }];
}

- (UIMenu *)tilingMenu {
    UIMenu *halves = [UIMenu menuWithTitle:@"Halves" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
        [self _tileAction:@"Left Half"   symbol:@"rectangle.lefthalf.filled"   fallback:nil zone:BP27TilingZoneLeftHalf],
        [self _tileAction:@"Right Half"  symbol:@"rectangle.righthalf.filled"  fallback:nil zone:BP27TilingZoneRightHalf],
        [self _tileAction:@"Top Half"    symbol:@"rectangle.tophalf.filled"    fallback:nil zone:BP27TilingZoneTopHalf],
        [self _tileAction:@"Bottom Half" symbol:@"rectangle.bottomhalf.filled" fallback:nil zone:BP27TilingZoneBottomHalf],
    ]];
    UIMenu *thirds = [UIMenu menuWithTitle:@"Thirds" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
        [self _tileAction:@"Left Third"   symbol:@"rectangle.leadingthird.inset.filled"  fallback:@"rectangle.split.3x1"           zone:BP27TilingZoneLeftThird],
        [self _tileAction:@"Center Third" symbol:@"rectangle.center.inset.filled"        fallback:@"rectangle.split.3x1"           zone:BP27TilingZoneCenterThird],
        [self _tileAction:@"Right Third"  symbol:@"rectangle.trailingthird.inset.filled" fallback:@"rectangle.split.3x1.fill"      zone:BP27TilingZoneRightThird],
    ]];
    UIMenu *quarters = [UIMenu menuWithTitle:@"Quarters" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
        [self _tileAction:@"Top Left"     symbol:@"rectangle.inset.topleft.filled"     fallback:@"rectangle.split.2x2" zone:BP27TilingZoneTopLeftQuarter],
        [self _tileAction:@"Top Right"    symbol:@"rectangle.inset.topright.filled"    fallback:@"rectangle.split.2x2" zone:BP27TilingZoneTopRightQuarter],
        [self _tileAction:@"Bottom Left"  symbol:@"rectangle.inset.bottomleft.filled"  fallback:@"rectangle.split.2x2" zone:BP27TilingZoneBottomLeftQuarter],
        [self _tileAction:@"Bottom Right" symbol:@"rectangle.inset.bottomright.filled" fallback:@"rectangle.split.2x2" zone:BP27TilingZoneBottomRightQuarter],
    ]];
    UIAction *full = _isZoomed
        ? [self _tileAction:@"Exit Full Screen"  symbol:@"arrow.down.right.and.arrow.up.left" fallback:nil zone:BP27TilingZoneFullScreen]
        : [self _tileAction:@"Enter Full Screen" symbol:@"arrow.up.left.and.arrow.down.right" fallback:nil zone:BP27TilingZoneFullScreen];
    NSMutableArray<UIMenuElement *> *items = [NSMutableArray arrayWithObjects:full, halves, thirds, quarters, nil];
    if (_supportsAddWindow) {
        __weak typeof(self) weakSelf = self;
        UIAction *addWin = [UIAction actionWithTitle:@"Add Another Window"
                                               image:[UIImage systemImageNamed:@"plus.rectangle.on.rectangle"]
                                          identifier:nil
                                             handler:^(__kindof UIAction *action) {
            (void)action;
            __strong typeof(weakSelf) s = weakSelf;
            if (s && [s.delegate respondsToSelector:@selector(windowControlsViewControllerDidTapAddWindow:)]) {
                [s.delegate windowControlsViewControllerDidTapAddWindow:s];
            }
        }];
        [items addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[addWin]]];
    }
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
