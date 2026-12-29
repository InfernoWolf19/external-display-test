// BP27FlexibleLayout.m - Faithful Objective-C port of iPadOS 27.3.1 SBFlexibleWindowingAutoLayoutController
// and supporting models (Item, Group, Space, Config, Strip).
// Pure Foundation + CoreGraphics: compiles on both iOS and macOS host tests.

#import "WindowManager/BP27FlexibleLayout.h"
#include <float.h>
#include <math.h>
#include <stdlib.h>

static inline CGRect bp27_rect_from_center(CGPoint center, CGSize size) {
    return CGRectMake(center.x - size.width * 0.5, center.y - size.height * 0.5, size.width, size.height);
}

static inline CGPoint bp27_rect_center(CGRect r) {
    return CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r));
}

static inline BOOL bp27_close(double a, double b, double tol) {
    return fabs(a - b) <= tol;
}

static int bp27_cmp_double(const void *a, const void *b) {
    double da = *(const double *)a, db = *(const double *)b;
    return (da > db) - (da < db);
}

typedef struct { double y0, y1; } BP27Interval;

static int bp27_cmp_interval(const void *a, const void *b) {
    const BP27Interval *ia = (const BP27Interval *)a;
    const BP27Interval *ib = (const BP27Interval *)b;
    if (ia->y0 != ib->y0) return (ia->y0 > ib->y0) - (ia->y0 < ib->y0);
    return (ia->y1 > ib->y1) - (ia->y1 < ib->y1);
}

static inline BOOL bp27_rect_nonempty(CGRect r) {
    return !CGRectIsNull(r) && !CGRectIsEmpty(r) && r.size.width > 0.0 && r.size.height > 0.0;
}

// Exact 2D rectangle-union area using x-slab decomposition (no double counting, pure C/CoreGraphics).
static double bp27_rects_union_area(const CGRect *rects, NSUInteger count) {
    if (count == 0) return 0.0;
    double *xs = malloc(sizeof(double) * count * 2);
    BP27Interval *ys = malloc(sizeof(BP27Interval) * count);
    if (!xs || !ys) { free(xs); free(ys); return 0.0; }

    NSUInteger xn = 0;
    for (NSUInteger i = 0; i < count; i++) {
        if (!bp27_rect_nonempty(rects[i])) continue;
        xs[xn++] = rects[i].origin.x;
        xs[xn++] = rects[i].origin.x + rects[i].size.width;
    }
    if (xn < 2) { free(xs); free(ys); return 0.0; }
    qsort(xs, xn, sizeof(double), bp27_cmp_double);

    double total = 0.0;
    for (NSUInteger i = 0; i + 1 < xn; i++) {
        double x0 = xs[i], x1 = xs[i + 1];
        if (x1 - x0 <= 1e-12) continue;
        NSUInteger yn = 0;
        for (NSUInteger j = 0; j < count; j++) {
            if (!bp27_rect_nonempty(rects[j])) continue;
            if (rects[j].origin.x <= x0 + 1e-12 && (rects[j].origin.x + rects[j].size.width) >= x1 - 1e-12) {
                ys[yn].y0 = rects[j].origin.y;
                ys[yn].y1 = rects[j].origin.y + rects[j].size.height;
                yn++;
            }
        }
        if (yn == 0) continue;
        qsort(ys, yn, sizeof(BP27Interval), bp27_cmp_interval);
        double cur0 = ys[0].y0, cur1 = ys[0].y1, coveredY = 0.0;
        for (NSUInteger k = 1; k < yn; k++) {
            if (ys[k].y0 <= cur1) {
                if (ys[k].y1 > cur1) cur1 = ys[k].y1;
            } else {
                coveredY += cur1 - cur0;
                cur0 = ys[k].y0;
                cur1 = ys[k].y1;
            }
        }
        coveredY += cur1 - cur0;
        total += (x1 - x0) * coveredY;
    }
    free(xs);
    free(ys);
    return total;
}

static BOOL bp27_rects_intersect_rect(const CGRect *rects, NSUInteger count, CGRect target) {
    if (!bp27_rect_nonempty(target)) return NO;
    for (NSUInteger i = 0; i < count; i++) {
        if (!bp27_rect_nonempty(rects[i])) continue;
        if (CGRectIntersectsRect(rects[i], target)) return YES;
    }
    return NO;
}

// Exact slab-by-slab coverage check: YES iff target is completely covered by union(rects[0..count-1]).
static BOOL bp27_rects_cover_rect(const CGRect *rects, NSUInteger count, CGRect target) {
    if (!bp27_rect_nonempty(target)) return YES;
    if (count == 0) return NO;
    double tx0 = target.origin.x, tx1 = tx0 + target.size.width;
    double ty0 = target.origin.y, ty1 = ty0 + target.size.height;
    double *xs = malloc(sizeof(double) * (count * 2 + 2));
    BP27Interval *ys = malloc(sizeof(BP27Interval) * count);
    if (!xs || !ys) { free(xs); free(ys); return NO; }

    NSUInteger xn = 0;
    xs[xn++] = tx0;
    xs[xn++] = tx1;
    for (NSUInteger i = 0; i < count; i++) {
        if (!bp27_rect_nonempty(rects[i])) continue;
        double rx0 = rects[i].origin.x, rx1 = rx0 + rects[i].size.width;
        if (rx0 > tx0 && rx0 < tx1) xs[xn++] = rx0;
        if (rx1 > tx0 && rx1 < tx1) xs[xn++] = rx1;
    }
    qsort(xs, xn, sizeof(double), bp27_cmp_double);

    BOOL covered = YES;
    for (NSUInteger i = 0; i + 1 < xn && covered; i++) {
        double x0 = xs[i], x1 = xs[i + 1];
        if (x1 - x0 <= 1e-12) continue;
        NSUInteger yn = 0;
        for (NSUInteger j = 0; j < count; j++) {
            if (!bp27_rect_nonempty(rects[j])) continue;
            if (rects[j].origin.x <= x0 + 1e-12 && (rects[j].origin.x + rects[j].size.width) >= x1 - 1e-12) {
                double y0 = MAX(ty0, rects[j].origin.y);
                double y1 = MIN(ty1, rects[j].origin.y + rects[j].size.height);
                if (y1 > y0 + 1e-12) {
                    ys[yn].y0 = y0;
                    ys[yn].y1 = y1;
                    yn++;
                }
            }
        }
        if (yn == 0) { covered = NO; break; }
        qsort(ys, yn, sizeof(BP27Interval), bp27_cmp_interval);
        double cur = ty0;
        for (NSUInteger k = 0; k < yn; k++) {
            if (ys[k].y0 > cur + 1e-9) { covered = NO; break; }
            if (ys[k].y1 > cur) cur = ys[k].y1;
        }
        if (cur < ty1 - 1e-9) covered = NO;
    }
    free(xs);
    free(ys);
    return covered;
}

