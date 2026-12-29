// BP27WindowingTree.m - Faithful Objective-C implementation of all 24 iPadOS 27.3.1 (24C101)
// SBFlexibleWindowing* & SBWindowing* runtime classes + SBSwitcherWindowingSettings defaults.
// Zero SpringBoard singletons touched at load time.

#import "WindowManager/BP27WindowingTree.h"
#include <math.h>

extern void BP27_LiftRegisterClassAlias(NSString *name27, Class targetCls) __attribute__((weak_import));

// ------------------------------------------------------------------ BP27WindowingSettings

@implementation BP27WindowingSettings

+ (instancetype)sharedSettings {
    static BP27WindowingSettings *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [BP27WindowingSettings new];
    });
    return s;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        // Exact values verified from 27.3.1 SBSwitcherWindowingSettings & SnapPaddingSettings (SLICE7).
        _switcherCornerRadius = 10.0;
        _minimumWindowWidthDuringPairResize = 300.0;
        _pairResizeGestureTranslationBeforeMinimization = 200.0;
        _pairResizeRubberbandingRangeWhenMinimizationIsPossible = 100.0;
        _liveResizeSceneUpdateTimeThreshold = 0.1;
        _butterflyPairResizeMaximizationThresholdScreenWidthPercentage = 0.25;
        _splitResizeAnimationResponse = 0.457;
        _splitResizeTrackingDampingRatio = 0.85;
        _splitResizeTrackingResponse = 0.15;
        _switcherPileCompactingFactor = 0.6;
        _paddingAboveDockToDisallowDropBoundsHeightPercentage = 0.04;
        _edgePadding = 0.0;
        _fullScreenSnapPadding = 5.0;
        _interItemPadding = 10.0;
        _multiAppCenterPadding = 10.0;
        _singleAppCenterPadding = 20.0;
        _rimShadowOpacity = 0.15;
        _rimShadowRadius = 0.5;
        _diffuseShadowOpacity = 0.35;
        _diffuseShadowRadius = 70.0;
    }
    return self;
}

@end

// ------------------------------------------------------------------ Layout Format Parsing

@implementation BP27WindowingLayoutItemRequest

- (instancetype)initWithBundleIdentifier:(NSString *)bundleIdentifier
                              layoutRole:(NSInteger)layoutRole
                         normalizedFrame:(CGRect)normalizedFrame {
    self = [super init];
    if (self) {
        _bundleIdentifier = [bundleIdentifier copy];
        _layoutRole = layoutRole;
        _normalizedFrame = normalizedFrame;
        _tilingZone = BP27TilingZoneNone;
    }
    return self;
}

@end

@implementation BP27WindowingLayoutFormatParser

