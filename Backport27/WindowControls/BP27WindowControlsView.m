// BP27WindowControlsView.m - Faithful Objective-C port of iPadOS 27.3.1 SystemUIWindowingKit.
// Exact spring physics decoded from 24C101 (0x2bbdee0ac):
//   tapMorphSpring        : damping=0.72, response=0.30, retarget=0.016
//   hoverMorphSpring      : damping=0.72, response=0.30, retarget=0.016
//   bounceExpansionSpring : damping=0.86, response=0.15
//   bounceCollapseSpring  : damping=0.86, response=0.15
//   bounceScale           : 0.96

#import "WindowControls/BP27WindowControlsView.h"

@implementation BP27WindowControlsPrototypeSettings

+ (instancetype)sharedSettings {
    static BP27WindowControlsPrototypeSettings *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [BP27WindowControlsPrototypeSettings new];
    });
    return s;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _tapMorphDampingRatio = 0.72;
        _tapMorphResponse = 0.30;
        _tapMorphRetargetImpulse = 0.016;
        _hoverMorphDampingRatio = 0.72;
        _hoverMorphResponse = 0.30;
        _hoverMorphRetargetImpulse = 0.016;
        _bounceExpansionDampingRatio = 0.86;
        _bounceExpansionResponse = 0.15;
        _bounceCollapseDampingRatio = 0.86;
        _bounceCollapseResponse = 0.15;
        _bounceScale = 0.96;
    }
    return self;
}

@end

// ------------------------------------------------------------------ BP27WindowControlView

@interface BP27WindowControlView ()
@property (nonatomic, strong) UIView *circleView;
@property (nonatomic, strong) UIImageView *glyphView;
@property (nonatomic) BOOL hoverActive;
@property (nonatomic) BOOL pressActive;
@end

@implementation BP27WindowControlView

static UIColor *bp27_dot_color(BP27WindowControlVariant v, BOOL active) {
    if (!active) return [UIColor colorWithWhite:0.65 alpha:0.55];
    switch (v) {
        case BP27WindowControlVariantClose:    return [UIColor colorWithRed:1.00 green:0.37 blue:0.34 alpha:1.0];
        case BP27WindowControlVariantMinimize: return [UIColor colorWithRed:1.00 green:0.74 blue:0.18 alpha:1.0];
        case BP27WindowControlVariantZoom:     return [UIColor colorWithRed:0.15 green:0.79 blue:0.25 alpha:1.0];
    }
}

static NSString *bp27_dot_symbol(BP27WindowControlVariant v) {
    switch (v) {
        case BP27WindowControlVariantClose:    return @"xmark";
        case BP27WindowControlVariantMinimize: return @"minus";
        case BP27WindowControlVariantZoom:     return @"arrow.up.left.and.arrow.down.right";
    }
}

static NSString *bp27_dot_label(BP27WindowControlVariant v) {
    switch (v) {
        case BP27WindowControlVariantClose:    return @"Close window";
        case BP27WindowControlVariantMinimize: return @"Minimize window";
        case BP27WindowControlVariantZoom:     return @"Tile or full screen window";
    }
}

- (instancetype)initWithVariant:(BP27WindowControlVariant)variant {
    self = [super initWithFrame:CGRectMake(0, 0, 14, 14)];
    if (self) {
        _variant = variant;
        _enabled = YES;
        _windowFocused = YES;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        self.accessibilityLabel = bp27_dot_label(variant);

        _circleView = [[UIView alloc] initWithFrame:self.bounds];
        _circleView.userInteractionEnabled = NO;
        _circleView.backgroundColor = bp27_dot_color(variant, YES);
        _circleView.layer.cornerRadius = 7.0;
        _circleView.layer.borderWidth = 0.5;
        _circleView.layer.borderColor = [[UIColor blackColor] colorWithAlphaComponent:0.18].CGColor;
        [self addSubview:_circleView];

        UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:7.5 weight:UIImageSymbolWeightBold];
        _glyphView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:bp27_dot_symbol(variant) withConfiguration:symCfg]];
        _glyphView.tintColor = [[UIColor blackColor] colorWithAlphaComponent:0.65];
        _glyphView.contentMode = UIViewContentModeScaleAspectFit;
        _glyphView.alpha = 0.0;
        _glyphView.userInteractionEnabled = NO;
        [self addSubview:_glyphView];

        [NSLayoutConstraint activateConstraints:@[
            [self.widthAnchor constraintEqualToConstant:14.0],
            [self.heightAnchor constraintEqualToConstant:14.0],
        ]];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_handleTap:)];
        [self addGestureRecognizer:tap];

        if (@available(iOS 13.4, *)) {
            UIHoverGestureRecognizer *hover = [[UIHoverGestureRecognizer alloc] initWithTarget:self action:@selector(_handleHover:)];
            [self addGestureRecognizer:hover];
        }
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _circleView.frame = self.bounds;
    _circleView.layer.cornerRadius = self.bounds.size.height * 0.5;
    _glyphView.frame = CGRectInset(self.bounds, 2.5, 2.5);
}