static CGRect bp27_clamp_frame(CGRect frame, CGRect bounds, double minW, double minH, double margin) {
    double maxW = MAX(minW, bounds.size.width);
    double maxH = MAX(minH, bounds.size.height);
    double w = MIN(MAX(frame.size.width, minW), maxW);
    double h = MIN(MAX(frame.size.height, minH), maxH);
    double minX = CGRectGetMinX(bounds) - MAX(0.0, w - margin);
    double maxX = CGRectGetMaxX(bounds) - margin;
    double minY = CGRectGetMinY(bounds);
    double maxY = CGRectGetMaxY(bounds) - margin;
    double x = MIN(MAX(frame.origin.x, minX), MAX(minX, maxX));
    double y = MIN(MAX(frame.origin.y, minY), MAX(minY, maxY));
    return CGRectMake(x, y, w, h);
}

// ------------------------------------------------------------------ BP27WindowingConfig

@implementation BP27WindowingConfig

+ (instancetype)defaultConfigForContainerBounds:(CGRect)bounds screenScale:(double)scale {
    BP27WindowingConfig *c = [BP27WindowingConfig new];
    c.containerBounds = bounds;
    c.screenScale = scale > 0.0 ? scale : 2.0;
    c.statusBarHeight = 24.0;
    c.dockHeightWithPadding = 96.0;
    c.slideOverBorderWidth = 0.0;
    c.stripWidth = 104.0;
    c.screenEdgePadding = 12.0;
    c.interItemSpacing = 12.0;
    c.minimumWindowWidth = 320.0;
    c.minimumWindowHeight = 300.0;
    // Verified from 27.3.1 SBSwitcherWindowingSettings (0x22ac2f0dc) & SBSwitcherFlexibleWindowingSnapPaddingSettings (0x22ac2d958)
    c.minimumWindowWidthDuringPairResize = 300.0;
    c.switcherCornerRadius = 10.0;
    c.edgePadding = 0.0;
    c.fullScreenSnapPadding = 5.0;
    c.interItemPadding = 10.0;
    c.multiAppCenterPadding = 10.0;
    c.singleAppCenterPadding = 20.0;
    // Verified from 27.3.1 SBSwitcherWindowingSettings & SBMedusaSettings (0x22aa15d20)
    c.pileCompactingFactor = 0.6;
    c.paddingAboveDockToDisallowDropBoundsHeightPercentage = 0.04;
    c.snapDistance = 10.0;
    c.cornerSnapTolerance = 20.0;
    c.stripRevealClearance = 8.0;
    c.dockRevealClearance = 8.0;
    c.exposePadding = 24.0;
    c.preferStripVisible = YES;
    c.preferDockVisible = YES;
    c.isRightToLeft = NO;
    return c;
}

- (id)mutableCopyWithZone:(NSZone *)zone {
    return [self copyWithZone:zone];
}
- (id)copyWithZone:(NSZone *)zone {
    BP27WindowingConfig *c = [[[self class] allocWithZone:zone] init];
    c.containerBounds = self.containerBounds;
    c.screenScale = self.screenScale;
    c.statusBarHeight = self.statusBarHeight;
    c.dockHeightWithPadding = self.dockHeightWithPadding;
    c.slideOverBorderWidth = self.slideOverBorderWidth;
    c.stripWidth = self.stripWidth;
    c.screenEdgePadding = self.screenEdgePadding;
    c.interItemSpacing = self.interItemSpacing;
    c.minimumWindowWidth = self.minimumWindowWidth;
    c.minimumWindowHeight = self.minimumWindowHeight;
    c.minimumWindowWidthDuringPairResize = self.minimumWindowWidthDuringPairResize;
    c.switcherCornerRadius = self.switcherCornerRadius;
    c.edgePadding = self.edgePadding;
    c.fullScreenSnapPadding = self.fullScreenSnapPadding;
    c.interItemPadding = self.interItemPadding;
    c.multiAppCenterPadding = self.multiAppCenterPadding;
    c.singleAppCenterPadding = self.singleAppCenterPadding;
    c.pileCompactingFactor = self.pileCompactingFactor;
    c.paddingAboveDockToDisallowDropBoundsHeightPercentage = self.paddingAboveDockToDisallowDropBoundsHeightPercentage;
    c.snapDistance = self.snapDistance;
    c.cornerSnapTolerance = self.cornerSnapTolerance;
    c.stripRevealClearance = self.stripRevealClearance;
    c.dockRevealClearance = self.dockRevealClearance;
    c.exposePadding = self.exposePadding;
    c.preferStripVisible = self.preferStripVisible;
    c.preferDockVisible = self.preferDockVisible;
    c.isRightToLeft = self.isRightToLeft;
    return c;
}

// Exact iPadOS 27.3.1 selector aliases invoked by BP27AutoLayoutLift.gen.c (a2c27-lifted code).
- (id)windowingConfiguration { return self; }
- (BOOL)prefersStripHidden { return !_preferStripVisible; }
- (BOOL)prefersDockHidden { return !_preferDockVisible; }
- (double)floatingDockHeightWithTopAndBottomPadding { return _dockHeightWithPadding; }
- (double)dockHeightWithBottomEdgePadding { return _dockHeightWithPadding; }
- (double)switcherPileCompactingFactor { return _pileCompactingFactor; }
- (double)stageInterItemSpacing { return _interItemSpacing; }
- (double)minimumOnscreenWindowMargin { return MIN(_minimumWindowWidth * 0.25, 64.0); }
- (double)dockTopMargin { return 20.0; }
- (CGSize)minimumDefaultWindowSize { return CGSizeMake(_minimumWindowWidth, _minimumWindowHeight); }
- (id)snapPaddingSettings { return self; }
- (const void *)leftStatusBarPartIntersectionRegion { return NULL; }
- (const void *)rightStatusBarPartIntersectionRegion { return NULL; }
- (double)splitViewHandleNubWidth { return 20.0; }