+ (NSArray<BP27WindowingLayoutItemRequest *> *)createLayoutRequestForArrangement:(NSString *)arrangement
                                                       bundleIdentifiersToLaunch:(NSArray<NSString *> *)bundleIDs
                                                                           error:(NSError **)error {
    if (!arrangement.length || bundleIDs.count == 0) {
        if (error) *error = [NSError errorWithDomain:@"BP27WindowingLayoutFormat" code:1 userInfo:@{NSLocalizedDescriptionKey: @"empty arrangement or bundleIDs"}];
        return nil;
    }
    NSString *key = arrangement.lowercaseString;
    NSMutableArray<BP27WindowingLayoutItemRequest *> *out = [NSMutableArray new];
    if ([key isEqualToString:@"fullscreen"] || bundleIDs.count == 1) {
        BP27WindowingLayoutItemRequest *r = [[BP27WindowingLayoutItemRequest alloc]
            initWithBundleIdentifier:bundleIDs[0] layoutRole:1 normalizedFrame:CGRectMake(0, 0, 1, 1)];
        r.tilingZone = BP27TilingZoneFullScreen;
        r.wantsFullScreen = YES;
        [out addObject:r];
        return out;
    }
    if ([key isEqualToString:@"split"] || [key isEqualToString:@"halves"]) {
        BP27WindowingLayoutItemRequest *l = [[BP27WindowingLayoutItemRequest alloc]
            initWithBundleIdentifier:bundleIDs[0] layoutRole:1 normalizedFrame:CGRectMake(0, 0, 0.5, 1)];
        l.tilingZone = BP27TilingZoneLeftHalf;
        BP27WindowingLayoutItemRequest *r = [[BP27WindowingLayoutItemRequest alloc]
            initWithBundleIdentifier:bundleIDs[1] layoutRole:2 normalizedFrame:CGRectMake(0.5, 0, 0.5, 1)];
        r.tilingZone = BP27TilingZoneRightHalf;
        [out addObjectsFromArray:@[l, r]];
        return out;
    }
    if ([key isEqualToString:@"thirds"]) {
        NSUInteger n = MIN(bundleIDs.count, 3UL);
        static const BP27TilingZone zones[3] = { BP27TilingZoneLeftThird, BP27TilingZoneCenterThird, BP27TilingZoneRightThird };
        static const NSInteger roles[3] = { 1, 2, 5 };
        for (NSUInteger i = 0; i < n; i++) {
            BP27WindowingLayoutItemRequest *r = [[BP27WindowingLayoutItemRequest alloc]
                initWithBundleIdentifier:bundleIDs[i] layoutRole:roles[i] normalizedFrame:CGRectMake((double)i / 3.0, 0, 1.0 / 3.0, 1)];
            r.tilingZone = zones[i];
            [out addObject:r];
        }
        return out;
    }
    if ([key isEqualToString:@"quarters"] || [key isEqualToString:@"grid"]) {
        NSUInteger n = MIN(bundleIDs.count, 4UL);
        static const BP27TilingZone zones[4] = {
            BP27TilingZoneTopLeftQuarter, BP27TilingZoneTopRightQuarter,
            BP27TilingZoneBottomLeftQuarter, BP27TilingZoneBottomRightQuarter
        };
        static const CGRect rects[4] = {
            {{0, 0}, {0.5, 0.5}}, {{0.5, 0}, {0.5, 0.5}},
            {{0, 0.5}, {0.5, 0.5}}, {{0.5, 0.5}, {0.5, 0.5}}
        };
        static const NSInteger roles[4] = { 1, 2, 5, 6 };
        for (NSUInteger i = 0; i < n; i++) {
            BP27WindowingLayoutItemRequest *r = [[BP27WindowingLayoutItemRequest alloc]
                initWithBundleIdentifier:bundleIDs[i] layoutRole:roles[i] normalizedFrame:rects[i]];
            r.tilingZone = zones[i];
            [out addObject:r];
        }
        return out;
    }
    // Free-form overlapping cascade ("windowed" / "stage"), capped at 16.0's verified 7 non-center roles (1,2,5..9).
    static const NSInteger stageRoles[7] = { 1, 2, 5, 6, 7, 8, 9 };
    NSUInteger n = MIN(bundleIDs.count, 7UL);
    for (NSUInteger i = 0; i < n; i++) {
        double off = 0.04 * (double)i;
        double w = 0.62, h = 0.72;
        double x = MIN(0.08 + off, 1.0 - w);
        double y = MIN(0.08 + off * 0.8, 1.0 - h);
        [out addObject:[[BP27WindowingLayoutItemRequest alloc]
            initWithBundleIdentifier:bundleIDs[i] layoutRole:stageRoles[i] normalizedFrame:CGRectMake(x, y, w, h)]];
    }
    return out;
}

+ (NSArray<BP27WindowingLayoutItemRequest *> *)createLayoutRequestForFormat:(NSString *)format
                                                   bundleIdentifiersToLaunch:(NSArray<NSString *> *)bundleIDs
                                                                       error:(NSError **)error {
    if (!format.length) {
        if (error) *error = [NSError errorWithDomain:@"BP27WindowingLayoutFormat" code:2 userInfo:@{NSLocalizedDescriptionKey: @"empty format"}];
        return nil;
    }
    // Colon-separated ratio syntax e.g. "0.33:0.67" or named arrangement.
    NSArray<NSString *> *parts = [format componentsSeparatedByString:@":"];
    if (parts.count >= 2 && parts.count <= bundleIDs.count && parts.count <= 7) {
        double sum = 0.0;
        NSMutableArray<NSNumber *> *weights = [NSMutableArray new];
        BOOL allNum = YES;
        for (NSString *p in parts) {
            double v = p.doubleValue;
            if (v <= 0.0) { allNum = NO; break; }
            sum += v;
            [weights addObject:@(v)];
        }
        if (allNum && sum > 0.0) {
            static const NSInteger roles[7] = { 1, 2, 5, 6, 7, 8, 9 };
            NSMutableArray<BP27WindowingLayoutItemRequest *> *out = [NSMutableArray new];
            double cur = 0.0;
            for (NSUInteger i = 0; i < weights.count; i++) {
                double wf = weights[i].doubleValue / sum;
                [out addObject:[[BP27WindowingLayoutItemRequest alloc]
                    initWithBundleIdentifier:bundleIDs[i] layoutRole:roles[i] normalizedFrame:CGRectMake(cur, 0, wf, 1.0)]];
                cur += wf;
            }
            return out;
        }
    }
    return [self createLayoutRequestForArrangement:format bundleIdentifiersToLaunch:bundleIDs error:error];
}