- (void)setWindowFocused:(BOOL)focused {
    _windowFocused = focused;
    _circleView.backgroundColor = bp27_dot_color(_variant, focused && _enabled);
}

- (void)setEnabled:(BOOL)enabled {
    _enabled = enabled;
    _circleView.backgroundColor = bp27_dot_color(_variant, _windowFocused && enabled);
    self.alpha = enabled ? 1.0 : 0.45;
}

- (void)updateGlyphVisibilityAnimated:(BOOL)animated {
    BOOL show = _enabled && (_interactionState != BP27WindowControlsInteractionStateCollapsed || _hoverActive || _pressActive);
    BP27WindowControlsPrototypeSettings *st = [BP27WindowControlsPrototypeSettings sharedSettings];
    CGFloat targetAlpha = show ? 1.0 : 0.0;
    CGAffineTransform targetXform = _pressActive
        ? CGAffineTransformMakeScale(st.bounceScale, st.bounceScale)
        : CGAffineTransformIdentity;
    if (!animated) {
        _glyphView.alpha = targetAlpha;
        _circleView.transform = targetXform;
        return;
    }
    double dur = _pressActive ? st.bounceCollapseResponse : st.bounceExpansionResponse;
    double damp = _pressActive ? st.bounceCollapseDampingRatio : st.bounceExpansionDampingRatio;
    [UIView animateWithDuration:dur delay:0.0 usingSpringWithDamping:damp initialSpringVelocity:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self->_glyphView.alpha = targetAlpha;
        self->_circleView.transform = targetXform;
    } completion:nil];
}

- (void)_handleTap:(UITapGestureRecognizer *)gr {
    if (gr.state == UIGestureRecognizerStateEnded && _enabled && _tapHandler) {
        _tapHandler(self);
    }
}

- (void)_handleHover:(UIHoverGestureRecognizer *)gr API_AVAILABLE(ios(13.4)) {
    _hoverActive = (gr.state == UIGestureRecognizerStateBegan || gr.state == UIGestureRecognizerStateChanged);
    [self updateGlyphVisibilityAnimated:YES];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    _pressActive = YES;
    [self updateGlyphVisibilityAnimated:YES];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesEnded:touches withEvent:event];
    _pressActive = NO;
    [self updateGlyphVisibilityAnimated:YES];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesCancelled:touches withEvent:event];
    _pressActive = NO;
    [self updateGlyphVisibilityAnimated:YES];
}

@end

// ------------------------------------------------------------------ BP27WindowControlsView

@interface BP27WindowControlsView ()
@property (nonatomic, strong) UIVisualEffectView *containerView;
@property (nonatomic, strong) UIStackView *stackView;
@property (nonatomic, strong) BP27WindowControlView *closeControl;
@property (nonatomic, strong) BP27WindowControlView *minimizeControl;
@property (nonatomic, strong) BP27WindowControlView *zoomControl;
@property (nonatomic, strong) UIContextMenuInteraction *menuInteraction;
@property (nonatomic, strong, nullable) UIHoverGestureRecognizer *hoverGR;
@property (nonatomic) BOOL presentingMenu;
@property (nonatomic) BOOL hasAppliedStyle;
@property (nonatomic) BOOL lastDarkStyle;
@end

@implementation BP27WindowControlsView

