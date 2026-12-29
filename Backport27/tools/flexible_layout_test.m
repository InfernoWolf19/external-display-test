// Host unit test for BP27FlexibleLayout (SBFlexibleWindowingAutoLayoutController 27.3.1 geometry engine).
// Build & run on macOS:
//   clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation -framework CoreGraphics \
//     -IBackport27 Backport27/WindowManager/BP27FlexibleLayout.m Backport27/tools/flexible_layout_test.m \
//     -o /tmp/bp27_layout_test && /tmp/bp27_layout_test

#import <Foundation/Foundation.h>
#import "WindowManager/BP27FlexibleLayout.h"
#include <math.h>
#include <stdio.h>

static int gFails;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); gFails++; } } while (0)
#define NEAR(a, b, tol) (fabs((double)(a) - (double)(b)) <= (tol))

int main(void) {
    @autoreleasepool {
        // M2 iPad Pro 11" landscape logical bounds (1194 x 834)
        CGRect bounds = CGRectMake(0, 0, 1194, 834);
        BP27WindowingConfig *cfg = [BP27WindowingConfig defaultConfigForContainerBounds:bounds screenScale:2.0];
        BP27FlexibleWindowingAutoLayoutController *ctl = [BP27FlexibleWindowingAutoLayoutController new];

        printf("1. stage area & auto-hide strip/dock\n");
        BP27AutoLayoutItem *a = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"app.a" size:CGSizeMake(480, 520) position:CGPointMake(460, 380)];
        BP27AutoLayoutSpace *s0 = [[BP27AutoLayoutSpace alloc] initWithItems:@[a]];
        BP27AutoLayoutSpace *r1 = [ctl spaceByPerformingFlexibleAutoLayoutWithSpace:s0 configuration:cfg
                                                                            options:BP27AutoLayoutOptionNone
                                                       itemsNeedingPositionSnapping:nil
                                                           itemsNeedingSizeSnapping:nil];
        CHECK(r1.isStripVisible);
        CHECK(r1.isDockVisible);
        CHECK(NEAR(r1.stageArea.origin.x, cfg.stripWidth, 0.001));
        CHECK(NEAR(r1.stageArea.origin.y, cfg.statusBarHeight, 0.001));
        CHECK(NEAR(r1.stageArea.size.width, bounds.size.width - cfg.stripWidth, 0.001));
        CHECK(NEAR(r1.stageArea.size.height, bounds.size.height - cfg.statusBarHeight - cfg.dockHeightWithPadding, 0.001));

        // box.origin.y < statusBarHeight * 0.5 -> top collapses to 0.0 (27.3.1 0x22a677f68)
        CGRect topBox = CGRectMake(120, 10, 480, 520);
        CGRect topStage = [ctl stageAreaForBoundingBox:topBox configuration:cfg effectiveStripWidth:cfg.stripWidth slideOverItem:nil];
        CHECK(NEAR(topStage.origin.y, 0.0, 0.001));
        CHECK(NEAR(topStage.size.height, bounds.size.height - cfg.dockHeightWithPadding, 0.001));

        // prefersStripHidden (preferStripVisible == NO) keeps full width even when strip fits
        BP27WindowingConfig *noStrip = [cfg copy];
        noStrip.preferStripVisible = NO;
        CGRect nsStage = [ctl stageAreaForBoundingBox:CGRectMake(120, 40, 480, 520) configuration:noStrip effectiveStripWidth:noStrip.stripWidth slideOverItem:nil];
        CHECK(NEAR(nsStage.origin.x, 0.0, 0.001));
        CHECK(NEAR(nsStage.size.width, bounds.size.width, 0.001));

        printf("2. full-screen window hides strip & dock and owns all 4 corners\n");
        BP27AutoLayoutItem *fs = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"app.fs" size:bounds.size position:CGPointMake(bounds.size.width/2, bounds.size.height/2)];
        BP27AutoLayoutSpace *sfs = [[BP27AutoLayoutSpace alloc] initWithItems:@[fs]];
        BP27AutoLayoutSpace *rfs = [ctl spaceByPerformingFlexibleAutoLayoutWithSpace:sfs configuration:cfg
                                                                             options:BP27AutoLayoutOptionNone
                                                        itemsNeedingPositionSnapping:nil
                                                            itemsNeedingSizeSnapping:nil];
        CHECK(!rfs.isStripVisible);
        CHECK(!rfs.isDockVisible);
        CHECK(rfs.ownedDisplayRectCorners == BP27RectCornerAllCorners);
        CHECK(NEAR(rfs.occupiedAreaPercentage, 1.0, 0.001));

        printf("3. edge snapping + horizontal adjacency pairing -> split group\n");
        BP27AutoLayoutItem *left = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"app.left" size:CGSizeMake(580, 760) position:CGPointMake(305, 420)];
        BP27AutoLayoutItem *right = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"app.right" size:CGSizeMake(580, 760) position:CGPointMake(305 + 580 + 12 + 8, 420)];
        BP27AutoLayoutSpace *sp = [[BP27AutoLayoutSpace alloc] initWithItems:@[left, right]];
        BP27AutoLayoutSpace *rp = [ctl spaceByPerformingFlexibleAutoLayoutWithSpace:sp configuration:cfg
                                                                            options:BP27AutoLayoutOptionAllowPairing
                                                       itemsNeedingPositionSnapping:[NSSet setWithObject:@"app.right"]
                                                           itemsNeedingSizeSnapping:nil];
        BP27AutoLayoutItem *lOut = [rp itemWithIdentifier:@"app.left"];
        BP27AutoLayoutItem *rOut = [rp itemWithIdentifier:@"app.right"];
        CHECK(NEAR(CGRectGetMinX(rOut.frame) - CGRectGetMaxX(lOut.frame), cfg.interItemSpacing, 0.5));
        CHECK(rp.groups.count == 1);
        CHECK(rp.stageSpanningSplit != nil);

        printf("4. occlusion & full-occlusion detection (front-to-back order)\n");
        BP27AutoLayoutItem *front = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"app.front" size:CGSizeMake(700, 600) position:CGPointMake(500, 400)];
        BP27AutoLayoutItem *back = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"app.back" size:CGSizeMake(400, 350) position:CGPointMake(500, 400)];
        BP27AutoLayoutSpace *so = [[BP27AutoLayoutSpace alloc] initWithItems:@[front, back]];
        BP27AutoLayoutSpace *ro = [ctl spaceByPerformingFlexibleAutoLayoutWithSpace:so configuration:cfg
                                                                            options:BP27AutoLayoutOptionUpdateExpose | BP27AutoLayoutOptionCompactFrames
                                                       itemsNeedingPositionSnapping:nil
                                                           itemsNeedingSizeSnapping:nil];
        CHECK(![ro itemWithIdentifier:@"app.front"].isOverlapped);
        CHECK([ro itemWithIdentifier:@"app.back"].isOverlapped);
        CHECK([ro itemWithIdentifier:@"app.back"].isFullyOccluded);
        CHECK([ro itemWithIdentifier:@"app.front"].exposeScale > 0.0 && [ro itemWithIdentifier:@"app.front"].exposeScale <= 1.0);
        CHECK(!CGRectIsEmpty(ro.exposeBoundingBox));

        printf("5. tiling zones (halves, thirds, quarters)\n");
        CGRect stage = CGRectMake(116, 36, 1066, 690);
        CGRect lh = [ctl frameForTilingZone:BP27TilingZoneLeftHalf inStageArea:stage configuration:cfg];
        CGRect rh = [ctl frameForTilingZone:BP27TilingZoneRightHalf inStageArea:stage configuration:cfg];
        CHECK(NEAR(CGRectGetMaxX(rh), CGRectGetMaxX(stage), 0.5));
        CHECK(NEAR(CGRectGetMinX(rh) - CGRectGetMaxX(lh), cfg.interItemSpacing, 0.5));
        CGRect t1 = [ctl frameForTilingZone:BP27TilingZoneLeftThird inStageArea:stage configuration:cfg];
        CGRect t2 = [ctl frameForTilingZone:BP27TilingZoneCenterThird inStageArea:stage configuration:cfg];
        CGRect t3 = [ctl frameForTilingZone:BP27TilingZoneRightThird inStageArea:stage configuration:cfg];
        CHECK(NEAR(t1.size.width, t2.size.width, 0.5) && NEAR(t2.size.width, t3.size.width, 0.5));
        CHECK(NEAR(CGRectGetMaxX(t3), CGRectGetMaxX(stage), 0.5));
        CGRect q4 = [ctl frameForTilingZone:BP27TilingZoneBottomRightQuarter inStageArea:stage configuration:cfg];
        CHECK(NEAR(CGRectGetMaxX(q4), CGRectGetMaxX(stage), 0.5) && NEAR(CGRectGetMaxY(q4), CGRectGetMaxY(stage), 0.5));

        printf("6. minimum window size clamping\n");
        BP27AutoLayoutItem *tiny = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"app.tiny" size:CGSizeMake(100, 100) position:CGPointMake(500, 400)];
        BP27AutoLayoutSpace *rt = [ctl spaceByPerformingFlexibleAutoLayoutWithSpace:[[BP27AutoLayoutSpace alloc] initWithItems:@[tiny]]
                                                                      configuration:cfg options:0 itemsNeedingPositionSnapping:nil itemsNeedingSizeSnapping:nil];
        CHECK([rt itemWithIdentifier:@"app.tiny"].size.width >= cfg.minimumWindowWidth);
        CHECK([rt itemWithIdentifier:@"app.tiny"].size.height >= cfg.minimumWindowHeight);

        printf("7. exact union occupied area + multi-window full occlusion + Slide-Over rule (27.3.1 CGRegion parity)\n");
        // Two identical overlapping windows must occupy EXACTLY 1 window's area (never double-counted).
        BP27AutoLayoutItem *ov1 = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"ov1" size:CGSizeMake(500, 400) position:CGPointMake(500, 400)];
        BP27AutoLayoutItem *ov2 = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"ov2" size:CGSizeMake(500, 400) position:CGPointMake(500, 400)];
        BP27AutoLayoutSpace *rov = [ctl spaceByPerformingFlexibleAutoLayoutWithSpace:[[BP27AutoLayoutSpace alloc] initWithItems:@[ov1, ov2]]
                                                                       configuration:cfg options:0 itemsNeedingPositionSnapping:nil itemsNeedingSizeSnapping:nil];
        double expectedAreaPct = (500.0 * 400.0) / (bounds.size.width * bounds.size.height);
        CHECK(NEAR(rov.occupiedAreaPercentage, expectedAreaPct, 0.0005));

        // Two front windows side-by-side together cover rear window (neither covers it alone).
        BP27AutoLayoutItem *covL = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"covL" size:CGSizeMake(320, 400) position:CGPointMake(460, 400)];
        BP27AutoLayoutItem *covR = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"covR" size:CGSizeMake(320, 400) position:CGPointMake(740, 400)];
        BP27AutoLayoutItem *rear = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"rear" size:CGSizeMake(520, 320) position:CGPointMake(600, 400)];
        BP27AutoLayoutSpace *rcov = [ctl spaceByPerformingFlexibleAutoLayoutWithSpace:[[BP27AutoLayoutSpace alloc] initWithItems:@[covL, covR, rear]]
                                                                        configuration:cfg options:0 itemsNeedingPositionSnapping:nil itemsNeedingSizeSnapping:nil];
        CHECK([rcov itemWithIdentifier:@"rear"].isFullyOccluded);
        CHECK([rcov itemWithIdentifier:@"rear"].isOverlapped);
        CHECK([rcov itemWithIdentifier:@"rear"].sceneRelevancyHint == 2);

        // Slide-Over in front of a non-Slide-Over window sets sceneRelevancyHint=1 without overlapped=YES (27.3.1 0x22a676e90).
        BP27AutoLayoutItem *soItem = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"so" size:CGSizeMake(320, 600) position:CGPointMake(900, 400)];
        soItem.inSlideOver = YES;
        BP27AutoLayoutItem *bg = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"bg" size:CGSizeMake(600, 500) position:CGPointMake(650, 400)];
        BP27AutoLayoutSpace *rso = [ctl spaceByPerformingFlexibleAutoLayoutWithSpace:[[BP27AutoLayoutSpace alloc] initWithItems:@[soItem, bg]]
                                                                       configuration:cfg options:0 itemsNeedingPositionSnapping:nil itemsNeedingSizeSnapping:nil];
        CHECK([rso itemWithIdentifier:@"bg"].sceneRelevancyHint == 1);
        CHECK(![rso itemWithIdentifier:@"bg"].isOverlapped);
        CHECK(![rso itemWithIdentifier:@"bg"].isFullyOccluded);

        printf("8. front-to-back corner ownership (owned vs intersected) and overlapped exclusion from groups\n");
        BP27AutoLayoutItem *cFront = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"cFront" size:CGSizeMake(400, 400) position:CGPointMake(200, 200)];
        BP27AutoLayoutItem *cBack  = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"cBack"  size:CGSizeMake(400, 400) position:CGPointMake(200, 200)];
        BP27AutoLayoutSpace *rc = [ctl spaceByPerformingFlexibleAutoLayoutWithSpace:[[BP27AutoLayoutSpace alloc] initWithItems:@[cFront, cBack]]
                                                                      configuration:cfg options:0 itemsNeedingPositionSnapping:nil itemsNeedingSizeSnapping:nil];
        CHECK(([rc itemWithIdentifier:@"cFront"].ownedDisplayRectCorners & BP27RectCornerTopLeft) != 0);
        CHECK(([rc itemWithIdentifier:@"cBack"].ownedDisplayRectCorners & BP27RectCornerTopLeft) == 0);
        CHECK(([rc itemWithIdentifier:@"cBack"].intersectedDisplayRectCorners & BP27RectCornerTopLeft) != 0);
        CHECK(rc.groups.count == 0);

        printf("9. compacted frames pull toward container center by switcherPileCompactingFactor (0.6)\n");
        BP27AutoLayoutItem *pItem = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"pItem" size:CGSizeMake(400, 300) position:CGPointMake(200, 150)];
        BP27AutoLayoutSpace *rp2 = [ctl spaceByPerformingFlexibleAutoLayoutWithSpace:[[BP27AutoLayoutSpace alloc] initWithItems:@[pItem]]
                                                                       configuration:cfg options:BP27AutoLayoutOptionCompactFrames
                                                        itemsNeedingPositionSnapping:nil itemsNeedingSizeSnapping:nil];
        double expCX = CGRectGetMidX(bounds) + 0.6 * (200.0 - CGRectGetMidX(bounds));
        double expCY = CGRectGetMidY(bounds) + 0.6 * (150.0 - CGRectGetMidY(bounds));
        CHECK(NEAR([rp2 itemWithIdentifier:@"pItem"].compactedPosition.x, expCX, 0.01));
        CHECK(NEAR([rp2 itemWithIdentifier:@"pItem"].compactedPosition.y, expCY, 0.01));
        CHECK(NEAR(rp2.compactedBoundingBox.size.width, 400.0, 0.5));
        CHECK(NEAR(rp2.compactedBoundingBox.size.height, 300.0, 0.5));

        printf(gFails ? "FAILED: %d check(s)\n" : "all flexible layout checks passed\n", gFails);
        return gFails ? 1 : 0;
    }
}
