// BP27WindowControlsView.m - Faithful Objective-C port of iPadOS 27.3.1 SystemUIWindowingKit.
// Exact spring physics decoded from 24C101 (0x2bbdee0ac):
//   tapMorphSpring        : damping=0.72, response=0.30, retarget=0.016
//   hoverMorphSpring      : damping=0.72, response=0.30, retarget=0.016
//   bounceExpansionSpring : damping=0.86, response=0.15
//   bounceCollapseSpring  : damping=0.86, response=0.15
//   bounceScale           : 0.96

#import "Compat/BP27Compat.h"
#import "WindowControls/BP27WindowControlsView.h"
#import <objc/message.h>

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

// Exact tables decoded from 24C101 SystemUIWindowingKit (0x2bbdfa2f0 / 0x2bbdfa318):
//   InteractionState: 0=dim, 1=compact, 2=hover, 3=active
//   capsule width   : {41.0, 41.0, 92.0, 116.0}
//   capsule height  : {22.0, 22.0, 36.0, 44.0}
static const double kBP27WCWidthByState[4]  = { 41.0, 41.0, 92.0, 116.0 };
static const double kBP27WCHeightByState[4] = { 22.0, 22.0, 36.0,  44.0 };
static const double kBP27WCHoverTimeoutSec  = 2.5;

// Exact translation formula decoded from 24C101 0x2bbdf8058.
static CGPoint bp27_wc_state_translation(double baseW, double baseH,
                                         double curW, double curH,
                                         CGPoint cornerOffset) {
    if (baseW == curW && baseH == curH) return CGPointZero;
    double halfW = (curW - baseW) * 0.5;
    double dx = halfW - cornerOffset.x;
    double tx = (dx <= 0.0) ? (halfW * 3.0 / 5.0) : (dx + 8.0);
    double halfH = (curH - baseH) * 0.5;
    double dy = halfH - cornerOffset.y;
    double ty = (dy > 0.0) ? (dy + 8.0) : 0.0;
    double d3 = tx - cornerOffset.x;
    double d1 = ty - dy;
    if (d1 < d3) {
        return CGPointMake(tx + (d1 - d3), ty);
    }
    return CGPointMake(tx, ty + (d3 - d1));
}

// ------------------------------------------------------------------ BP27WindowControlView

@interface BP27WindowControlView ()
@property (nonatomic, strong) UIView *circleView;
@property (nonatomic, strong) UIImageView *glyphView;
@property (nonatomic) BOOL hoverActive;
@property (nonatomic) BOOL pressActive;
@property (nonatomic, strong) NSLayoutConstraint *widthConstraint;
@property (nonatomic, strong) NSLayoutConstraint *heightConstraint;
@property (nonatomic, copy, nullable) dispatch_block_t hoverTimeoutTask;
@end

@implementation BP27WindowControlView

static UIColor *bp27_dot_color(BP27WindowControlVariant v, BOOL active, BOOL dim) {
    if (!active || dim) return [UIColor colorWithWhite:0.65 alpha:dim ? 0.42 : 0.55];
    switch (v) {
        case BP27WindowControlVariantClose:    return [UIColor colorWithRed:1.00 green:0.37 blue:0.34 alpha:1.0];
        case BP27WindowControlVariantMinimize: return [UIColor colorWithRed:1.00 green:0.74 blue:0.18 alpha:1.0];
        case BP27WindowControlVariantZoom:
        case BP27WindowControlVariantUnzoom:   return [UIColor colorWithRed:0.15 green:0.79 blue:0.25 alpha:1.0];
    }
}

static NSString *bp27_dot_symbol(BP27WindowControlVariant v) {
    switch (v) {
        case BP27WindowControlVariantClose:    return @"xmark";
        case BP27WindowControlVariantMinimize: return @"minus";
        case BP27WindowControlVariantZoom:     return @"arrow.up.left.and.arrow.down.right";
        case BP27WindowControlVariantUnzoom:   return @"arrow.down.right.and.arrow.up.left";
    }
}

static NSString *bp27_dot_label(BP27WindowControlVariant v) {
    switch (v) {
        case BP27WindowControlVariantClose:    return @"Close window";
        case BP27WindowControlVariantMinimize: return @"Minimize window";
        case BP27WindowControlVariantZoom:     return @"Tile or full screen window";
        case BP27WindowControlVariantUnzoom:   return @"Exit full screen or restore window";
    }
}