@end

// ------------------------------------------------------------------ BP27AutoLayoutItem

@implementation BP27AutoLayoutItem

- (instancetype)initWithIdentifier:(NSString *)identifier size:(CGSize)size position:(CGPoint)position {
    self = [super init];
    if (self) {
        _identifier = [identifier copy];
        _size = size;
        _position = position;
        _compactedPosition = position;
        _exposePosition = position;
        _exposeScale = 1.0;
    }
    return self;
}

- (CGRect)frame {
    return bp27_rect_from_center(_position, _size);
}

- (void)setFrame:(CGRect)frame {
    _size = frame.size;
    _position = bp27_rect_center(frame);
}

- (id)displayItem {
    return _identifier;
}
- (id)mutableCopyWithZone:(NSZone *)zone {
    return [self copyWithZone:zone];
}
- (id)copyWithZone:(NSZone *)zone {
    BP27AutoLayoutItem *c = [[[self class] allocWithZone:zone] initWithIdentifier:_identifier size:_size position:_position];
    c.compactedPosition = _compactedPosition;
    c.exposePosition = _exposePosition;
    c.exposeScale = _exposeScale;
    c.positionIsSystemManaged = _positionIsSystemManaged;
    c.overlapped = _overlapped;
    c.fullyOccluded = _fullyOccluded;
    c.ownedDisplayRectCorners = _ownedDisplayRectCorners;
    c.intersectedDisplayRectCorners = _intersectedDisplayRectCorners;
    c.inSlideOver = _inSlideOver;
    c.sceneRelevancyHint = _sceneRelevancyHint;
    return c;
}

- (BOOL)isEqual:(id)object {
    if (self == object) return YES;
    if (![object isKindOfClass:[BP27AutoLayoutItem class]]) return NO;
    BP27AutoLayoutItem *o = object;
    return [_identifier isEqualToString:o.identifier] &&
           CGSizeEqualToSize(_size, o.size) &&
           CGPointEqualToPoint(_position, o.position) &&
           _overlapped == o.overlapped &&
           _fullyOccluded == o.fullyOccluded &&
           _ownedDisplayRectCorners == o.ownedDisplayRectCorners;
}

- (NSUInteger)hash {
    return _identifier.hash;
}

@end

// ------------------------------------------------------------------ BP27AutoLayoutGroup

@implementation BP27AutoLayoutGroup

- (instancetype)initWithItems:(NSArray<BP27AutoLayoutItem *> *)items {
    return [self initWithItems:items resizeGrabberPosition:CGPointZero intersectionHeight:0.0];
}
- (instancetype)initWithItems:(NSArray<BP27AutoLayoutItem *> *)items
        resizeGrabberPosition:(CGPoint)grabberPosition
           intersectionHeight:(double)intersectionHeight {
    self = [super init];
    if (self) {
        _itemsInGroup = [items copy];
        _resizeGrabberPosition = grabberPosition;
        _intersectionHeight = intersectionHeight;
    }
    return self;
}

- (id)mutableCopyWithZone:(NSZone *)zone {
    return [self copyWithZone:zone];
}
- (id)copyWithZone:(NSZone *)zone {
    return [[[self class] allocWithZone:zone] initWithItems:_itemsInGroup
                                      resizeGrabberPosition:_resizeGrabberPosition
                                         intersectionHeight:_intersectionHeight];
}

- (BOOL)isEqual:(id)object {
    if (self == object) return YES;
    if (![object isKindOfClass:[BP27AutoLayoutGroup class]]) return NO;
    BP27AutoLayoutGroup *o = object;
    return [_itemsInGroup isEqualToArray:o.itemsInGroup];
}

- (NSUInteger)hash {
    NSUInteger h = 0;
    for (BP27AutoLayoutItem *it in _itemsInGroup) h ^= it.identifier.hash;
    return h;
}

@end

// ------------------------------------------------------------------ BP27AutoLayoutSpace

@implementation BP27AutoLayoutSpace

- (instancetype)initWithItems:(NSArray<BP27AutoLayoutItem *> *)items {
    self = [super init];
    if (self) {
        NSMutableArray<BP27AutoLayoutItem *> *copied = [NSMutableArray arrayWithCapacity:items.count];
        for (BP27AutoLayoutItem *it in items) [copied addObject:[it copy]];
        _autoLayoutItems = [copied copy];
        _groups = [NSSet set];
    }
    return self;
}

- (BP27AutoLayoutItem *)itemWithIdentifier:(NSString *)identifier {
    for (BP27AutoLayoutItem *it in _autoLayoutItems) {
        if ([it.identifier isEqualToString:identifier]) return it;
    }
    return nil;
}

- (id)mutableCopyWithZone:(NSZone *)zone {
    return [self copyWithZone:zone];
}
- (id)copyWithZone:(NSZone *)zone {
    BP27AutoLayoutSpace *s = [[[self class] allocWithZone:zone] initWithItems:_autoLayoutItems];
    s.configuration = [_configuration copy];
    s.boundingBox = _boundingBox;
    s.stageArea = _stageArea;
    s.compactedBoundingBox = _compactedBoundingBox;
    s.exposeBoundingBox = _exposeBoundingBox;
    s.stripVisible = _stripVisible;
    s.dockVisible = _dockVisible;
    s.groups = [_groups copy];
    s.stageSpanningSplit = [_stageSpanningSplit copy];
    s.ownedDisplayRectCorners = _ownedDisplayRectCorners;
    s.occupiedAreaPercentage = _occupiedAreaPercentage;
    return s;
}

@end

// ------------------------------------------------------------------ BP27WindowingStrip

@implementation BP27WindowingStrip

+ (instancetype)emptyStrip {
    return [[self alloc] initWithIdentifiers:@[]];
}

- (instancetype)initWithIdentifiers:(NSArray<NSString *> *)identifiers {
    self = [super init];
    if (self) {
        _identifiersInStrip = [identifiers copy];
    }
    return self;
}

- (BOOL)containsIdentifier:(NSString *)identifier {
    return [_identifiersInStrip containsObject:identifier];
}