- (instancetype)initWithElements:(BP27WCElements)elements placement:(NSUInteger)placement {
    self = [super initWithFrame:CGRectMake(0, 0, 72, 28)];
    if (self) {
        _elements = elements;
        _placement = placement;
        _windowFocused = YES;
        _supportsHoverInteractions = YES;
        _interactionState = BP27WindowControlsInteractionStateCollapsed;
        _adaptiveStyle = UIUserInterfaceStyleUnspecified;

        _containerView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
        _containerView.layer.cornerRadius = 14.0;
        _containerView.layer.masksToBounds = YES;
        _containerView.layer.borderWidth = 0.5;
        _containerView.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.28].CGColor;
        [self addSubview:_containerView];

        _stackView = [UIStackView new];
        _stackView.axis = UILayoutConstraintAxisHorizontal;
        _stackView.alignment = UIStackViewAlignmentCenter;
        _stackView.spacing = 7.0;
        _stackView.translatesAutoresizingMaskIntoConstraints = NO;
        [_containerView.contentView addSubview:_stackView];

        [NSLayoutConstraint activateConstraints:@[
            [_stackView.leadingAnchor constraintEqualToAnchor:_containerView.contentView.leadingAnchor constant:8.0],
            [_stackView.trailingAnchor constraintEqualToAnchor:_containerView.contentView.trailingAnchor constant:-8.0],
            [_stackView.centerYAnchor constraintEqualToAnchor:_containerView.contentView.centerYAnchor],
        ]];

        __weak typeof(self) weakSelf = self;
        _closeControl = [[BP27WindowControlView alloc] initWithVariant:BP27WindowControlVariantClose];
        _closeControl.tapHandler = ^(BP27WindowControlView *c) {
            (void)c;
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            [s resetInteractionState];
            if ([s.delegate respondsToSelector:@selector(windowControlsViewDidTapClose:)]) {
                [s.delegate windowControlsViewDidTapClose:s];
            }
        };
        _minimizeControl = [[BP27WindowControlView alloc] initWithVariant:BP27WindowControlVariantMinimize];
        _minimizeControl.tapHandler = ^(BP27WindowControlView *c) {
            (void)c;
            __strong typeof(weakSelf) s = weakSelf;
            if (s && [s.delegate respondsToSelector:@selector(windowControlsViewDidTapMinimize:)]) {
                [s.delegate windowControlsViewDidTapMinimize:s];
            }
        };
        _zoomControl = [[BP27WindowControlView alloc] initWithVariant:BP27WindowControlVariantZoom];
        _zoomControl.tapHandler = ^(BP27WindowControlView *c) {
            (void)c;
            __strong typeof(weakSelf) s = weakSelf;
            if (s && [s.delegate respondsToSelector:@selector(windowControlsViewDidTapZoom:)]) {
                [s.delegate windowControlsViewDidTapZoom:s];
            }
        };

        _menuInteraction = [[UIContextMenuInteraction alloc] initWithDelegate:self];
        [_zoomControl addInteraction:_menuInteraction];

        if (@available(iOS 13.4, *)) {
            UIHoverGestureRecognizer *hover = [[UIHoverGestureRecognizer alloc] initWithTarget:self action:@selector(_handleHover:)];
            hover.delegate = self;
            [self addGestureRecognizer:hover];
            _hoverGR = hover;
        }
        [self _rebuildStack];
        [self _applyAdaptiveColors];
    }
    return self;
}