- (instancetype)initWithVariant:(BP27WindowControlVariant)variant {
    self = [super initWithFrame:CGRectMake(0, 0, 9, 9)];
    if (self) {
        _variant = variant;
        _enabled = YES;
        _windowFocused = YES;
        _interactionState = BP27WindowControlsInteractionStateCompact;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        self.accessibilityLabel = bp27_dot_label(variant);

        _circleView = [[UIView alloc] initWithFrame:self.bounds];
        _circleView.userInteractionEnabled = NO;
        _circleView.backgroundColor = bp27_dot_color(variant, YES, NO);
        _circleView.layer.cornerRadius = 4.5;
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

        _widthConstraint = [self.widthAnchor constraintEqualToConstant:9.0];
        _heightConstraint = [self.heightAnchor constraintEqualToConstant:9.0];
        [NSLayoutConstraint activateConstraints:@[_widthConstraint, _heightConstraint]];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_handleTap:)];
        [self addGestureRecognizer:tap];

        if (@available(iOS 13.4, *)) {
            UIHoverGestureRecognizer *hover = [[UIHoverGestureRecognizer alloc] initWithTarget:self action:@selector(_handleHover:)];
            [self addGestureRecognizer:hover];
        }
    }
    return self;
}

- (void)setVariant:(BP27WindowControlVariant)variant {
    if (_variant == variant) return;
    _variant = variant;
    self.accessibilityLabel = bp27_dot_label(variant);
    UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:7.5 weight:UIImageSymbolWeightBold];
    _glyphView.image = [UIImage systemImageNamed:bp27_dot_symbol(variant) withConfiguration:symCfg];
    _circleView.backgroundColor = bp27_dot_color(_variant, _windowFocused && _enabled, _interactionState == BP27WindowControlsInteractionStateDim);
}

- (void)dealloc {
    if (_hoverTimeoutTask) dispatch_block_cancel(_hoverTimeoutTask);
}

- (void)_cancelHoverTimeout {
    if (_hoverTimeoutTask) {
        dispatch_block_cancel(_hoverTimeoutTask);
        _hoverTimeoutTask = nil;
    }
}

- (void)_scheduleHoverTimeout {
    [self _cancelHoverTimeout];
    __weak typeof(self) weakSelf = self;
    dispatch_block_t task = dispatch_block_create(0, ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        s.hoverTimeoutTask = nil;
        if (s.hoverActive && !s.pressActive) {
            s.hoverActive = NO;
            [s updateGlyphVisibilityAnimated:YES];
        }
    });
    _hoverTimeoutTask = task;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kBP27WCHoverTimeoutSec * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), task);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _circleView.frame = self.bounds;
    _circleView.layer.cornerRadius = self.bounds.size.height * 0.5;
    CGFloat inset = (self.bounds.size.height >= 16.0) ? 4.0 : 2.0;
    _glyphView.frame = CGRectInset(self.bounds, inset, inset);
}

- (void)setWindowFocused:(BOOL)focused {
    _windowFocused = focused;
    BOOL dim = (_interactionState == BP27WindowControlsInteractionStateDim) || !focused;
    _circleView.backgroundColor = bp27_dot_color(_variant, _enabled, dim);
}

- (void)setEnabled:(BOOL)enabled {
    _enabled = enabled;
    BOOL dim = (_interactionState == BP27WindowControlsInteractionStateDim) || !_windowFocused;
    _circleView.backgroundColor = bp27_dot_color(_variant, enabled, dim);
    self.alpha = enabled ? 1.0 : 0.45;
}

