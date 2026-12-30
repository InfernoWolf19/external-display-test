// BP27LiveAutoLayout.m - LIVE bridge feeding 16.0's real SBChamoisOverlappingModel
// through the Unicorn-proven, statically lifted iPadOS 27.3.1 (24C101)
// SBFlexibleWindowingAutoLayoutController C pipeline (BP27AutoLayoutLift.gen.c).
//
// Executed ONLY on discrete layout/window/drag changes (cached signature avoids 120 Hz scroll lag).
// Zero dead aliases. Zero hardcoded addresses. Zero dealloc/.cxx_destruct hooks.
// Kill switch: <jbroot>/tmp/Backport27.off.lift_autolayout (default ON)

#import "Compat/BP27Compat.h"
#import "WindowManager/BP27FlexibleLayout.h"
#import "WindowManager/BP27WindowingModeCoordinator.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>

extern BP27FlexibleWindowingAutoLayoutController *BP27_SharedLayoutController(void);
extern BP27WindowingMode BP27_CurrentLiveMode(void);

typedef struct { double x, y, w, h; } BP27Rect27;
extern const char *bp27_autolayout_preflight_all(void);
extern BP27Rect27 bp27_al_boundingBoxForSpace(uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3);
extern uint64_t   bp27_al_isStripVisible(uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3, double f0, double f1, double f2, double f3, double f4);
extern uint64_t   bp27_al_isDockVisible(uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3, double f0, double f1, double f2, double f3);
extern BP27Rect27 bp27_al_stageAreaForBoundingBox(uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3, double f0, double f1, double f2, double f3, double f4);
extern uint64_t   bp27_al_snapPositionIfNecessary(uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3, uint64_t a4, uint64_t a5);
extern void       bp27_al_updateOcclusion(uint64_t a0, uint64_t a1, uint64_t a2, double f0, double f1, double f2, double f3);
extern void       bp27_al_updateOccupiedArea(uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3);
extern void       bp27_al_updateGroupings(uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3);
extern void       bp27_al_updateOwnedRectEdges(uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3);
extern void       bp27_al_updateCompactedFrames(uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3);

static NSString *gLastSig;
static BOOL gLastChanged;
static NSDictionary<NSString *, NSValue *> *gLastCenters;
static NSDictionary<NSString *, NSNumber *> *gLastPartial;
static NSDictionary<NSString *, NSNumber *> *gLastFull;
static CGRect gLastBoundingBox;
static NSString *gTiledBundleID;
static NSInteger gTiledZone = -1;

BOOL BP27_HasActiveTiledZone(void) {
    return (gTiledBundleID.length > 0 && gTiledZone > 0);
}

void BP27_SetTiledZoneForBundle(NSString *bundleID, NSInteger zone) {
    if (!bundleID.length || zone <= 0) {
        gTiledBundleID = nil;
        gTiledZone = -1;
    } else {
        gTiledBundleID = [bundleID copy];
        gTiledZone = zone;
    }
    gLastSig = nil; // Force next auto-layout pass to apply the new zone.
    gLastCenters = nil;
    gLastPartial = nil;
    gLastFull = nil;
    gLastBoundingBox = CGRectZero;
}

static BOOL bp27_apply_tiled_zone_center(BP27AutoLayoutItem *item, CGRect containerBounds,
                                         double stripClear, double topClear, double botClear,
                                         NSInteger zone) {
    double availX = containerBounds.origin.x + stripClear;
    double availY = containerBounds.origin.y + topClear;
    double availW = MAX(100.0, containerBounds.size.width - stripClear - 12.0);
    double availH = MAX(100.0, containerBounds.size.height - topClear - botClear);
    double cx = item.position.x;
    double cy = item.position.y;
    double hw = item.size.width * 0.5;
    double hh = item.size.height * 0.5;
    switch (zone) {
        case 2: /* LeftHalf */           cx = availX + hw; cy = availY + availH * 0.5; break;
        case 3: /* RightHalf */          cx = availX + availW - hw; cy = availY + availH * 0.5; break;
        case 4: /* TopHalf */            cx = availX + availW * 0.5; cy = availY + hh; break;
        case 5: /* BottomHalf */         cx = availX + availW * 0.5; cy = availY + availH - hh; break;
        case 6: /* LeftThird */          cx = availX + hw; cy = availY + availH * 0.5; break;
        case 7: /* CenterThird */        cx = availX + availW * 0.5; cy = availY + availH * 0.5; break;
        case 8: /* RightThird */         cx = availX + availW - hw; cy = availY + availH * 0.5; break;
        case 9: /* TopLeftQuarter */     cx = availX + hw; cy = availY + hh; break;
        case 10: /* TopRightQuarter */   cx = availX + availW - hw; cy = availY + hh; break;
        case 11: /* BottomLeftQuarter */ cx = availX + hw; cy = availY + availH - hh; break;
        case 12: /* BottomRightQuarter */cx = availX + availW - hw; cy = availY + availH - hh; break;
        default: return NO;
    }
    if (item.size.width >= availW) {
        cx = CGRectGetMidX(containerBounds);
    } else {
        cx = MIN(availX + availW - hw, MAX(availX + hw, cx));
    }
    if (item.size.height >= availH) {
        double maxNoTop = containerBounds.size.height - topClear;
        cy = (topClear > 0.0 && item.size.height <= maxNoTop)
            ? (containerBounds.origin.y + topClear + hh)
            : CGRectGetMidY(containerBounds);
    } else {
        cy = MIN(availY + availH - hh, MAX(availY + hh, cy));
    }
    item.position = CGPointMake(round(cx), round(cy));
    return YES;
}