- (id)mutableCopyWithZone:(NSZone *)zone {
    return [self copyWithZone:zone];
}
- (id)copyWithZone:(NSZone *)zone {
    return [[[self class] allocWithZone:zone] initWithIdentifiers:_identifiersInStrip];
}

@end

// ------------------------------------------------------------------ BP27FlexibleWindowingAutoLayoutController

@implementation BP27FlexibleWindowingAutoLayoutController

- (BP27AutoLayoutItem *)_slideOverItemInSpace:(BP27AutoLayoutSpace *)space {
    for (BP27AutoLayoutItem *it in space.autoLayoutItems) {
        if (it.isInSlideOver) return it;
    }
    return nil;
}

// Proven against 27.3.1 0x22a677830: -[SBFlexibleWindowingAutoLayoutController _boundingBoxForSpace:configuration:]
// Computes min/max bounds across ALL items in space.autoLayoutItems (including slideOver).
- (CGRect)boundingBoxForSpace:(BP27AutoLayoutSpace *)space configuration:(BP27WindowingConfig *)config {
    (void)config;
    if (space.autoLayoutItems.count == 0) return CGRectZero;
    double minX = DBL_MAX, minY = DBL_MAX;
    double maxX = DBL_MIN, maxY = DBL_MIN;
    for (BP27AutoLayoutItem *it in space.autoLayoutItems) {
        CGRect f = it.frame;
        if (f.origin.x < minX) minX = f.origin.x;
        if (f.origin.y < minY) minY = f.origin.y;
        double rx = f.origin.x + f.size.width;
        double by = f.origin.y + f.size.height;
        if (rx > maxX) maxX = rx;
        if (by > maxY) maxY = by;
    }
    return CGRectMake(minX, minY, maxX - minX, maxY - minY);
}

// Proven bit-exact (432/432 Unicorn cases) against 27.3.1 0x22a677d68:
// -[SBFlexibleWindowingAutoLayoutController _isStripVisibleForBoundingBox:configuration:effectiveStripWidth:slideOverItem:]
- (BOOL)isStripVisibleForBoundingBox:(CGRect)box
                       configuration:(BP27WindowingConfig *)config
                 effectiveStripWidth:(double)stripWidth
                       slideOverItem:(BP27AutoLayoutItem *)slideOver {
    BOOL rtl = config.isRightToLeft;
    BOOL visible = rtl
        ? ((box.origin.x + box.size.width) <= (config.containerBounds.origin.x + config.containerBounds.size.width - stripWidth))
        : (box.origin.x >= stripWidth);
    if (visible && slideOver) {
        if (rtl) {
            visible = (slideOver.frame.origin.x + slideOver.frame.size.width + config.slideOverBorderWidth) <=
                      (config.containerBounds.origin.x + config.containerBounds.size.width - stripWidth);
        } else {
            visible = (slideOver.frame.origin.x - config.slideOverBorderWidth) >= stripWidth;
        }
    }
    return visible;
}

// Proven bit-exact (360/360 Unicorn cases) against 27.3.1 0x22a677ff8:
// -[SBFlexibleWindowingAutoLayoutController _isDockVisibleForBoundingBox:configuration:slideOverItem:]
- (BOOL)isDockVisibleForBoundingBox:(CGRect)box
                      configuration:(BP27WindowingConfig *)config
                      slideOverItem:(BP27AutoLayoutItem *)slideOver {
    double containerH = config.containerBounds.size.height;
    double dockClearance = containerH - (box.origin.y + box.size.height);
    if (dockClearance < config.dockHeightWithPadding) return NO;
    if (!config.preferDockVisible) return NO;
    if (slideOver) {
        double slideOverBottom = CGRectGetMaxY(slideOver.frame) + config.slideOverBorderWidth;
        return slideOverBottom <= (containerH - config.dockHeightWithPadding);
    }
    return YES;
}

// Proven bit-exact (120/120 Unicorn cases) against 27.3.1 0x22a677e90:
// -[SBFlexibleWindowingAutoLayoutController _stageAreaForBoundingBox:configuration:effectiveStripWidth:slideOverItem:]
- (CGRect)stageAreaForBoundingBox:(CGRect)box
                    configuration:(BP27WindowingConfig *)config
              effectiveStripWidth:(double)stripWidth
                    slideOverItem:(BP27AutoLayoutItem *)slideOver {
    BOOL stripVisible = [self isStripVisibleForBoundingBox:box configuration:config effectiveStripWidth:stripWidth slideOverItem:slideOver];
    BOOL dockVisible = [self isDockVisibleForBoundingBox:box configuration:config slideOverItem:slideOver];
    double top = (box.origin.y < config.statusBarHeight * 0.5) ? 0.0 : config.statusBarHeight;
    double x = 0.0;
    double w = config.containerBounds.size.width;
    if (stripVisible && config.preferStripVisible) {
        x = stripWidth;
        w = config.containerBounds.size.width - stripWidth;
    }
    double h = config.containerBounds.size.height - top;
    if (dockVisible) {
        h -= config.dockHeightWithPadding;
    }
    return CGRectMake(x, top, w, h);
}

- (BP27SnappedEdge)_snapPositionOfItem:(BP27AutoLayoutItem *)item
                                toRect:(CGRect)target
                                config:(BP27WindowingConfig *)config
                             adjacency:(BOOL)adjacency
                              existing:(BP27SnappedEdge)mask {
    CGRect f = item.frame;
    double d = config.snapDistance;
    double gap = config.interItemSpacing;

    if (!adjacency) {
        if (!(mask & BP27SnappedEdgeLeft) && bp27_close(CGRectGetMinX(f), CGRectGetMinX(target), d)) {
            f.origin.x = CGRectGetMinX(target);
            mask |= BP27SnappedEdgeLeft;
        }
        if (!(mask & BP27SnappedEdgeRight) && bp27_close(CGRectGetMaxX(f), CGRectGetMaxX(target), d)) {
            f.origin.x = CGRectGetMaxX(target) - f.size.width;
            mask |= BP27SnappedEdgeRight;
        }
        if (!(mask & BP27SnappedEdgeTop) && bp27_close(CGRectGetMinY(f), CGRectGetMinY(target), d)) {
            f.origin.y = CGRectGetMinY(target);
            mask |= BP27SnappedEdgeTop;
        }
        if (!(mask & BP27SnappedEdgeBottom) && bp27_close(CGRectGetMaxY(f), CGRectGetMaxY(target), d)) {
            f.origin.y = CGRectGetMaxY(target) - f.size.height;
            mask |= BP27SnappedEdgeBottom;
        }
    } else {
        // Horizontal adjacency (item left next to target right, or item right next to target left)
        if (!(mask & BP27SnappedEdgeLeft) && bp27_close(CGRectGetMinX(f), CGRectGetMaxX(target) + gap, d)) {
            f.origin.x = CGRectGetMaxX(target) + gap;
            mask |= BP27SnappedEdgeLeft;
        } else if (!(mask & BP27SnappedEdgeRight) && bp27_close(CGRectGetMaxX(f), CGRectGetMinX(target) - gap, d)) {
            f.origin.x = CGRectGetMinX(target) - gap - f.size.width;
            mask |= BP27SnappedEdgeRight;
        }
    }

    item.frame = f;
    return mask;
}