- (void)updateGlyphVisibilityAnimated:(BOOL)animated {
    BOOL expanded = (_interactionState >= BP27WindowControlsInteractionStateHover);
    BOOL dim = (_interactionState == BP27WindowControlsInteractionStateDim) || !_windowFocused;
    BOOL show = _enabled && (expanded || _hoverActive || _pressActive);
    CGFloat dot = (_interactionState == BP27WindowControlsInteractionStateActive) ? 20.0
                : (_interactionState == BP27WindowControlsInteractionStateHover)  ? 16.0
                : 9.0;
    BP27WindowControlsPrototypeSettings *st = [BP27WindowControlsPrototypeSettings sharedSettings];
    CGFloat targetAlpha = show ? 1.0 : 0.0;
    UIColor *targetColor = bp27_dot_color(_variant, _enabled, dim && !expanded);
    CGAffineTransform targetXform = _pressActive
        ? CGAffineTransformMakeScale(st.bounceScale, st.bounceScale)
        : CGAffineTransformIdentity;
    _widthConstraint.constant = dot;
    _heightConstraint.constant = dot;
    if (!animated) {
        _glyphView.alpha = targetAlpha;
        _circleView.backgroundColor = targetColor;
        _circleView.transform = targetXform;
        return;
    }
    double dur = _pressActive ? st.bounceCollapseResponse : st.bounceExpansionResponse;
    double damp = _pressActive ? st.bounceCollapseDampingRatio : st.bounceExpansionDampingRatio;
    [UIView animateWithDuration:dur delay:0.0 usingSpringWithDamping:damp initialSpringVelocity:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        [self layoutIfNeeded];
        self->_glyphView.alpha = targetAlpha;
        self->_circleView.backgroundColor = targetColor;
        self->_circleView.transform = targetXform;
    } completion:nil];
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    CGFloat dx = (_interactionState >= BP27WindowControlsInteractionStateHover) ? -7.0 : -4.0;
    CGFloat dy = (_interactionState >= BP27WindowControlsInteractionStateHover) ? -10.0 : -6.0;
    return CGRectContainsPoint(CGRectInset(self.bounds, dx, dy), point);
}

- (void)_handleTap:(UITapGestureRecognizer *)gr {
    if (gr.state == UIGestureRecognizerStateEnded && _enabled && _tapHandler) {
        BP27_DebugLog("wc", @"dot._handleTap v=%ld st=%ld", (long)_variant, (long)_interactionState);
        [self _cancelHoverTimeout];
        _tapHandler(self);
    }
}