- (void)_rebuildStack {
    for (UIView *v in [_stackView.arrangedSubviews copy]) {
        [_stackView removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    NSArray<BP27WindowControlView *> *order = (_placement == 1)
        ? @[_zoomControl, _minimizeControl, _closeControl]
        : @[_closeControl, _minimizeControl, _zoomControl];
    for (BP27WindowControlView *c in order) {
        BOOL keep = (c == _closeControl && (_elements & BP27WCElementClose)) ||
                    (c == _minimizeControl && (_elements & BP27WCElementMinimize)) ||
                    (c == _zoomControl && (_elements & BP27WCElementFullScreen));
        if (keep) [_stackView addArrangedSubview:c];
    }
    [self setNeedsLayout];
}

- (void)setElements:(BP27WCElements)elements {
    _elements = elements;
    [self _rebuildStack];
}

- (void)setPlacement:(NSUInteger)placement {
    _placement = placement;
    [self _rebuildStack];
}

- (void)setSupportsHoverInteractions:(BOOL)supportsHoverInteractions {
    _supportsHoverInteractions = supportsHoverInteractions;
    if (_hoverGR) _hoverGR.enabled = supportsHoverInteractions;
}

- (CGSize)sizeThatFits:(CGSize)size {
    (void)size;
    NSUInteger n = _stackView.arrangedSubviews.count;
    if (n == 0) return CGSizeZero;
    BOOL expanded = (_interactionState != BP27WindowControlsInteractionStateCollapsed);
    CGFloat spacing = expanded ? 8.0 : 6.0;
    CGFloat padX = expanded ? 9.0 : 7.0;
    CGFloat h = expanded ? 28.0 : 24.0;
    return CGSizeMake(padX * 2.0 + n * 14.0 + (n - 1) * spacing, h);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize sz = [self sizeThatFits:self.bounds.size];
    CGFloat x = (_placement == 1) ? MAX(0.0, self.bounds.size.width - sz.width) : 0.0;
    _containerView.frame = CGRectMake(x, (self.bounds.size.height - sz.height) * 0.5, sz.width, sz.height);
    _containerView.layer.cornerRadius = sz.height * 0.5;
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    CGPoint local = [self convertPoint:point toView:_containerView];
    return [_containerView pointInside:local withEvent:event];
}

- (void)setInteractionState:(BP27WindowControlsInteractionState)state animated:(BOOL)animated {
    _interactionState = state;
    _closeControl.interactionState = state;
    _minimizeControl.interactionState = state;
    _zoomControl.interactionState = state;
    BP27WindowControlsPrototypeSettings *st = [BP27WindowControlsPrototypeSettings sharedSettings];
    BOOL expanded = (state != BP27WindowControlsInteractionStateCollapsed);
    void (^apply)(void) = ^{
        self->_stackView.spacing = expanded ? 8.0 : 6.0;
        self->_containerView.transform = self->_highlightedState
            ? CGAffineTransformMakeScale(1.04, 1.04)
            : CGAffineTransformIdentity;
        [self layoutIfNeeded];
        [self->_closeControl updateGlyphVisibilityAnimated:NO];
        [self->_minimizeControl updateGlyphVisibilityAnimated:NO];
        [self->_zoomControl updateGlyphVisibilityAnimated:NO];
    };
    if (!animated) {
        apply();
        return;
    }
    [UIView animateWithDuration:st.hoverMorphResponse delay:0.0
         usingSpringWithDamping:st.hoverMorphDampingRatio initialSpringVelocity:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:apply completion:nil];
}

- (void)setWindowFocused:(BOOL)focused animated:(BOOL)animated {
    _windowFocused = focused;
    void (^apply)(void) = ^{
        self->_closeControl.windowFocused = focused;
        self->_minimizeControl.windowFocused = focused;
        self->_zoomControl.windowFocused = focused;
    };
    if (animated) [UIView animateWithDuration:0.18 animations:apply];
    else apply();
}

- (void)setHighlightedIfNeeded:(BOOL)highlighted animated:(BOOL)animated {
    _highlightedState = highlighted;
    [self setInteractionState:_interactionState animated:animated];
}

- (void)_applyAdaptiveColors {
    BOOL dark = (_adaptiveStyle == UIUserInterfaceStyleDark);
    if (_adaptiveStyle == UIUserInterfaceStyleUnspecified) {
        dark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    }
    // Avoid rebuilding CABackdropLayer on every layoutSubviews (fixes 120 Hz switcher/drag lag & blur artifacts).
    if (_hasAppliedStyle && _lastDarkStyle == dark) return;
    _hasAppliedStyle = YES;
    _lastDarkStyle = dark;
    _containerView.effect = [UIBlurEffect effectWithStyle:dark ? UIBlurEffectStyleSystemThinMaterialDark : UIBlurEffectStyleSystemThinMaterialLight];
    _containerView.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:dark ? 0.18 : 0.35].CGColor;
}

- (void)updateAdaptiveStyle:(UIUserInterfaceStyle)style adaptive:(BOOL)adaptive {
    (void)adaptive;
    if (_hasAppliedStyle && _adaptiveStyle == style) return;
    _adaptiveStyle = style;
    [self _applyAdaptiveColors];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (_adaptiveStyle == UIUserInterfaceStyleUnspecified) [self _applyAdaptiveColors];
}

- (void)dismissMenuIfPresented {
    if (_presentingMenu) {
        [_menuInteraction dismissMenu];
    }
}

- (void)resetInteractionState {
    if (_presentingMenu) {
        [_menuInteraction dismissMenu];
        _presentingMenu = NO;
    }
    _interactionState = BP27WindowControlsInteractionStateCollapsed;
    _highlightedState = NO;
    _closeControl.hoverActive = NO;
    _closeControl.pressActive = NO;
    _closeControl.interactionState = BP27WindowControlsInteractionStateCollapsed;
    _minimizeControl.hoverActive = NO;
    _minimizeControl.pressActive = NO;
    _minimizeControl.interactionState = BP27WindowControlsInteractionStateCollapsed;
    _zoomControl.hoverActive = NO;
    _zoomControl.pressActive = NO;
    _zoomControl.interactionState = BP27WindowControlsInteractionStateCollapsed;
    [_containerView.layer removeAllAnimations];
    _containerView.transform = CGAffineTransformIdentity;
    _stackView.spacing = 6.0;
    [_closeControl updateGlyphVisibilityAnimated:NO];
    [_minimizeControl updateGlyphVisibilityAnimated:NO];
    [_zoomControl updateGlyphVisibilityAnimated:NO];
    [self setNeedsLayout];
}

- (void)_handleHover:(UIHoverGestureRecognizer *)gr API_AVAILABLE(ios(13.4)) {
    BOOL inside = (gr.state == UIGestureRecognizerStateBegan || gr.state == UIGestureRecognizerStateChanged);
    [self setInteractionState:inside ? BP27WindowControlsInteractionStateHovered : BP27WindowControlsInteractionStateCollapsed
                     animated:YES];
}

#pragma mark - UIContextMenuInteractionDelegate

- (UIContextMenuConfiguration *)contextMenuInteraction:(UIContextMenuInteraction *)interaction
                        configurationForMenuAtLocation:(CGPoint)location {
    (void)interaction; (void)location;
    if (![_delegate respondsToSelector:@selector(contextMenuForWindowControlsView:)]) return nil;
    UIMenu *menu = [_delegate contextMenuForWindowControlsView:self];
    if (!menu) return nil;
    return [UIContextMenuConfiguration configurationWithIdentifier:@"bp27.windowcontrols.tiling"
                                                   previewProvider:nil
                                                    actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
        (void)suggested;
        return menu;
    }];
}