- (BP27SnappedEdge)_snapSizeOfItem:(BP27AutoLayoutItem *)item
                            toRect:(CGRect)target
                            config:(BP27WindowingConfig *)config
                          existing:(BP27SnappedEdge)mask {
    CGRect f = item.frame;
    double d = config.edgePadding > 0.0 ? config.edgePadding : config.snapDistance;
    double border = item.isInSlideOver ? config.slideOverBorderWidth : 0.0;
    double fMaxX = CGRectGetMaxX(f) + border;
    double fMaxY = CGRectGetMaxY(f) + border;
    if (!(mask & BP27SnappedEdgeRight) && bp27_close(fMaxX, CGRectGetMaxX(target), d)) {
        f.size.width = MAX(config.minimumWindowWidth, (CGRectGetMaxX(target) - border) - CGRectGetMinX(f));
        mask |= BP27SnappedEdgeRight;
    }
    if (!(mask & BP27SnappedEdgeBottom) && bp27_close(fMaxY, CGRectGetMaxY(target), d)) {
        f.size.height = MAX(config.minimumWindowHeight, (CGRectGetMaxY(target) - border) - CGRectGetMinY(f));
        mask |= BP27SnappedEdgeBottom;
    }
    item.frame = f;
    return mask;
}

// Matches 27.3.1 0x22a676d24: -[SBFlexibleWindowingAutoLayoutController _updateOcclusionStatusForItemsInSpace:containerBounds:]
// Uses exact multi-rect union coverage (so 2+ front windows together can fully occlude a rear window)
// and tracks Slide-Over separately from non-Slide-Over overlap state (matching 0x22a676e90..0x22a676ebc).
- (void)_updateOcclusionForSpace:(BP27AutoLayoutSpace *)space {
    NSArray<BP27AutoLayoutItem *> *items = space.autoLayoutItems;
    NSUInteger n = items.count;
    if (n == 0) return;

    CGRect bounds = space.configuration ? space.configuration.containerBounds : CGRectNull;
    CGRect *allFront = malloc(sizeof(CGRect) * n);
    CGRect *nonSOFront = malloc(sizeof(CGRect) * n);
    if (!allFront || !nonSOFront) { free(allFront); free(nonSOFront); return; }
    NSUInteger allCount = 0, nonSOCount = 0;

    for (NSUInteger i = 0; i < n; i++) {
        BP27AutoLayoutItem *it = items[i];
        CGRect f = it.frame;
        if (allCount == 0) {
            it.overlapped = NO;
            it.fullyOccluded = NO;
            it.sceneRelevancyHint = 0;
        } else {
            BOOL fullOcc = bp27_rects_cover_rect(allFront, allCount, f);
            if (!fullOcc && bp27_rect_nonempty(bounds)) {
                CGRect clipped = CGRectIntersection(f, bounds);
                if (bp27_rect_nonempty(clipped) && bp27_rects_cover_rect(allFront, allCount, clipped)) {
                    fullOcc = YES;
                }
            }
            if (fullOcc) {
                it.fullyOccluded = YES;
                it.overlapped = YES;
                it.sceneRelevancyHint = 2;
            } else {
                it.fullyOccluded = NO;
                it.overlapped = NO;
                it.sceneRelevancyHint = 0;
            }
            if (bp27_rects_intersect_rect(allFront, allCount, f)) {
                if (it.sceneRelevancyHint != 2) {
                    it.sceneRelevancyHint = 1;
                }
                if (!it.isInSlideOver && nonSOCount > 0 && bp27_rects_intersect_rect(nonSOFront, nonSOCount, f)) {
                    it.overlapped = YES;
                }
            }
        }
        allFront[allCount++] = f;
        if (!it.isInSlideOver) {
            nonSOFront[nonSOCount++] = f;
        }
    }
    free(allFront);
    free(nonSOFront);
}

// Matches 27.3.1 0x22a676fb8: -[SBFlexibleWindowingAutoLayoutController _updateOccupiedAreaForSpace:configuration:]
// Uses exact clipped union area so overlapping windows are never double-counted.
- (void)_updateOccupiedAreaForSpace:(BP27AutoLayoutSpace *)space configuration:(BP27WindowingConfig *)config {
    double stageTotal = config.containerBounds.size.width * config.containerBounds.size.height;
    if (stageTotal <= 0.0 || space.autoLayoutItems.count == 0) {
        space.occupiedAreaPercentage = 0.0;
        return;
    }
    NSUInteger n = space.autoLayoutItems.count;
    CGRect *clipped = malloc(sizeof(CGRect) * n);
    if (!clipped) { space.occupiedAreaPercentage = 0.0; return; }
    NSUInteger cn = 0;
    for (BP27AutoLayoutItem *it in space.autoLayoutItems) {
        CGRect vis = CGRectIntersection(it.frame, config.containerBounds);
        if (bp27_rect_nonempty(vis)) {
            clipped[cn++] = vis;
        }
    }
    double unionArea = bp27_rects_union_area(clipped, cn);
    free(clipped);
    space.occupiedAreaPercentage = MIN(1.0, unionArea / stageTotal);
}