- (void)_handleHover:(UIHoverGestureRecognizer *)gr API_AVAILABLE(ios(13.4)) {
    BOOL active = (gr.state == UIGestureRecognizerStateBegan || gr.state == UIGestureRecognizerStateChanged);
    _hoverActive = active;
    if (active) [self _scheduleHoverTimeout];
    else [self _cancelHoverTimeout];
    [self updateGlyphVisibilityAnimated:YES];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    [self _cancelHoverTimeout];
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
@property (nonatomic, strong) UIView *shadowView;
@property (nonatomic, strong) UIVisualEffectView *containerView;
@property (nonatomic, strong) UIStackView *stackView;
@property (nonatomic, strong) BP27WindowControlView *closeControl;
@property (nonatomic, strong) BP27WindowControlView *minimizeControl;
@property (nonatomic, strong) BP27WindowControlView *zoomControl;
@property (nonatomic, strong) UIContextMenuInteraction *menuInteraction;
@property (nonatomic, strong, nullable) UIHoverGestureRecognizer *hoverGR;
@property (nonatomic, strong) NSLayoutConstraint *stackLeading;
@property (nonatomic, strong) NSLayoutConstraint *stackTrailing;
@property (nonatomic, readwrite) BP27WindowControlsInteractionState lastCollapsedInteractionState;
@property (nonatomic) BOOL hasPreContextMenuState;
@property (nonatomic) BP27WindowControlsInteractionState preContextMenuLaunchInteractionState;
@property (nonatomic) BOOL presentingMenu;
@property (nonatomic) BOOL hasAppliedStyle;
@property (nonatomic) BOOL lastDarkStyle;
@property (nonatomic) NSUInteger collapseGeneration;
@property (nonatomic) NSTimeInterval lastExpandTimestamp;
@end

@implementation BP27WindowControlsView

- (instancetype)initWithElements:(BP27WCElements)elements placement:(NSUInteger)placement {
    self = [super initWithFrame:CGRectMake(0, 0, kBP27WCWidthByState[1], kBP27WCHeightByState[1])];
    if (self) {
        _elements = elements;
        _placement = placement;
        _windowFocused = YES;
        _supportsHoverInteractions = YES;
        _interactionState = BP27WindowControlsInteractionStateCompact;
        _lastCollapsedInteractionState = BP27WindowControlsInteractionStateCompact;
        _distribution = BP27HorizontalDistributionEqualSpaceBetweenItemsOnly;
        _adaptiveStyle = UIUserInterfaceStyleUnspecified;

        // Non-clipping backing shadow so the expanded frosted pill stands out cleanly on light apps.
        _shadowView = [[UIView alloc] initWithFrame:self.bounds];
        _shadowView.userInteractionEnabled = NO;
        _shadowView.backgroundColor = [UIColor clearColor];
        _shadowView.layer.shadowColor = [UIColor blackColor].CGColor;
        _shadowView.layer.shadowOffset = CGSizeMake(0.0, 2.0);
        _shadowView.layer.shadowRadius = 6.0;
        _shadowView.layer.shadowOpacity = 0.14f;
        _shadowView.layer.cornerRadius = kBP27WCHeightByState[1] * 0.5;
        [self addSubview:_shadowView];

        // Clean 16.0 material backdrop (Liquid Glass / CoreMaterial3D intentionally skipped).
        _containerView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
        _containerView.layer.cornerRadius = kBP27WCHeightByState[1] * 0.5;
        _containerView.layer.masksToBounds = YES;
        _containerView.layer.borderWidth = 0.5;
        _containerView.layer.borderColor = [[UIColor blackColor] colorWithAlphaComponent:0.14].CGColor;
        [self addSubview:_containerView];

        _stackView = [UIStackView new];
        _stackView.axis = UILayoutConstraintAxisHorizontal;
        _stackView.alignment = UIStackViewAlignmentCenter;
        _stackView.distribution = UIStackViewDistributionEqualSpacing;
        _stackView.spacing = 3.0;
        _stackView.translatesAutoresizingMaskIntoConstraints = NO;
        [_containerView.contentView addSubview:_stackView];

        _stackLeading = [_stackView.leadingAnchor constraintEqualToAnchor:_containerView.contentView.leadingAnchor constant:4.0];
        _stackTrailing = [_stackView.trailingAnchor constraintEqualToAnchor:_containerView.contentView.trailingAnchor constant:-4.0];
        [NSLayoutConstraint activateConstraints:@[
            _stackLeading,
            _stackTrailing,
            [_stackView.centerYAnchor constraintEqualToAnchor:_containerView.contentView.centerYAnchor],
        ]];

        __weak typeof(self) weakSelf = self;
        _closeControl = [[BP27WindowControlView alloc] initWithVariant:BP27WindowControlVariantClose];
        _closeControl.tapHandler = ^(BP27WindowControlView *c) {
            (void)c;
            __strong typeof(weakSelf) s = weakSelf;
            if (!s || [s _expandIfCollapsed]) return;
            [s resetInteractionState];
            if ([s.delegate respondsToSelector:@selector(windowControlsViewDidTapClose:)]) {
                [s.delegate windowControlsViewDidTapClose:s];
            }
        };
        _minimizeControl = [[BP27WindowControlView alloc] initWithVariant:BP27WindowControlVariantMinimize];
        _minimizeControl.tapHandler = ^(BP27WindowControlView *c) {
            (void)c;
            __strong typeof(weakSelf) s = weakSelf;
            if (!s || [s _expandIfCollapsed]) return;
            [s resetInteractionState];
            if ([s.delegate respondsToSelector:@selector(windowControlsViewDidTapMinimize:)]) {
                [s.delegate windowControlsViewDidTapMinimize:s];
            }
        };
        _zoomControl = [[BP27WindowControlView alloc] initWithVariant:BP27WindowControlVariantZoom];
        _zoomControl.tapHandler = ^(BP27WindowControlView *c) {
            (void)c;
            __strong typeof(weakSelf) s = weakSelf;
            if (!s || [s _expandIfCollapsed]) return;
            [s resetInteractionState];
            if ([s.delegate respondsToSelector:@selector(windowControlsViewDidTapZoom:)]) {
                [s.delegate windowControlsViewDidTapZoom:s];
            }
        };

        UITapGestureRecognizer *expandTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_handleCapsuleTap:)];
        expandTap.cancelsTouchesInView = NO;
        expandTap.delegate = self;
        [_containerView addGestureRecognizer:expandTap];

        _menuInteraction = [[UIContextMenuInteraction alloc] initWithDelegate:self];
        [self addInteraction:_menuInteraction];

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

- (void)setDistribution:(BP27HorizontalDistribution)distribution {
    _distribution = distribution;
    switch (distribution) {
        case BP27HorizontalDistributionEqualCentering:
            _stackView.distribution = UIStackViewDistributionEqualCentering;
            break;
        case BP27HorizontalDistributionSpaceEvenly:
        case BP27HorizontalDistributionSpaceAround:
            _stackView.distribution = UIStackViewDistributionFillEqually;
            break;
        case BP27HorizontalDistributionEqualSpaceBetweenItemsOnly:
        default:
            _stackView.distribution = UIStackViewDistributionEqualSpacing;
            break;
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
    NSUInteger idx = MIN((NSUInteger)_interactionState, 3UL);
    double baseW = kBP27WCWidthByState[idx];
    double baseH = kBP27WCHeightByState[idx];
    if (n < 3) {
        baseW = round(baseW * ((double)n / 3.0) + 12.0);
    }
    return CGSizeMake(baseW, baseH);
}

// Exact 24C101 0x2bbdf8058 translation offset for expanded hover/active states.
- (CGPoint)translationForInteractionState:(BP27WindowControlsInteractionState)state {
    NSUInteger idx = MIN((NSUInteger)state, 3UL);
    return bp27_wc_state_translation(kBP27WCWidthByState[1], kBP27WCHeightByState[1],
                                     kBP27WCWidthByState[idx], kBP27WCHeightByState[idx],
                                     _cornerOffset);
}

// Exact 24C101 0x2bbdf8a58 menuAttachmentPointForConfiguration:.
- (CGPoint)menuAttachmentPointForConfiguration:(UIContextMenuConfiguration *)configuration {
    (void)configuration;
    return CGPointMake(CGRectGetMidX(_containerView.frame), CGRectGetMaxY(_containerView.frame) + 6.0);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize sz = [self sizeThatFits:self.bounds.size];
    CGFloat x = (_placement == 1) ? MAX(0.0, self.bounds.size.width - sz.width) : 0.0;
    // Top-anchor inside the 48pt wrapper so compact 22pt pills don't float +13pt too low
    // onto app toolbars (e.g. Safari's sidebar toggle button).
    CGRect capFrame = CGRectMake(x, 0.0, sz.width, sz.height);
    _containerView.frame = capFrame;
    _containerView.layer.cornerRadius = sz.height * 0.5;
    _shadowView.frame = capFrame;
    _shadowView.layer.cornerRadius = sz.height * 0.5;
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    CGPoint local = [self convertPoint:point toView:_containerView];
    return CGRectContainsPoint(CGRectInset(_containerView.bounds, -6.0, -6.0), local);
}

// Exact 24C101 0x2bbdf7810 accessibilityPerformEscape.
- (BOOL)accessibilityPerformEscape {
    if (_presentingMenu) {
        [self dismissMenuIfPresented];
    } else if (_interactionState > BP27WindowControlsInteractionStateCompact) {
        [self setInteractionState:_lastCollapsedInteractionState animated:YES];
    }
    return YES;
}

- (void)setInteractionState:(BP27WindowControlsInteractionState)state animated:(BOOL)animated {
    if (state <= BP27WindowControlsInteractionStateCompact) {
        _lastCollapsedInteractionState = state;
    }
    _interactionState = state;
    _closeControl.interactionState = state;
    _minimizeControl.interactionState = state;
    _zoomControl.interactionState = state;
    BP27WindowControlsPrototypeSettings *st = [BP27WindowControlsPrototypeSettings sharedSettings];
    CGFloat padX = (state == BP27WindowControlsInteractionStateActive) ? 14.0
                 : (state == BP27WindowControlsInteractionStateHover)  ? 10.0
                 : 4.0;
    CGFloat spacing = (state == BP27WindowControlsInteractionStateActive) ? 10.0
                    : (state == BP27WindowControlsInteractionStateHover)  ? 8.0
                    : 3.0;
    BOOL useTapSpring = (state == BP27WindowControlsInteractionStateActive || _presentingMenu);
    double resp = useTapSpring ? st.tapMorphResponse : st.hoverMorphResponse;
    double damp = useTapSpring ? st.tapMorphDampingRatio : st.hoverMorphDampingRatio;
    void (^apply)(void) = ^{
        CGSize sz = [self sizeThatFits:self.bounds.size];
        CGFloat x = (self->_placement == 1) ? MAX(0.0, self.bounds.size.width - sz.width) : 0.0;
        CGRect capFrame = CGRectMake(x, 0.0, sz.width, sz.height);
        self->_containerView.frame = capFrame;
        self->_containerView.layer.cornerRadius = sz.height * 0.5;
        self->_shadowView.frame = capFrame;
        self->_shadowView.layer.cornerRadius = sz.height * 0.5;
        self->_stackLeading.constant = padX;
        self->_stackTrailing.constant = -padX;
        self->_stackView.spacing = spacing;
        self->_containerView.transform = self->_highlightedState
            ? CGAffineTransformMakeScale(1.04, 1.04)
            : CGAffineTransformIdentity;
        [self->_closeControl updateGlyphVisibilityAnimated:NO];
        [self->_minimizeControl updateGlyphVisibilityAnimated:NO];
        [self->_zoomControl updateGlyphVisibilityAnimated:NO];
        [self layoutIfNeeded];
    };
    if (!animated) {
        apply();
        return;
    }
    [UIView animateWithDuration:resp delay:0.0
         usingSpringWithDamping:damp initialSpringVelocity:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionLayoutSubviews
                     animations:apply completion:nil];
}

- (void)setWindowFocused:(BOOL)focused animated:(BOOL)animated {
    _windowFocused = focused;
    BP27WindowControlsInteractionState collapsed = focused
        ? BP27WindowControlsInteractionStateCompact
        : BP27WindowControlsInteractionStateDim;
    _lastCollapsedInteractionState = collapsed;
    void (^apply)(void) = ^{
        self->_closeControl.windowFocused = focused;
        self->_minimizeControl.windowFocused = focused;
        self->_zoomControl.windowFocused = focused;
        if (self->_interactionState <= BP27WindowControlsInteractionStateCompact) {
            self->_interactionState = collapsed;
            self->_closeControl.interactionState = collapsed;
            self->_minimizeControl.interactionState = collapsed;
            self->_zoomControl.interactionState = collapsed;
        }
    };
    if (animated) [UIView animateWithDuration:0.18 animations:apply];
    else apply();
}

// Mirrors 24C101 0x2bbded604: toggles dim (0) <-> compact (1) only when not hovered/active.
- (void)setHighlightedIfNeeded:(BOOL)highlighted animated:(BOOL)animated {
    _highlightedState = highlighted;
    if (_interactionState > BP27WindowControlsInteractionStateCompact) return;
    BP27WindowControlsInteractionState target = highlighted
        ? BP27WindowControlsInteractionStateCompact
        : BP27WindowControlsInteractionStateDim;
    if (_interactionState != target) {
        [self setInteractionState:target animated:animated];
    }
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
    _containerView.layer.borderColor = (dark
        ? [[UIColor whiteColor] colorWithAlphaComponent:0.22]
        : [[UIColor blackColor] colorWithAlphaComponent:0.14]).CGColor;
    _shadowView.layer.shadowOpacity = dark ? 0.30f : 0.14f;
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

- (void)_cancelAutoCollapse {
    _collapseGeneration++;
}

- (void)_scheduleAutoCollapse {
    NSUInteger gen = ++_collapseGeneration;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || s.collapseGeneration != gen || s.isPresentingMenu) return;
        if (s.interactionState > BP27WindowControlsInteractionStateCompact) {
            [s setInteractionState:s.lastCollapsedInteractionState animated:YES];
        }
    });
}