static NSString *bp27_item_key(id item, NSUInteger idx) {
    if ([item respondsToSelector:@selector(uniqueIdentifier)]) {
        id u = ((id (*)(id, SEL))objc_msgSend)(item, @selector(uniqueIdentifier));
        if ([u isKindOfClass:[NSString class]]) return u;
    }
    return [NSString stringWithFormat:@"item_%p_%lu", item, (unsigned long)idx];
}

// Applies the REAL lifted 27.3.1 AutoLayout pass onto 16.0's live SBChamoisOverlappingModel.
// Returns the updated model (mutated only when frames/occlusion actually differ) or `model` unchanged.
id BP27_ApplyLiveAutoLayoutToModel(id model, CGRect containerBounds, id draggingItem, BOOL liftReady) {
    if (!model || !liftReady || !BP27_SwitchEnabled("lift_autolayout")) return model;
    if (CGRectIsEmpty(containerBounds)) return model;
    if (![model respondsToSelector:@selector(items)] ||
        ![model respondsToSelector:@selector(centerForItem:)] ||
        ![model respondsToSelector:@selector(sizeForItem:)]) {
        return model;
    }

    NSArray *rawItems = ((NSArray *(*)(id, SEL))objc_msgSend)(model, @selector(items));
    if (![rawItems isKindOfClass:[NSArray class]] || rawItems.count == 0) return model;

    BP27WindowingMode mode = BP27_CurrentLiveMode();
    BOOL hideStrips = (mode != BP27WindowingModeStageManager) ||
        CFPreferencesGetAppBooleanValue(CFSTR("SBChamoisHideStrips"), CFSTR("com.apple.springboard"), NULL);
    BOOL hideDock = (mode != BP27WindowingModeStageManager) ||
        CFPreferencesGetAppBooleanValue(CFSTR("SBChamoisHideDock"), CFSTR("com.apple.springboard"), NULL);

    // Fast signature check: skip full lifted pipeline during 120 Hz steady-state frames.
    NSMutableString *sig = [NSMutableString stringWithFormat:@"m=%ld|hs=%d|hd=%d|%.0fx%.0f|d=%p|n=%lu",
                            (long)mode, hideStrips ? 1 : 0, hideDock ? 1 : 0,
                            containerBounds.size.width, containerBounds.size.height,
                            draggingItem, (unsigned long)rawItems.count];
    NSMutableArray<BP27AutoLayoutItem *> *layoutItems = [NSMutableArray arrayWithCapacity:rawItems.count];
    NSMutableDictionary<NSString *, id> *keyToRaw = [NSMutableDictionary dictionaryWithCapacity:rawItems.count];

    for (NSUInteger i = 0; i < rawItems.count; i++) {
        id raw = rawItems[i];
        CGPoint c = ((CGPoint (*)(id, SEL, id))objc_msgSend)(model, @selector(centerForItem:), raw);
        CGSize s = ((CGSize (*)(id, SEL, id))objc_msgSend)(model, @selector(sizeForItem:), raw);
        if (s.width <= 1.0 || s.height <= 1.0) continue;
        NSString *k = bp27_item_key(raw, i);
        [sig appendFormat:@"|%@:%.0f,%.0f,%.0f,%.0f", k, c.x, c.y, s.width, s.height];
        BP27AutoLayoutItem *li = [[BP27AutoLayoutItem alloc] initWithIdentifier:k size:s position:c];
        [layoutItems addObject:li];
        keyToRaw[k] = raw;
    }
    if (layoutItems.count == 0) return model;
    if (gLastSig && [gLastSig isEqualToString:sig]) {
        // Re-apply cached 27.3.1 computed layout onto the fresh SBChamoisOverlappingModel!
        // Previously returning raw `model` dropped right-edge/corner pinning on Call 2+.
        if (gLastChanged && gLastCenters.count > 0 &&
            [model respondsToSelector:@selector(centersForItems)] &&
            [model respondsToSelector:@selector(setCentersForItems:)]) {
            NSMutableDictionary *centers = [((NSDictionary *(*)(id, SEL))objc_msgSend)(model, @selector(centersForItems)) mutableCopy];
            if (centers) {
                for (NSString *k in gLastCenters) {
                    id raw = keyToRaw[k];
                    if (raw) centers[raw] = gLastCenters[k];
                }
                ((void (*)(id, SEL, id))objc_msgSend)(model, @selector(setCentersForItems:), centers);
            }
        }
        if (gLastPartial.count > 0 &&
            [model respondsToSelector:@selector(partiallyOccludedForItems)] &&
            [model respondsToSelector:@selector(setPartiallyOccludedForItems:)]) {
            NSMutableDictionary *partial = [((NSDictionary *(*)(id, SEL))objc_msgSend)(model, @selector(partiallyOccludedForItems)) mutableCopy];
            if (partial) {
                for (NSString *k in gLastPartial) {
                    id raw = keyToRaw[k];
                    if (raw) partial[raw] = gLastPartial[k];
                }
                ((void (*)(id, SEL, id))objc_msgSend)(model, @selector(setPartiallyOccludedForItems:), partial);
            }
        }
        if (gLastFull.count > 0 &&
            [model respondsToSelector:@selector(fullyOccludedForItems)] &&
            [model respondsToSelector:@selector(setFullyOccludedForItems:)]) {
            NSMutableDictionary *full = [((NSDictionary *(*)(id, SEL))objc_msgSend)(model, @selector(fullyOccludedForItems)) mutableCopy];
            if (full) {
                for (NSString *k in gLastFull) {
                    id raw = keyToRaw[k];
                    if (raw) full[raw] = gLastFull[k];
                }
                ((void (*)(id, SEL, id))objc_msgSend)(model, @selector(setFullyOccludedForItems:), full);
            }
        }
        if (!CGRectIsEmpty(gLastBoundingBox) && [model respondsToSelector:@selector(setBoundingBox:)]) {
            ((void (*)(id, SEL, CGRect))objc_msgSend)(model, @selector(setBoundingBox:), gLastBoundingBox);
        }
        return model;
    }
    gLastSig = [sig copy];

    BP27WindowingConfig *cfg = [BP27WindowingConfig defaultConfigForContainerBounds:containerBounds screenScale:2.0];
    cfg.statusBarHeight = 24.0;
    cfg.dockHeightWithPadding = hideDock ? 0.0 : 116.0;
    cfg.preferStripVisible = !hideStrips;
    cfg.preferDockVisible = !hideDock;

    BP27AutoLayoutSpace *space = [[BP27AutoLayoutSpace alloc] initWithItems:layoutItems];
    space.configuration = cfg;
    BP27FlexibleWindowingAutoLayoutController *ctl = BP27_SharedLayoutController();
    uint64_t selfP = (uint64_t)(uintptr_t)ctl;
    uint64_t spaceP = (uint64_t)(uintptr_t)space;
    uint64_t cfgP = (uint64_t)(uintptr_t)cfg;

    // 1. Run lifted 27.3.1 _boundingBoxForSpace:configuration:
    BP27Rect27 boxR = bp27_al_boundingBoxForSpace(selfP, 0ULL, spaceP, cfgP);
    CGRect box = CGRectMake(boxR.x, boxR.y, boxR.w, boxR.h);
    if (CGRectIsEmpty(box) || CGRectIsNull(box)) return model;
    double minTop = MAX(containerBounds.origin.y + cfg.statusBarHeight, containerBounds.origin.y);
    if (box.origin.y < minTop) {
        double deltaY = minTop - box.origin.y;
        box.origin.y = minTop;
        box.size.height = MAX(100.0, box.size.height - deltaY);
    }
    space.boundingBox = box;

    // 2. Run lifted 27.3.1 _isStripVisible / _isDockVisible / _stageAreaForBoundingBox
    BOOL stripVis = (!hideStrips) &&
        (bp27_al_isStripVisible(selfP, 0ULL, cfgP, 0ULL, box.origin.x, box.origin.y, box.size.width, box.size.height, 0.0) != 0);
    BOOL dockVis  = (!hideDock) &&
        (bp27_al_isDockVisible(selfP, 0ULL, cfgP, 0ULL, box.origin.x, box.origin.y, box.size.width, box.size.height) != 0);
    space.stripVisible = stripVis;
    space.dockVisible = dockVis;

    BP27Rect27 stageR = bp27_al_stageAreaForBoundingBox(selfP, 0ULL, cfgP, 0ULL, box.origin.x, box.origin.y, box.size.width, box.size.height, stripVis ? cfg.stripWidth : 0.0);
    CGRect stage = CGRectMake(stageR.x, stageR.y, stageR.w, stageR.h);
    if (!CGRectIsEmpty(stage) && !CGRectIsNull(stage)) {
        if (stage.origin.y < minTop) {
            double deltaY = minTop - stage.origin.y;
            stage.origin.y = minTop;
            stage.size.height = MAX(100.0, stage.size.height - deltaY);
        }
        space.stageArea = stage;
    }

    // Also run lifted 27.3.1 _snapSizeOfItem:ifNecessaryForSpace:... alongside position snap when dragging.
    if (draggingItem) {
        NSUInteger di = [rawItems indexOfObject:draggingItem];
        if (di != NSNotFound && di < layoutItems.count) {
            NSInteger snappedMask = 0;
            bp27_al_snapPositionIfNecessary(selfP, 0ULL, (uint64_t)(uintptr_t)layoutItems[di], spaceP, cfgP, (uint64_t)(uintptr_t)&snappedMask);
        }
    }

    // 4. Run lifted 27.3.1 occlusion, occupied area, groupings, owned edges & compacted frames.
    bp27_al_updateOcclusion(selfP, 0ULL, spaceP, containerBounds.origin.x, containerBounds.origin.y, containerBounds.size.width, containerBounds.size.height);
    bp27_al_updateOccupiedArea(selfP, 0ULL, spaceP, cfgP);
    bp27_al_updateGroupings(selfP, 0ULL, spaceP, cfgP);
    bp27_al_updateOwnedRectEdges(selfP, 0ULL, spaceP, cfgP);
    bp27_al_updateCompactedFrames(selfP, 0ULL, spaceP, cfgP);

    // Keep a single non-maximized Stage Manager window clear of the left Recent Apps strip,
    // or pin it directly into the user's explicitly selected Move & Resize tiling zone.
    if (draggingItem) {
        gTiledBundleID = nil;
        gTiledZone = -1;
    }
    if (!draggingItem && layoutItems.count == 1 && containerBounds.size.width > 400.0) {
        BP27AutoLayoutItem *only = layoutItems[0];
        BOOL pinned = NO;
        BOOL wideStrip = (mode == BP27WindowingModeStageManager && !hideStrips && stripVis && containerBounds.size.width > 900.0);
        if (gTiledBundleID.length && gTiledZone > 0 && [only.identifier containsString:gTiledBundleID]) {
            double stripClear = wideStrip ? MAX(cfg.stripWidth + 16.0, 120.0) : 12.0;
            double topClear = 24.0;
            double botClear = (!hideDock && dockVis) ? 104.0 : 12.0;
            pinned = bp27_apply_tiled_zone_center(only, containerBounds, stripClear, topClear, botClear, gTiledZone);
            if (pinned) {
                space.boundingBox = CGRectMake(only.position.x - only.size.width * 0.5,
                                               only.position.y - only.size.height * 0.5,
                                               only.size.width, only.size.height);
            }
        }
        if (!pinned && wideStrip) {
            double stripClear = MAX(cfg.stripWidth + 16.0, 120.0);
            double maxRight = CGRectGetMaxX(containerBounds) - 12.0;
            double left = only.position.x - only.size.width * 0.5;
            if (left < stripClear && only.size.width <= (maxRight - stripClear)) {
                double shift = stripClear - left;
                only.position = CGPointMake(only.position.x + shift, only.position.y);
                space.boundingBox = CGRectOffset(space.boundingBox, shift, 0.0);
            }
        }
    }

    // 5. Write computed 27.3.1 positions, sizes, occlusion flags & boundingBox back into 16.0's model.
    NSMutableDictionary *centers = [model respondsToSelector:@selector(centersForItems)]
        ? [((NSDictionary *(*)(id, SEL))objc_msgSend)(model, @selector(centersForItems)) mutableCopy] : nil;
    NSMutableDictionary *partial = [model respondsToSelector:@selector(partiallyOccludedForItems)]
        ? [((NSDictionary *(*)(id, SEL))objc_msgSend)(model, @selector(partiallyOccludedForItems)) mutableCopy] : nil;
    NSMutableDictionary *full = [model respondsToSelector:@selector(fullyOccludedForItems)]
        ? [((NSDictionary *(*)(id, SEL))objc_msgSend)(model, @selector(fullyOccludedForItems)) mutableCopy] : nil;

    BOOL anyDelta = NO;
    NSMutableString *deltaDesc = [NSMutableString string];
    NSMutableDictionary<NSString *, NSValue *> *cachedCenters = [NSMutableDictionary dictionaryWithCapacity:layoutItems.count];
    NSMutableDictionary<NSString *, NSNumber *> *cachedPartial = [NSMutableDictionary dictionaryWithCapacity:layoutItems.count];
    NSMutableDictionary<NSString *, NSNumber *> *cachedFull = [NSMutableDictionary dictionaryWithCapacity:layoutItems.count];
    for (BP27AutoLayoutItem *li in layoutItems) {
        id raw = keyToRaw[li.identifier];
        if (!raw) continue;
        cachedCenters[li.identifier] = [NSValue valueWithCGPoint:li.position];
        cachedPartial[li.identifier] = @(li.isOverlapped);
        cachedFull[li.identifier] = @(li.isFullyOccluded);
        if (centers) {
            CGPoint origC = ((CGPoint (*)(id, SEL, id))objc_msgSend)(model, @selector(centerForItem:), raw);
            if (fabs(origC.x - li.position.x) > 0.5 || fabs(origC.y - li.position.y) > 0.5) {
                centers[raw] = [NSValue valueWithCGPoint:li.position];
                anyDelta = YES;
                if (deltaDesc.length < 240) {
                    [deltaDesc appendFormat:@" %@:(%.0f,%.0f)->(%.0f,%.0f)",
                     li.identifier, origC.x, origC.y, li.position.x, li.position.y];
                }
            }
        }
        if (partial) partial[raw] = @(li.isOverlapped);
        if (full)    full[raw] = @(li.isFullyOccluded);
    }
    gLastCenters = [cachedCenters copy];
    gLastPartial = [cachedPartial copy];
    gLastFull = [cachedFull copy];
    gLastBoundingBox = space.boundingBox;
    gLastChanged = anyDelta;

    if (anyDelta && centers && [model respondsToSelector:@selector(setCentersForItems:)]) {
        ((void (*)(id, SEL, id))objc_msgSend)(model, @selector(setCentersForItems:), centers);
    }
    if (partial && [model respondsToSelector:@selector(setPartiallyOccludedForItems:)]) {
        ((void (*)(id, SEL, id))objc_msgSend)(model, @selector(setPartiallyOccludedForItems:), partial);
    }
    if (full && [model respondsToSelector:@selector(setFullyOccludedForItems:)]) {
        ((void (*)(id, SEL, id))objc_msgSend)(model, @selector(setFullyOccludedForItems:), full);
    }
    if ([model respondsToSelector:@selector(setBoundingBox:)]) {
        ((void (*)(id, SEL, CGRect))objc_msgSend)(model, @selector(setBoundingBox:), space.boundingBox);
    }

    if (anyDelta) {
        BP27_Log("lift27", @"27.3.1 AutoLayout LIVE (n=%lu occ=%.2f groups=%lu strip=%d dock=%d moved=%d box=%.0f,%.0f %.0fx%.0f)%@",
                 (unsigned long)layoutItems.count, space.occupiedAreaPercentage,
                 (unsigned long)space.groups.count, stripVis ? 1 : 0, dockVis ? 1 : 0,
                 anyDelta ? 1 : 0,
                 space.boundingBox.origin.x, space.boundingBox.origin.y,
                 space.boundingBox.size.width, space.boundingBox.size.height,
                 deltaDesc);
    }
    return model;
}