- (void)contextMenuInteraction:(UIContextMenuInteraction *)interaction
 willDisplayMenuForConfiguration:(UIContextMenuConfiguration *)configuration
                        animator:(id<UIContextMenuInteractionAnimating>)animator {
    [super contextMenuInteraction:interaction willDisplayMenuForConfiguration:configuration animator:animator];
    _presentingMenu = YES;
    [self setInteractionState:BP27WindowControlsInteractionStateExpanded animated:YES];
}

- (void)contextMenuInteraction:(UIContextMenuInteraction *)interaction
        willEndForConfiguration:(UIContextMenuConfiguration *)configuration
                       animator:(id<UIContextMenuInteractionAnimating>)animator {
    [super contextMenuInteraction:interaction willEndForConfiguration:configuration animator:animator];
    _presentingMenu = NO;
    [self setInteractionState:BP27WindowControlsInteractionStateCollapsed animated:YES];
}

@end

// ------------------------------------------------------------------ ContextMenuAccessoryView

@implementation BP27WindowControlsContextMenuAccessoryView
- (void)setVisible:(BOOL)visible animated:(BOOL)animated {
    _visible = visible;
    void (^apply)(void) = ^{ self.alpha = visible ? 1.0 : 0.0; };
    if (animated) [UIView animateWithDuration:0.18 animations:apply];
    else apply();
}
@end