- (BOOL)_expandIfCollapsed {
    NSTimeInterval now = CACurrentMediaTime();
    if (_interactionState <= BP27WindowControlsInteractionStateCompact) {
        _lastExpandTimestamp = now;
        BP27_DebugLog("wc", @"expand %ld -> Active (cap=%.0f,%.0f %.0fx%.0f)",
                 (long)_interactionState,
                 _containerView.frame.origin.x, _containerView.frame.origin.y,
                 _containerView.frame.size.width, _containerView.frame.size.height);
        [self setInteractionState:BP27WindowControlsInteractionStateActive animated:YES];
        [self _scheduleAutoCollapse];
        return YES;
    }
    if (now - _lastExpandTimestamp < 0.25) {
        return YES;
    }
    [self _scheduleAutoCollapse];
    return NO;
}

- (void)_handleCapsuleTap:(UITapGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateEnded) return;
    BP27_DebugLog("wc", @"capsuleTap st=%ld dt=%.0fms", (long)_interactionState, (CACurrentMediaTime() - _lastExpandTimestamp) * 1000.0);
    if (_interactionState <= BP27WindowControlsInteractionStateCompact) {
        [self _expandIfCollapsed];
    } else if (!_presentingMenu && (CACurrentMediaTime() - _lastExpandTimestamp >= 0.25)) {
        CGPoint p = [gr locationInView:_stackView];
        BOOL hitDot = NO;
        for (UIView *dot in _stackView.arrangedSubviews) {
            if (CGRectContainsPoint(CGRectInset(dot.frame, -6.0, -8.0), p)) { hitDot = YES; break; }
        }
        if (!hitDot) {
            [self _cancelAutoCollapse];
            [self setInteractionState:_lastCollapsedInteractionState animated:YES];
        }
    }
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    (void)gestureRecognizer;
    return [otherGestureRecognizer.view isDescendantOfView:self];
}