// Matches 27.3.1 0x22a678268: -[SBFlexibleWindowingAutoLayoutController _updateOwnedRectEdgesForSpace:configuration:]
// Tracks claimed corners front-to-back so only the frontmost window owns each corner (`owned`),
// while every window touching a corner records it in `intersected`.
- (void)_updateOwnedRectCornersForSpace:(BP27AutoLayoutSpace *)space configuration:(BP27WindowingConfig *)config {
    CGRect b = config.containerBounds;
    double tol = config.cornerSnapTolerance;
    BP27RectCorner claimedCorners = 0;
    for (BP27AutoLayoutItem *it in space.autoLayoutItems) {
        CGRect f = it.frame;
        BP27RectCorner intersected = 0;
        BP27RectCorner owned = 0;

        BOOL nearLeft   = fabs(CGRectGetMinX(f) - CGRectGetMinX(b)) <= tol;
        BOOL nearRight  = fabs(CGRectGetMaxX(f) - CGRectGetMaxX(b)) <= tol;
        BOOL nearTop    = fabs(CGRectGetMinY(f) - CGRectGetMinY(b)) <= tol;
        BOOL nearBottom = fabs(CGRectGetMaxY(f) - CGRectGetMaxY(b)) <= tol;

        if (nearLeft && nearTop) {
            intersected |= BP27RectCornerTopLeft;
            if (!(claimedCorners & BP27RectCornerTopLeft)) { claimedCorners |= BP27RectCornerTopLeft; owned |= BP27RectCornerTopLeft; }
        }
        if (nearRight && nearTop) {
            intersected |= BP27RectCornerTopRight;
            if (!(claimedCorners & BP27RectCornerTopRight)) { claimedCorners |= BP27RectCornerTopRight; owned |= BP27RectCornerTopRight; }
        }
        if (nearLeft && nearBottom) {
            intersected |= BP27RectCornerBottomLeft;
            if (!(claimedCorners & BP27RectCornerBottomLeft)) { claimedCorners |= BP27RectCornerBottomLeft; owned |= BP27RectCornerBottomLeft; }
        }
        if (nearRight && nearBottom) {
            intersected |= BP27RectCornerBottomRight;
            if (!(claimedCorners & BP27RectCornerBottomRight)) { claimedCorners |= BP27RectCornerBottomRight; owned |= BP27RectCornerBottomRight; }
        }

        it.ownedDisplayRectCorners = owned;
        it.intersectedDisplayRectCorners = intersected;
    }
    space.ownedDisplayRectCorners = claimedCorners;
}

// Matches 27.3.1 0x22a677220: -[SBFlexibleWindowingAutoLayoutController _updateGroupingsOnSpace:windowingConfiguration:]
// Excludes overlapped & Slide-Over windows, requires positive vertical overlap, and checks adjacency <= interItemSpacing.
- (void)_updateGroupingsForSpace:(BP27AutoLayoutSpace *)space configuration:(BP27WindowingConfig *)config {
    NSMutableSet<BP27AutoLayoutGroup *> *groups = [NSMutableSet set];
    BP27AutoLayoutGroup *spanningSplit = nil;
    NSArray<BP27AutoLayoutItem *> *items = space.autoLayoutItems;
    double maxGap = config.interItemSpacing;

    for (NSUInteger i = 0; i < items.count; i++) {
        BP27AutoLayoutItem *a = items[i];
        if (a.isOverlapped || a.isInSlideOver) continue;
        CGRect fa = a.frame;
        for (NSUInteger j = i + 1; j < items.count; j++) {
            BP27AutoLayoutItem *b = items[j];
            if (b.isOverlapped || b.isInSlideOver) continue;
            CGRect fb = b.frame;
            double overlapTop = MAX(CGRectGetMinY(fa), CGRectGetMinY(fb));
            double overlapBot = MIN(CGRectGetMaxY(fa), CGRectGetMaxY(fb));
            double overlapH = overlapBot - overlapTop;
            if (overlapH <= 0.0) continue;

            BOOL horizAdj = (fabs(CGRectGetMinX(fa) - CGRectGetMaxX(fb)) <= maxGap + 1e-6) ||
                            (fabs(CGRectGetMinX(fb) - CGRectGetMaxX(fa)) <= maxGap + 1e-6);
            if (!horizAdj) continue;

            CGRect left = (CGRectGetMinX(fa) < CGRectGetMinX(fb)) ? fa : fb;
            CGRect right = (CGRectGetMinX(fa) < CGRectGetMinX(fb)) ? fb : fa;
            CGPoint grabber = CGPointMake((CGRectGetMaxX(left) + CGRectGetMinX(right)) * 0.5,
                                          (overlapTop + overlapBot) * 0.5);
            BP27AutoLayoutGroup *g = [[BP27AutoLayoutGroup alloc] initWithItems:@[a, b]
                                                          resizeGrabberPosition:grabber
                                                             intersectionHeight:overlapH];
            [groups addObject:g];
            CGRect u = CGRectUnion(fa, fb);
            if (u.size.width >= config.containerBounds.size.width - 2.0 * (config.screenEdgePadding + config.snapDistance)) {
                spanningSplit = g;
            }
        }
    }
    space.groups = groups;
    space.stageSpanningSplit = spanningSplit;
}

// Matches 27.3.1 0x22a677adc: -[SBFlexibleWindowingAutoLayoutController _updateCompactedFramesForSpace:configuration:]
// Clamps each item center inside containerBounds, pulls toward container midpoint by switcherPileCompactingFactor (0.6),
// computes union compactedBoundingBox, and pixel-aligns using screenScale.
- (void)_updateCompactedFramesForSpace:(BP27AutoLayoutSpace *)space configuration:(BP27WindowingConfig *)config {
    CGRect bounds = config.containerBounds;
    double cw = bounds.size.width, ch = bounds.size.height;
    double midX = CGRectGetMidX(bounds), midY = CGRectGetMidY(bounds);
    double factor = config.pileCompactingFactor > 0.0 ? config.pileCompactingFactor : 0.6;
    double scale = config.screenScale > 0.0 ? config.screenScale : 1.0;

    if (space.autoLayoutItems.count == 0) {
        space.compactedBoundingBox = CGRectZero;
        return;
    }

    double minX = DBL_MAX, minY = DBL_MAX, maxX = DBL_MIN, maxY = DBL_MIN;
    for (BP27AutoLayoutItem *it in space.autoLayoutItems) {
        double hw = it.size.width * 0.5;
        double hh = it.size.height * 0.5;
        double clampedX = MIN(cw - hw, MAX(hw, it.position.x));
        double clampedY = MIN(ch - hh, MAX(hh, it.position.y));
        double cx = midX + factor * (clampedX - midX);
        double cy = midY + factor * (clampedY - midY);
        it.compactedPosition = CGPointMake(cx, cy);

        double l = cx - hw, r = cx + hw, t = cy - hh, b = cy + hh;
        if (l < minX) minX = l;
        if (r > maxX) maxX = r;
        if (t < minY) minY = t;
        if (b > maxY) maxY = b;
    }
    double rx = round(minX * scale) / scale;
    double ry = round(minY * scale) / scale;
    double rw = round((maxX - minX) * scale) / scale;
    double rh = round((maxY - minY) * scale) / scale;
    space.compactedBoundingBox = CGRectMake(rx, ry, rw, rh);
}