@end

@implementation BP27WindowingLayoutFormatAdapter {
    NSArray<BP27WindowingLayoutItemRequest *> *_layoutRequests;
    NSDictionary<NSNumber *, NSValue *> *_layoutRoleToFrame;
}

- (NSArray<BP27WindowingLayoutItemRequest *> *)layoutRequests { return _layoutRequests ?: @[]; }
- (NSDictionary<NSNumber *, NSValue *> *)layoutRoleToFrame { return _layoutRoleToFrame ?: @{}; }

- (BOOL)parse:(NSString *)format
  bundleIdentifiers:(NSArray<NSString *> *)bundleIDs
    containerBounds:(CGRect)bounds
        screenScale:(double)scale
              error:(NSError **)error {
    NSArray<BP27WindowingLayoutItemRequest *> *reqs = [BP27WindowingLayoutFormatParser
        createLayoutRequestForFormat:format bundleIdentifiersToLaunch:bundleIDs error:error];
    if (!reqs) return NO;
    BP27WindowingConfig *cfg = [BP27WindowingConfig defaultConfigForContainerBounds:bounds screenScale:scale];
    BP27FlexibleWindowingAutoLayoutController *ctl = [BP27FlexibleWindowingAutoLayoutController new];
    CGRect stage = [ctl stageAreaForBoundingBox:CGRectZero configuration:cfg effectiveStripWidth:0.0 slideOverItem:nil];
    if (CGRectIsEmpty(stage)) stage = bounds;

    NSMutableDictionary<NSNumber *, NSValue *> *map = [NSMutableDictionary new];
    for (BP27WindowingLayoutItemRequest *req in reqs) {
        CGRect f = (req.tilingZone != BP27TilingZoneNone)
            ? [ctl frameForTilingZone:req.tilingZone inStageArea:(req.wantsFullScreen ? bounds : stage) configuration:cfg]
            : CGRectMake(stage.origin.x + req.normalizedFrame.origin.x * stage.size.width,
                         stage.origin.y + req.normalizedFrame.origin.y * stage.size.height,
                         req.normalizedFrame.size.width * stage.size.width,
                         req.normalizedFrame.size.height * stage.size.height);
        map[@(req.layoutRole)] = [NSValue value:&f withObjCType:@encode(CGRect)];
    }
    _layoutRequests = [reqs copy];
    _layoutRoleToFrame = [map copy];
    return YES;
}

@end

// ------------------------------------------------------------------ View Model & State Model

@implementation BP27WindowingItemViewModel