- (void)resetInteractionState {
    [self _cancelAutoCollapse];
    if (_presentingMenu) {
        [_menuInteraction dismissMenu];
        _presentingMenu = NO;
    }
    _hasPreContextMenuState = NO;
    _interactionState = BP27WindowControlsInteractionStateCompact;
    _lastCollapsedInteractionState = BP27WindowControlsInteractionStateCompact;
    _highlightedState = NO;
    for (BP27WindowControlView *c in @[_closeControl, _minimizeControl, _zoomControl]) {
        [c _cancelHoverTimeout];
        c.hoverActive = NO;
        c.pressActive = NO;
        c.interactionState = BP27WindowControlsInteractionStateCompact;
        [c updateGlyphVisibilityAnimated:NO];
    }
    [_containerView.layer removeAllAnimations];
    _containerView.transform = CGAffineTransformIdentity;
    _stackLeading.constant = 4.0;
    _stackTrailing.constant = -4.0;
    _stackView.spacing = 3.0;
    [self setNeedsLayout];
}

// Mirrors 24C101 0x2bbdf64f8 / 0x2bbdf6780 state machine exactly:
//   Began (state == 1): if current <= compact (1), promote to hover (2).
//   Ended (state == 3): only if current == hover (2), restore lastCollapsedInteractionState.
- (void)_handleHover:(UIHoverGestureRecognizer *)gr API_AVAILABLE(ios(13.4)) {
    if (gr.state == UIGestureRecognizerStateBegan) {
        if (_interactionState <= BP27WindowControlsInteractionStateCompact) {
            [self setInteractionState:BP27WindowControlsInteractionStateHover animated:YES];
        }
    } else if (gr.state == UIGestureRecognizerStateEnded || gr.state == UIGestureRecognizerStateCancelled) {
        if (_interactionState == BP27WindowControlsInteractionStateHover) {
            [self setInteractionState:_lastCollapsedInteractionState animated:YES];
        }
    }
}