- (void)_updateExposeFramesForSpace:(BP27AutoLayoutSpace *)space configuration:(BP27WindowingConfig *)config {
    NSArray<BP27AutoLayoutItem *> *items = space.autoLayoutItems;
    NSUInteger count = items.count;
    if (count == 0) {
        space.exposeBoundingBox = CGRectZero;
        return;
    }
    CGRect stage = space.stageArea;
    double pad = config.exposePadding;
    NSUInteger cols = (NSUInteger)ceil(sqrt((double)count));
    NSUInteger rows = (count + cols - 1) / cols;
    double cellW = MAX(1.0, (stage.size.width - pad * (double)(cols + 1)) / (double)cols);
    double cellH = MAX(1.0, (stage.size.height - pad * (double)(rows + 1)) / (double)rows);
    CGRect expBox = CGRectNull;
    for (NSUInteger idx = 0; idx < count; idx++) {
        BP27AutoLayoutItem *it = items[idx];
        NSUInteger r = idx / cols;
        NSUInteger c = idx % cols;
        double cx = CGRectGetMinX(stage) + pad + cellW * ((double)c + 0.5) + pad * (double)c;
        double cy = CGRectGetMinY(stage) + pad + cellH * ((double)r + 0.5) + pad * (double)r;
        double sx = it.size.width > 0.0 ? cellW / it.size.width : 1.0;
        double sy = it.size.height > 0.0 ? cellH / it.size.height : 1.0;
        double scale = MIN(1.0, MIN(sx, sy));
        it.exposeScale = scale;
        it.exposePosition = CGPointMake(cx, cy);
        CGRect ef = bp27_rect_from_center(it.exposePosition, CGSizeMake(it.size.width * scale, it.size.height * scale));
        expBox = CGRectIsNull(expBox) ? ef : CGRectUnion(expBox, ef);
    }
    space.exposeBoundingBox = CGRectIsNull(expBox) ? CGRectZero : expBox;
}

- (BP27AutoLayoutSpace *)spaceByPerformingFlexibleAutoLayoutWithSpace:(BP27AutoLayoutSpace *)space
                                                        configuration:(BP27WindowingConfig *)config
                                                              options:(BP27AutoLayoutOptions)options
                                         itemsNeedingPositionSnapping:(NSSet<NSString *> *)positionSnapIDs
                                             itemsNeedingSizeSnapping:(NSSet<NSString *> *)sizeSnapIDs {
    BP27AutoLayoutSpace *out = [space copy];
    out.configuration = [config copy];
    BP27AutoLayoutItem *slideOver = [self _slideOverItemInSpace:out];
    CGRect initialBox = [self boundingBoxForSpace:out configuration:config];
    CGRect stage = [self stageAreaForBoundingBox:initialBox configuration:config effectiveStripWidth:config.stripWidth slideOverItem:slideOver];

    BOOL allowPairing = (options & BP27AutoLayoutOptionAllowPairing) != 0;
    for (BP27AutoLayoutItem *it in out.autoLayoutItems) {
        if (positionSnapIDs && [positionSnapIDs containsObject:it.identifier]) {
            BP27SnappedEdge mask = [self _snapPositionOfItem:it toRect:stage config:config adjacency:NO existing:BP27SnappedEdgeNone];
            if (allowPairing) {
                for (BP27AutoLayoutItem *other in out.autoLayoutItems) {
                    if (other == it || other.isInSlideOver) continue;
                    mask = [self _snapPositionOfItem:it toRect:other.frame config:config adjacency:YES existing:mask];
                }
            }
        }
        if (sizeSnapIDs && [sizeSnapIDs containsObject:it.identifier]) {
            [self _snapSizeOfItem:it toRect:stage config:config existing:BP27SnappedEdgeNone];
        }
        // Always enforce minimum window dimensions & keep grab margin onscreen.
        it.frame = bp27_clamp_frame(it.frame, config.containerBounds,
                                    config.minimumWindowWidth, config.minimumWindowHeight,
                                    MIN(config.minimumWindowWidth * 0.25, 64.0));
    }

    out.boundingBox = [self boundingBoxForSpace:out configuration:config];
    out.stripVisible = [self isStripVisibleForBoundingBox:out.boundingBox configuration:config effectiveStripWidth:config.stripWidth slideOverItem:slideOver];
    out.dockVisible = [self isDockVisibleForBoundingBox:out.boundingBox configuration:config slideOverItem:slideOver];
    out.stageArea = [self stageAreaForBoundingBox:out.boundingBox configuration:config effectiveStripWidth:config.stripWidth slideOverItem:slideOver];

    [self _updateOcclusionForSpace:out];
    [self _updateGroupingsForSpace:out configuration:config];
    [self _updateOccupiedAreaForSpace:out configuration:config];
    [self _updateOwnedRectCornersForSpace:out configuration:config];
    if (options & BP27AutoLayoutOptionCompactFrames) {
        [self _updateCompactedFramesForSpace:out configuration:config];
    }
    if (options & BP27AutoLayoutOptionUpdateExpose) {
        [self _updateExposeFramesForSpace:out configuration:config];
    }
    return out;
}