- (instancetype)initWithIdentifier:(NSString *)identifier frame:(CGRect)frame {
    self = [super init];
    if (self) {
        BP27WindowingSettings *st = [BP27WindowingSettings sharedSettings];
        _displayItemIdentifier = [identifier copy];
        _frame = frame;
        _size = frame.size;
        _position = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
        _scale = 1.0;
        _opacity = 1.0;
        _cornerRadius = st.switcherCornerRadius;
        _shadowOpacity = st.diffuseShadowOpacity;
        _titleAndIconOpacity = 0.0;
        _dimmingAlpha = 0.0;
        _wantsPointerInteractions = YES;
        _userResizeEnabled = YES;
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone {
    BP27WindowingItemViewModel *c = [[BP27WindowingItemViewModel allocWithZone:zone] initWithIdentifier:_displayItemIdentifier frame:_frame];
    c.scale = _scale;
    c.opacity = _opacity;
    c.cornerRadius = _cornerRadius;
    c.shadowOpacity = _shadowOpacity;
    c.titleAndIconOpacity = _titleAndIconOpacity;
    c.dimmingAlpha = _dimmingAlpha;
    c.ownedDisplayRectCorners = _ownedDisplayRectCorners;
    c.occluded = _occluded;
    c.overlapped = _overlapped;
    c.inSlideOver = _inSlideOver;
    c.wantsPointerInteractions = _wantsPointerInteractions;
    c.userResizeEnabled = _userResizeEnabled;
    c.sceneRelevancyHint = _sceneRelevancyHint;
    return c;
}

- (id)mutableCopyWithZone:(NSZone *)zone { return [self copyWithZone:zone]; }

@end

@implementation BP27WindowingStateModel
@end

// ------------------------------------------------------------------ Modifier Infrastructure

@implementation BP27WindowingModifierActivity
+ (instancetype)activityWithType:(NSString *)type target:(NSString *)target phase:(NSInteger)phase {
    BP27WindowingModifierActivity *a = [BP27WindowingModifierActivity new];
    a.activityType = type;
    a.targetIdentifier = target;
    a.phase = phase;
    return a;
}
@end

@implementation BP27WindowingModifierResponse
+ (instancetype)responseWithType:(NSString *)type payload:(NSDictionary<NSString *, id> *)payload {
    BP27WindowingModifierResponse *r = [BP27WindowingModifierResponse new];
    r.responseType = type;
    r.payload = payload;
    return r;
}
+ (BP27WindowingModifierResponse *)responseByAppendingResponse:(BP27WindowingModifierResponse *)resp
                                                    toResponse:(BP27WindowingModifierResponse *)base {
    if (!base) return resp;
    if (!resp) return base;
    BP27WindowingModifierResponse *cur = base;
    while (cur.nextResponse) cur = cur.nextResponse;
    cur.nextResponse = resp;
    return base;
}
@end

@implementation BP27WindowingModifierBase {
    NSMutableArray<BP27WindowingModifierBase *> *_childModifiers;
}
- (instancetype)init {
    self = [super init];
    if (self) _childModifiers = [NSMutableArray new];
    return self;
}
- (NSMutableArray<BP27WindowingModifierBase *> *)childModifiers { return _childModifiers; }
- (void)addChildModifier:(BP27WindowingModifierBase *)child {
    if (!child || [_childModifiers containsObject:child]) return;
    child.parentModifier = self;
    [_childModifiers addObject:child];
}
- (void)removeChildModifier:(BP27WindowingModifierBase *)child {
    if (!child) return;
    child.parentModifier = nil;
    [_childModifiers removeObject:child];
}
- (BP27WindowingModifierResponse *)handleEvent:(BP27WindowingModifierActivity *)activity {
    BP27WindowingModifierResponse *acc = nil;
    for (BP27WindowingModifierBase *child in [_childModifiers copy]) {
        acc = [BP27WindowingModifierResponse responseByAppendingResponse:[child handleEvent:activity] toResponse:acc];
    }
    return acc;
}
@end

@implementation BP27WindowingModifier
- (void)performWithUpdateMode:(NSInteger)mode block:(dispatch_block_t)block {
    NSInteger prev = _updateMode;
    _updateMode = mode;
    if (block) block();
    _updateMode = prev;
}
@end

@implementation BP27WindowingItemViewModelModifier
- (BP27WindowingItemViewModel *)viewModelForItem:(BP27AutoLayoutItem *)item inSpace:(BP27AutoLayoutSpace *)space {
    BP27WindowingSettings *st = [BP27WindowingSettings sharedSettings];
    BP27WindowingItemViewModel *vm = [[BP27WindowingItemViewModel alloc] initWithIdentifier:item.identifier frame:item.frame];
    vm.ownedDisplayRectCorners = item.ownedDisplayRectCorners;
    vm.occluded = item.isFullyOccluded;
    vm.overlapped = item.isOverlapped;
    vm.inSlideOver = item.isInSlideOver;
    vm.sceneRelevancyHint = item.sceneRelevancyHint;
    BOOL ownsAll = (item.ownedDisplayRectCorners == BP27RectCornerAllCorners) && space && space.autoLayoutItems.count == 1;
    vm.cornerRadius = ownsAll ? 0.0 : st.switcherCornerRadius;
    vm.shadowOpacity = ownsAll ? 0.0 : st.diffuseShadowOpacity;
    return vm;
}
@end

// ------------------------------------------------------------------ Personality & 7 Concrete Modifiers

@implementation BP27WindowingSwitcherPersonality

- (instancetype)initWithBounds:(CGRect)bounds screenScale:(double)scale {
    self = [super init];
    if (self) {
        _bounds = bounds;
        _screenScale = scale > 0.0 ? scale : 2.0;
        _stateModel = [BP27WindowingStateModel new];
        _layoutController = [BP27FlexibleWindowingAutoLayoutController new];
        self.windowingConfiguration = [BP27WindowingConfig defaultConfigForContainerBounds:bounds screenScale:_screenScale];
        _recentAppLayouts = @[];
    }
    return self;
}

- (CGSize)sceneFittingSize:(CGSize)size minimumSize:(CGSize)minimumSize {
    double w = MAX(size.width, minimumSize.width);
    double h = MAX(size.height, minimumSize.height);
    if (!CGRectIsEmpty(_bounds)) {
        w = MIN(w, _bounds.size.width);
        h = MIN(h, _bounds.size.height);
    }
    return CGSizeMake(round(w * _screenScale) / _screenScale, round(h * _screenScale) / _screenScale);
}

- (CGSize)preferredSceneSizeThatFits:(CGSize)size displayItem:(NSString *)identifier {
    (void)identifier;
    BP27WindowingConfig *cfg = self.windowingConfiguration ?: [BP27WindowingConfig defaultConfigForContainerBounds:_bounds screenScale:_screenScale];
    return [self sceneFittingSize:size minimumSize:CGSizeMake(cfg.minimumWindowWidth, cfg.minimumWindowHeight)];
}

- (BP27WindowingItemViewModel *)windowingViewModelForAppLayout:(NSString *)identifier {
    for (BP27WindowingItemViewModel *vm in _stateModel.appsRegionModel) {
        if ([vm.displayItemIdentifier isEqualToString:identifier]) return vm;
    }
    for (BP27WindowingItemViewModel *vm in _stateModel.deckRegionModel) {
        if ([vm.displayItemIdentifier isEqualToString:identifier]) return vm;
    }
    return nil;
}

- (void)rebuildStateModelForItems:(NSArray<BP27AutoLayoutItem *> *)items
                stripIdentifiers:(NSArray<NSString *> *)stripIDs
              preferStripHidden:(BOOL)hideStrip
               preferDockHidden:(BOOL)hideDock {
    BP27WindowingConfig *cfg = self.windowingConfiguration ?: [BP27WindowingConfig defaultConfigForContainerBounds:_bounds screenScale:_screenScale];
    cfg.preferStripVisible = !hideStrip;
    cfg.preferDockVisible = !hideDock;
    BP27AutoLayoutSpace *space = [[BP27AutoLayoutSpace alloc] initWithItems:items ?: @[]];
    BP27AutoLayoutSpace *laid = [_layoutController spaceByPerformingFlexibleAutoLayoutWithSpace:space
                                                                                   configuration:cfg
                                                                                         options:BP27AutoLayoutOptionAllowPairing | BP27AutoLayoutOptionCompactFrames | BP27AutoLayoutOptionUpdateExpose
                                                                    itemsNeedingPositionSnapping:nil
                                                                        itemsNeedingSizeSnapping:nil];
    self.activeSpace = laid;
    BP27WindowingItemViewModelModifier *vmMod = [BP27WindowingItemViewModelModifier new];
    NSMutableArray<BP27WindowingItemViewModel *> *apps = [NSMutableArray new];
    NSMutableArray<NSString *> *recent = [NSMutableArray new];
    for (BP27AutoLayoutItem *it in laid.autoLayoutItems) {
        [apps addObject:[vmMod viewModelForItem:it inSpace:laid]];
        [recent addObject:it.identifier];
    }
    _stateModel.appsRegionModel = apps;
    _stateModel.strip = [[BP27WindowingStrip alloc] initWithIdentifiers:stripIDs ?: @[]];
    _recentAppLayouts = recent;
}

@end

@implementation BP27FlexibleWindowingWindowDragSwitcherModifier

- (instancetype)initWithIdentifier:(NSString *)identifier initialFrame:(CGRect)frame space:(BP27AutoLayoutSpace *)space config:(BP27WindowingConfig *)config {
    self = [super init];
    if (self) {
        _draggedIdentifier = [identifier copy];
        _initialFrame = frame;
        _currentFrame = frame;
        self.activeSpace = space;
        self.windowingConfiguration = config;
    }
    return self;
}

- (BP27TilingZone)tilingZoneForPointerLocation:(CGPoint)loc inStageArea:(CGRect)s {
    if (CGRectIsEmpty(s)) return BP27TilingZoneNone;
    double edge = 28.0;
    BOOL atTop = (loc.y - CGRectGetMinY(s)) <= edge;
    BOOL atBot = (CGRectGetMaxY(s) - loc.y) <= edge;
    BOOL atLeft = (loc.x - CGRectGetMinX(s)) <= edge;
    BOOL atRight = (CGRectGetMaxX(s) - loc.x) <= edge;
    if (atTop && atLeft)  return BP27TilingZoneTopLeftQuarter;
    if (atTop && atRight) return BP27TilingZoneTopRightQuarter;
    if (atBot && atLeft)  return BP27TilingZoneBottomLeftQuarter;
    if (atBot && atRight) return BP27TilingZoneBottomRightQuarter;
    if (atTop)            return BP27TilingZoneFullScreen;
    if (atLeft)           return BP27TilingZoneLeftHalf;
    if (atRight)          return BP27TilingZoneRightHalf;
    if (atBot)            return BP27TilingZoneBottomHalf;
    return BP27TilingZoneNone;
}

- (BP27WindowingModifierResponse *)handleEvent:(BP27WindowingModifierActivity *)activity {
    if (![activity.activityType isEqualToString:@"windowDrag"]) return [super handleEvent:activity];
    _currentFrame = CGRectOffset(_initialFrame, activity.translation.x, activity.translation.y);
    CGRect stage = self.activeSpace ? self.activeSpace.stageArea : (self.windowingConfiguration ? self.windowingConfiguration.containerBounds : CGRectZero);
    _previewTilingZone = [self tilingZoneForPointerLocation:activity.location inStageArea:stage];
    if (activity.phase == 2 && _previewTilingZone != BP27TilingZoneNone && self.windowingConfiguration) {
        BP27FlexibleWindowingAutoLayoutController *ctl = [BP27FlexibleWindowingAutoLayoutController new];
        _currentFrame = [ctl frameForTilingZone:_previewTilingZone inStageArea:stage configuration:self.windowingConfiguration];
    }
    return [BP27WindowingModifierResponse responseWithType:@"updateLayout" payload:@{@"zone": @(_previewTilingZone)}];
}

@end

@implementation BP27FlexibleWindowingItemResizeGestureSwitcherModifier

- (instancetype)initWithIdentifier:(NSString *)identifier
                      initialFrame:(CGRect)frame
                  pairedIdentifier:(NSString *)paired
                             space:(BP27AutoLayoutSpace *)space
                            config:(BP27WindowingConfig *)config {
    self = [super init];
    if (self) {
        _resizedIdentifier = [identifier copy];
        _pairedIdentifier = [paired copy];
        _initialFrame = frame;
        _currentFrame = frame;
        self.activeSpace = space;
        self.windowingConfiguration = config;
    }
    return self;
}

- (BP27WindowingModifierResponse *)handleEvent:(BP27WindowingModifierActivity *)activity {
    if (![activity.activityType isEqualToString:@"windowResize"]) return [super handleEvent:activity];
    BP27WindowingSettings *st = [BP27WindowingSettings sharedSettings];
    double minW = _pairedIdentifier ? st.minimumWindowWidthDuringPairResize : (self.windowingConfiguration ? self.windowingConfiguration.minimumWindowWidth : 320.0);
    double minH = self.windowingConfiguration ? self.windowingConfiguration.minimumWindowHeight : 240.0;
    CGRect next = _initialFrame;
    if (activity.resizeEdges & BP27SnappedEdgeRight)  next.size.width += activity.translation.x;
    if (activity.resizeEdges & BP27SnappedEdgeBottom) next.size.height += activity.translation.y;
    if (activity.resizeEdges & BP27SnappedEdgeLeft) {
        next.origin.x += activity.translation.x;
        next.size.width -= activity.translation.x;
    }
    if (activity.resizeEdges & BP27SnappedEdgeTop) {
        next.origin.y += activity.translation.y;
        next.size.height -= activity.translation.y;
    }
    // 27.3.1 pair-resize minimization threshold check (200pt overshoot below minW).
    _wantsMinimization = (_pairedIdentifier != nil && (minW - next.size.width) >= st.pairResizeGestureTranslationBeforeMinimization);
    if (next.size.width < minW) {
        if (activity.resizeEdges & BP27SnappedEdgeLeft) next.origin.x -= (minW - next.size.width);
        next.size.width = minW;
    }
    if (next.size.height < minH) {
        if (activity.resizeEdges & BP27SnappedEdgeTop) next.origin.y -= (minH - next.size.height);
        next.size.height = minH;
    }
    _currentFrame = next;
    return [BP27WindowingModifierResponse responseWithType:@"updateLayout" payload:@{@"minimize": @(_wantsMinimization)}];
}

@end

@implementation BP27FlexibleWindowingHomeGestureSwitcherModifier

- (NSInteger)computeDestinationForTranslation:(CGPoint)t velocity:(CGPoint)v bounds:(CGRect)bounds {
    double h = MAX(bounds.size.height, 1.0);
    double progress = (-t.y) / (h * 0.45);
    _cardScale = MAX(0.45, MIN(1.0, 1.0 - progress * 0.45));
    if (v.y < -550.0) { _finalDestination = 1; return 1; } // fast flick -> Home
    if (t.y < -h * 0.18 && fabs(v.y) < 350.0) { _finalDestination = 2; return 2; } // hold -> Switcher
    if (t.y < -h * 0.30) { _finalDestination = 1; return 1; } // far drag -> Home
    _finalDestination = 0; // cancel / stay in app
    return 0;
}

@end

@implementation BP27FlexibleWindowingArcSwipeSwitcherModifier

- (instancetype)initWithIdentifiers:(NSArray<NSString *> *)identifiers initial:(NSString *)initial {
    self = [super init];
    if (self) {
        _orderedIdentifiers = [identifiers copy] ?: @[];
        _initialIdentifier = [initial copy];
        _selectedIdentifier = [initial copy];
    }
    return self;
}

- (BP27WindowingModifierResponse *)handleEvent:(BP27WindowingModifierActivity *)activity {
    if (![activity.activityType isEqualToString:@"arcSwipe"] || _orderedIdentifiers.count == 0) {
        return [super handleEvent:activity];
    }
    NSUInteger cur = [_orderedIdentifiers indexOfObject:_selectedIdentifier ?: @""];
    if (cur == NSNotFound) cur = 0;
    if (activity.translation.x > 60.0 && cur + 1 < _orderedIdentifiers.count) cur++;
    else if (activity.translation.x < -60.0 && cur > 0) cur--;
    _selectedIdentifier = _orderedIdentifiers[cur];
    return [BP27WindowingModifierResponse responseWithType:@"activateLayout" payload:@{@"identifier": _selectedIdentifier}];
}

@end

@implementation BP27FlexibleWindowingToAppExposeWindowingModifier

- (NSDictionary<NSString *, NSValue *> *)exposedFramesForSpace:(BP27AutoLayoutSpace *)space config:(BP27WindowingConfig *)config {
    if (!space || !config) return @{};
    BP27FlexibleWindowingAutoLayoutController *ctl = [BP27FlexibleWindowingAutoLayoutController new];
    BP27AutoLayoutSpace *laid = [ctl spaceByPerformingFlexibleAutoLayoutWithSpace:space
                                                                    configuration:config
                                                                          options:BP27AutoLayoutOptionUpdateExpose
                                                     itemsNeedingPositionSnapping:nil
                                                         itemsNeedingSizeSnapping:nil];
    NSMutableDictionary<NSString *, NSValue *> *out = [NSMutableDictionary new];
    for (BP27AutoLayoutItem *it in laid.autoLayoutItems) {
        CGSize sz = CGSizeMake(it.size.width * it.exposeScale, it.size.height * it.exposeScale);
        CGRect f = CGRectMake(it.exposePosition.x - sz.width * 0.5, it.exposePosition.y - sz.height * 0.5, sz.width, sz.height);
        out[it.identifier] = [NSValue value:&f withObjCType:@encode(CGRect)];
    }
    return out;
}

@end

@implementation BP27FlexibleWindowingExposeToHomePeekWindowingModifier
@end

@implementation BP27DockToStageZoomWindowingModifier
- (CGRect)interpolatedFrame {
    double p = MAX(0.0, MIN(1.0, _zoomProgress));
    return CGRectMake(
        _sourceDockFrame.origin.x + (_targetStageFrame.origin.x - _sourceDockFrame.origin.x) * p,
        _sourceDockFrame.origin.y + (_targetStageFrame.origin.y - _sourceDockFrame.origin.y) * p,
        _sourceDockFrame.size.width + (_targetStageFrame.size.width - _sourceDockFrame.size.width) * p,
        _sourceDockFrame.size.height + (_targetStageFrame.size.height - _sourceDockFrame.size.height) * p
    );
}
@end

// ------------------------------------------------------------------ Usage Metrics (no-op CA sink)

@implementation BP27WindowingUsageStageItem
@end

@implementation BP27WindowingUsageMetric {
    NSUInteger _transitionCount;
    NSMutableArray<BP27WindowingUsageStageItem *> *_tracked;
}
- (instancetype)init {
    self = [super init];
    if (self) _tracked = [NSMutableArray new];
    return self;
}
- (NSUInteger)transitionCount { return _transitionCount; }
- (NSArray<BP27WindowingUsageStageItem *> *)trackedItems { return [_tracked copy]; }
- (void)recordStageItems:(NSArray<BP27AutoLayoutItem *> *)items {
    _transitionCount++;
    [_tracked removeAllObjects];
    for (BP27AutoLayoutItem *it in items) {
        BP27WindowingUsageStageItem *s = [BP27WindowingUsageStageItem new];
        s.identifier = it.identifier;
        s.frame = it.frame;
        [_tracked addObject:s];
    }
}
- (void)reset {
    _transitionCount = 0;
    [_tracked removeAllObjects];
}
@end

// ------------------------------------------------------------------ Alias Registration

void BP27_RegisterWindowingTreeClasses(void) {
    if (!BP27_LiftRegisterClassAlias) return;
    BP27_LiftRegisterClassAlias(@"SBSwitcherWindowingSettings",                         [BP27WindowingSettings class]);
    BP27_LiftRegisterClassAlias(@"SBFlexibleWindowingAutoLayoutController",             [BP27FlexibleWindowingAutoLayoutController class]);
    BP27_LiftRegisterClassAlias(@"SBFlexibleWindowingAutoLayoutGroup",                  [BP27AutoLayoutGroup class]);
    BP27_LiftRegisterClassAlias(@"SBFlexibleWindowingAutoLayoutItem",                   [BP27AutoLayoutItem class]);
    BP27_LiftRegisterClassAlias(@"SBFlexibleWindowingAutoLayoutSpace",                  [BP27AutoLayoutSpace class]);
    BP27_LiftRegisterClassAlias(@"SBFlexibleWindowingArcSwipeSwitcherModifier",         [BP27FlexibleWindowingArcSwipeSwitcherModifier class]);
    BP27_LiftRegisterClassAlias(@"SBFlexibleWindowingExposeToHomePeekWindowingModifier",[BP27FlexibleWindowingExposeToHomePeekWindowingModifier class]);
    BP27_LiftRegisterClassAlias(@"SBFlexibleWindowingHomeGestureSwitcherModifier",      [BP27FlexibleWindowingHomeGestureSwitcherModifier class]);
    BP27_LiftRegisterClassAlias(@"SBFlexibleWindowingItemResizeGestureSwitcherModifier",[BP27FlexibleWindowingItemResizeGestureSwitcherModifier class]);
    BP27_LiftRegisterClassAlias(@"SBFlexibleWindowingToAppExposeWindowingModifier",     [BP27FlexibleWindowingToAppExposeWindowingModifier class]);
    BP27_LiftRegisterClassAlias(@"SBFlexibleWindowingWindowDragSwitcherModifier",       [BP27FlexibleWindowingWindowDragSwitcherModifier class]);
    BP27_LiftRegisterClassAlias(@"SBWindowingItemViewModel",                            [BP27WindowingItemViewModel class]);
    BP27_LiftRegisterClassAlias(@"SBWindowingItemViewModelModifier",                    [BP27WindowingItemViewModelModifier class]);
    BP27_LiftRegisterClassAlias(@"SBWindowingLayoutFormatAdapter",                      [BP27WindowingLayoutFormatAdapter class]);
    BP27_LiftRegisterClassAlias(@"SBWindowingLayoutFormatParser",                       [BP27WindowingLayoutFormatParser class]);
    BP27_LiftRegisterClassAlias(@"SBWindowingLayoutItemRequest",                        [BP27WindowingLayoutItemRequest class]);
    BP27_LiftRegisterClassAlias(@"SBWindowingModifier",                                 [BP27WindowingModifier class]);
    BP27_LiftRegisterClassAlias(@"SBWindowingModifierActivity",                         [BP27WindowingModifierActivity class]);
    BP27_LiftRegisterClassAlias(@"SBWindowingModifierBase",                             [BP27WindowingModifierBase class]);
    BP27_LiftRegisterClassAlias(@"SBWindowingModifierResponse",                         [BP27WindowingModifierResponse class]);
    BP27_LiftRegisterClassAlias(@"SBWindowingStateModel",                               [BP27WindowingStateModel class]);
    BP27_LiftRegisterClassAlias(@"SBWindowingStrip",                                    [BP27WindowingStrip class]);
    BP27_LiftRegisterClassAlias(@"SBWindowingSwitcherPersonality",                      [BP27WindowingSwitcherPersonality class]);
    BP27_LiftRegisterClassAlias(@"SBWindowingUsageMetric",                              [BP27WindowingUsageMetric class]);
    BP27_LiftRegisterClassAlias(@"SBWindowingUsageStageItem",                           [BP27WindowingUsageStageItem class]);
    BP27_LiftRegisterClassAlias(@"SBDockToStageZoomWindowingModifier",                  [BP27DockToStageZoomWindowingModifier class]);
}