#pragma mark - UIContextMenuInteractionDelegate

- (UIContextMenuConfiguration *)contextMenuInteraction:(UIContextMenuInteraction *)interaction
                        configurationForMenuAtLocation:(CGPoint)location {
    (void)interaction;
    // In compact mode, long-pressing anywhere on the pill opens Move & Resize (+ Add Window).
    // In expanded mode, restrict long-press menu to the green Zoom control.
    if (_interactionState > BP27WindowControlsInteractionStateCompact) {
        CGPoint inZoom = [self convertPoint:location toView:_zoomControl];
        if (!CGRectContainsPoint(CGRectInset(_zoomControl.bounds, -10.0, -12.0), inZoom)) {
            return nil;
        }
    }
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

// Match stock 16.0 SBTopAffordanceDotsView (0x1c62f7b04) so the UIContextMenu presents
// upright in SpringBoard's oriented container instead of sideways in the portrait window.
- (id)_contextMenuInteraction:(UIContextMenuInteraction *)interaction
styleForMenuWithConfiguration:(UIContextMenuConfiguration *)configuration {
    SEL sel = NSSelectorFromString(@"_contextMenuInteraction:styleForMenuWithConfiguration:");
    id style = nil;
    if ([[UIControl class] instancesRespondToSelector:sel]) {
        struct objc_super sup = { self, [UIControl class] };
        style = ((id (*)(struct objc_super *, SEL, id, id))objc_msgSendSuper)(&sup, sel, interaction, configuration);
    }
    if (!style) {
        Class stCls = objc_getClass("_UIContextMenuStyle");
        if (stCls && [stCls respondsToSelector:@selector(defaultStyle)]) {
            style = ((id (*)(id, SEL))objc_msgSend)(stCls, @selector(defaultStyle));
        }
    }
    if (style) {
        // Anchor menu to the full window so short windows (e.g. Top Half) never clip Move & Resize rows.
        UIView *host = self.window ?: self.superview.superview ?: self.superview;
        SEL setCont = NSSelectorFromString(@"setContainerView:");
        SEL setEdge = NSSelectorFromString(@"setPreferredAttachmentEdge:");
        SEL setStack = NSSelectorFromString(@"setPrefersStackedHierarchy:");
        if (host && [style respondsToSelector:setCont]) {
            ((void (*)(id, SEL, id))objc_msgSend)(style, setCont, host);
        }
        if ([style respondsToSelector:setEdge]) {
            ((void (*)(id, SEL, unsigned long long))objc_msgSend)(style, setEdge, 4ULL);
        }
        if ([style respondsToSelector:setStack]) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(style, setStack, YES);
        }
    }
    return style;
}