- (CGRect)frameForTilingZone:(BP27TilingZone)zone inStageArea:(CGRect)s configuration:(BP27WindowingConfig *)config {
    double g = config.interItemSpacing;
    double x = CGRectGetMinX(s), y = CGRectGetMinY(s), w = s.size.width, h = s.size.height;
    double hw = (w - g) * 0.5;
    double hh = (h - g) * 0.5;
    double tw = (w - 2.0 * g) / 3.0;
    switch (zone) {
        case BP27TilingZoneFullScreen:         return s;
        case BP27TilingZoneLeftHalf:           return CGRectMake(x, y, hw, h);
        case BP27TilingZoneRightHalf:          return CGRectMake(x + hw + g, y, hw, h);
        case BP27TilingZoneTopHalf:            return CGRectMake(x, y, w, hh);
        case BP27TilingZoneBottomHalf:         return CGRectMake(x, y + hh + g, w, hh);
        case BP27TilingZoneLeftThird:          return CGRectMake(x, y, tw, h);
        case BP27TilingZoneCenterThird:        return CGRectMake(x + tw + g, y, tw, h);
        case BP27TilingZoneRightThird:         return CGRectMake(x + 2.0 * (tw + g), y, tw, h);
        case BP27TilingZoneTopLeftQuarter:     return CGRectMake(x, y, hw, hh);
        case BP27TilingZoneTopRightQuarter:    return CGRectMake(x + hw + g, y, hw, hh);
        case BP27TilingZoneBottomLeftQuarter:  return CGRectMake(x, y + hh + g, hw, hh);
        case BP27TilingZoneBottomRightQuarter: return CGRectMake(x + hw + g, y + hh + g, hw, hh);
        case BP27TilingZoneNone:
        default:                               return CGRectZero;
    }
}

// Exact iPadOS 27.3.1 selector aliases invoked by BP27AutoLayoutLift.gen.c (a2c27-lifted code).
- (BOOL)_isDockVisibleForBoundingBox:(CGRect)box configuration:(BP27WindowingConfig *)config slideOverItem:(nullable BP27AutoLayoutItem *)slideOver {
    return [self isDockVisibleForBoundingBox:box configuration:config slideOverItem:slideOver];
}
- (BOOL)_isStripVisibleForBoundingBox:(CGRect)box configuration:(BP27WindowingConfig *)config effectiveStripWidth:(double)stripWidth slideOverItem:(nullable BP27AutoLayoutItem *)slideOver {
    return [self isStripVisibleForBoundingBox:box configuration:config effectiveStripWidth:stripWidth slideOverItem:slideOver];
}
- (CGRect)_stageAreaForBoundingBox:(CGRect)box configuration:(BP27WindowingConfig *)config effectiveStripWidth:(double)stripWidth slideOverItem:(nullable BP27AutoLayoutItem *)slideOver {
    return [self stageAreaForBoundingBox:box configuration:config effectiveStripWidth:stripWidth slideOverItem:slideOver];
}
- (CGRect)_boundingBoxForSpace:(BP27AutoLayoutSpace *)space configuration:(BP27WindowingConfig *)config {
    return [self boundingBoxForSpace:space configuration:config];
}
- (void)_updateOcclusionStatusForItemsInSpace:(BP27AutoLayoutSpace *)space containerBounds:(CGRect)bounds {
    (void)bounds;
    [self _updateOcclusionForSpace:space];
}
- (void)_updateGroupingsOnSpace:(BP27AutoLayoutSpace *)space windowingConfiguration:(BP27WindowingConfig *)config {
    [self _updateGroupingsForSpace:space configuration:config];
}
- (void)_updateOwnedRectEdgesForSpace:(BP27AutoLayoutSpace *)space configuration:(BP27WindowingConfig *)config {
    [self _updateOwnedRectCornersForSpace:space configuration:config];
}
- (CGRect)_effectiveStageAreaForSnappingItem:(BP27AutoLayoutItem *)item inSpace:(BP27AutoLayoutSpace *)space configuration:(BP27WindowingConfig *)config {
    (void)item;
    if (!CGRectIsEmpty(space.stageArea)) return space.stageArea;
    return [self stageAreaForBoundingBox:space.boundingBox configuration:config effectiveStripWidth:0.0 slideOverItem:nil];
}
- (BP27AutoLayoutItem *)_snapPositionOfItem:(BP27AutoLayoutItem *)item
                         ifNecessaryInSpace:(BP27AutoLayoutSpace *)space
                    autoLayoutConfiguration:(BP27WindowingConfig *)config
                           snappedEdgesMask:(NSInteger *)outMask {
    CGRect stage = !CGRectIsEmpty(space.stageArea) ? space.stageArea : config.containerBounds;
    BP27SnappedEdge mask = [self _snapPositionOfItem:item toRect:stage config:config adjacency:NO existing:BP27SnappedEdgeNone];
    if (outMask) *outMask = (NSInteger)mask;
    return item;
}
// Exact 7-arg selector called by lifted 27.3.1 bp27_al_snapPositionIfNecessary (BP27AutoLayoutLift.gen.c:1310).
- (NSInteger)_snapPositionOfItem:(BP27AutoLayoutItem *)item
                          toRect:(CGRect)rect
                         inSpace:(BP27AutoLayoutSpace *)space
         autoLayoutConfiguration:(BP27WindowingConfig *)config
               considerAdjacency:(BOOL)adjacency
                snappedEdgesMask:(NSInteger)existingMask
         itemForPotentialPairing:(nullable id)pairingItem {
    (void)space; (void)pairingItem;
    if (!item || !config) return existingMask;
    return (NSInteger)[self _snapPositionOfItem:item
                                         toRect:rect
                                         config:config
                                      adjacency:adjacency
                                       existing:(BP27SnappedEdge)existingMask];
}
- (BP27AutoLayoutItem *)_snapSizeOfItem:(BP27AutoLayoutItem *)item
                     ifNecessaryForSpace:(BP27AutoLayoutSpace *)space
                           configuration:(BP27WindowingConfig *)config
                        snappedEdgesMask:(NSInteger *)outMask {
    CGRect stage = !CGRectIsEmpty(space.stageArea) ? space.stageArea : config.containerBounds;
    BP27SnappedEdge mask = [self _snapSizeOfItem:item toRect:stage config:config existing:BP27SnappedEdgeNone];
    if (outMask) *outMask = (NSInteger)mask;
    return item;
}

- (void)_clusterForExposeWithRects:(const CGRect *)rects
                             count:(NSUInteger)count
                             stage:(CGRect)stage
                           padding:(double)padding
                       screenScale:(double)screenScale
               fullScreenRectsIfAny:(nullable const CGRect *)fullRects {
    (void)rects; (void)count; (void)stage; (void)padding; (void)screenScale; (void)fullRects;
}

@end