- (UITargetedPreview *)contextMenuInteraction:(UIContextMenuInteraction *)interaction
previewForHighlightingMenuWithConfiguration:(UIContextMenuConfiguration *)configuration {
    (void)interaction; (void)configuration;
    UIPreviewParameters *params = [UIPreviewParameters new];
    params.backgroundColor = [UIColor clearColor];
    // Omit a fixed compact visiblePath: willDisplay transitions to Active (116x44), and a
    // frozen 41x22 path clips the red Close glyph mid-transition over app navbars.
    return [[UITargetedPreview alloc] initWithView:_containerView parameters:params];
}

- (void)contextMenuInteraction:(UIContextMenuInteraction *)interaction
 willDisplayMenuForConfiguration:(UIContextMenuConfiguration *)configuration
                        animator:(id<UIContextMenuInteractionAnimating>)animator {
    [super contextMenuInteraction:interaction willDisplayMenuForConfiguration:configuration animator:animator];
    _preContextMenuLaunchInteractionState = _interactionState;
    _hasPreContextMenuState = YES;
    _presentingMenu = YES;
    [self _cancelAutoCollapse];
    [self setInteractionState:BP27WindowControlsInteractionStateActive animated:YES];
}

- (void)contextMenuInteraction:(UIContextMenuInteraction *)interaction
        willEndForConfiguration:(UIContextMenuConfiguration *)configuration
                       animator:(id<UIContextMenuInteractionAnimating>)animator {
    [super contextMenuInteraction:interaction willEndForConfiguration:configuration animator:animator];
    _presentingMenu = NO;
    BP27WindowControlsInteractionState restore = _hasPreContextMenuState
        ? _preContextMenuLaunchInteractionState
        : _lastCollapsedInteractionState;
    _hasPreContextMenuState = NO;
    if (restore > BP27WindowControlsInteractionStateHover) restore = _lastCollapsedInteractionState;
    if (animator) {
        __weak typeof(self) weakSelf = self;
        [animator addCompletion:^{
            typeof(self) s = weakSelf;
            if (s && !s->_presentingMenu) [s setInteractionState:restore animated:YES];
        }];
    } else {
        [self setInteractionState:restore animated:YES];
    }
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
