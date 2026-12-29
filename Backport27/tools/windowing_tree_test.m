// windowing_tree_test.m - macOS host test suite verifying all 24 BP27WindowingTree classes
// + BP27WindowingSettings defaults (exact 27.3.1 constants).
// Build: clang -fobjc-arc -IBackport27 -framework Foundation -framework CoreGraphics \
//        Backport27/WindowManager/BP27FlexibleLayout.m Backport27/WindowManager/BP27WindowingTree.m \
//        Backport27/tools/windowing_tree_test.m -o /tmp/windowing_tree_test && /tmp/windowing_tree_test

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "WindowManager/BP27WindowingTree.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

static int approx(double a, double b) { return fabs(a - b) < 1e-4; }
void BP27_LiftRegisterClassAlias(NSString *name27, Class targetCls) { (void)name27; (void)targetCls; }

int main(void) {
    @autoreleasepool {
        // 1. Verified 27.3.1 SBSwitcherWindowingSettings defaults
        BP27WindowingSettings *st = [BP27WindowingSettings sharedSettings];
        assert(approx(st.switcherCornerRadius, 10.0));
        assert(approx(st.minimumWindowWidthDuringPairResize, 300.0));
        assert(approx(st.pairResizeGestureTranslationBeforeMinimization, 200.0));
        assert(approx(st.pairResizeRubberbandingRangeWhenMinimizationIsPossible, 100.0));
        assert(approx(st.switcherPileCompactingFactor, 0.6));
        assert(approx(st.paddingAboveDockToDisallowDropBoundsHeightPercentage, 0.04));
        assert(approx(st.edgePadding, 0.0) && approx(st.fullScreenSnapPadding, 5.0));
        assert(approx(st.interItemPadding, 10.0) && approx(st.singleAppCenterPadding, 20.0));
        printf("1. SBSwitcherWindowingSettings defaults\n");

        // 2. Layout format parser & adapter (split / thirds / quarters / ratio / 7-app windowed)
        BP27WindowingLayoutFormatAdapter *ad = [BP27WindowingLayoutFormatAdapter new];
        NSError *err = nil;
        CGRect bounds = CGRectMake(0, 0, 1194, 834);
        BOOL ok1 = [ad parse:@"split" bundleIdentifiers:@[@"a", @"b"] containerBounds:bounds screenScale:2.0 error:&err];
        assert(ok1);
        assert(ad.layoutRequests.count == 2 && ad.layoutRoleToFrame.count == 2);
        BOOL ok2 = [ad parse:@"0.33:0.67" bundleIdentifiers:@[@"a", @"b"] containerBounds:bounds screenScale:2.0 error:&err];
        assert(ok2);
        CGRect rf0, rf1;
        [ad.layoutRoleToFrame[@1] getValue:&rf0];
        [ad.layoutRoleToFrame[@2] getValue:&rf1];
        assert(rf1.size.width > rf0.size.width * 1.9);
        NSArray *eight = @[@"1",@"2",@"3",@"4",@"5",@"6",@"7",@"8"];
        BOOL ok3 = [ad parse:@"windowed" bundleIdentifiers:eight containerBounds:bounds screenScale:2.0 error:&err];
        assert(ok3);
        assert(ad.layoutRequests.count == 7); // capped at 16.0's verified 7 non-center roles
        printf("2. SBWindowingLayoutFormatParser & Adapter (incl. 7-app cap)\n");

        // 3. Personality & state model rebuild + single-window corner/shadow suppression
        BP27WindowingSwitcherPersonality *p = [[BP27WindowingSwitcherPersonality alloc] initWithBounds:bounds screenScale:2.0];
        BP27AutoLayoutItem *full = [[BP27AutoLayoutItem alloc] initWithIdentifier:@"com.apple.Safari" size:bounds.size position:CGPointMake(597, 417)];
        [p rebuildStateModelForItems:@[full] stripIdentifiers:@[@"com.apple.Mail"] preferStripHidden:YES preferDockHidden:YES];
        assert([p.stateModel.strip containsIdentifier:@"com.apple.Mail"]);
        BP27WindowingItemViewModel *vm = [p windowingViewModelForAppLayout:@"com.apple.Safari"];
        assert(vm != nil && approx(vm.cornerRadius, 0.0) && approx(vm.shadowOpacity, 0.0));
        CGSize fit = [p sceneFittingSize:CGSizeMake(100, 100) minimumSize:CGSizeMake(320, 240)];
        assert(approx(fit.width, 320.0) && approx(fit.height, 240.0));
        printf("3. SBWindowingSwitcherPersonality, StateModel, Strip & ViewModel\n");

        // 4. Drag modifier edge-zone detection & snap-on-release
        BP27WindowingConfig *cfg = [BP27WindowingConfig defaultConfigForContainerBounds:bounds screenScale:2.0];
        BP27FlexibleWindowingWindowDragSwitcherModifier *drag = [[BP27FlexibleWindowingWindowDragSwitcherModifier alloc]
            initWithIdentifier:@"a" initialFrame:CGRectMake(200, 100, 600, 500) space:p.activeSpace config:cfg];
        assert([drag tilingZoneForPointerLocation:CGPointMake(4, 300) inStageArea:bounds] == BP27TilingZoneLeftHalf);
        assert([drag tilingZoneForPointerLocation:CGPointMake(1190, 300) inStageArea:bounds] == BP27TilingZoneRightHalf);
        assert([drag tilingZoneForPointerLocation:CGPointMake(600, 4) inStageArea:bounds] == BP27TilingZoneFullScreen);
        assert([drag tilingZoneForPointerLocation:CGPointMake(4, 4) inStageArea:bounds] == BP27TilingZoneTopLeftQuarter);
        BP27WindowingModifierActivity *act = [BP27WindowingModifierActivity activityWithType:@"windowDrag" target:@"a" phase:2];
        act.location = CGPointMake(4, 300);
        assert([drag handleEvent:act] != nil && drag.previewTilingZone == BP27TilingZoneLeftHalf);
        printf("4. SBFlexibleWindowingWindowDragSwitcherModifier\n");

        // 5. Resize modifier pair-resize min width (300pt) & 200pt minimization threshold
        BP27FlexibleWindowingItemResizeGestureSwitcherModifier *rz = [[BP27FlexibleWindowingItemResizeGestureSwitcherModifier alloc]
            initWithIdentifier:@"a" initialFrame:CGRectMake(0, 0, 400, 600) pairedIdentifier:@"b" space:p.activeSpace config:cfg];
        BP27WindowingModifierActivity *ra = [BP27WindowingModifierActivity activityWithType:@"windowResize" target:@"a" phase:1];
        ra.resizeEdges = BP27SnappedEdgeRight;
        ra.translation = CGPointMake(-320, 0); // target width = 80 -> 220pt below minW 300 -> minimize!
        [rz handleEvent:ra];
        assert(approx(rz.currentFrame.size.width, 300.0) && rz.wantsMinimization == YES);
        printf("5. SBFlexibleWindowingItemResizeGestureSwitcherModifier\n");

        // 6. Home gesture, Arc swipe, App Expose, Dock-to-Stage zoom, Usage metric
        BP27FlexibleWindowingHomeGestureSwitcherModifier *hg = [BP27FlexibleWindowingHomeGestureSwitcherModifier new];
        assert([hg computeDestinationForTranslation:CGPointMake(0, -120) velocity:CGPointMake(0, -900) bounds:bounds] == 1);
        assert([hg computeDestinationForTranslation:CGPointMake(0, -200) velocity:CGPointMake(0, -40) bounds:bounds] == 2);
        assert([hg computeDestinationForTranslation:CGPointMake(0, -30) velocity:CGPointMake(0, 0) bounds:bounds] == 0);
        BP27FlexibleWindowingArcSwipeSwitcherModifier *arc = [[BP27FlexibleWindowingArcSwipeSwitcherModifier alloc]
            initWithIdentifiers:@[@"a", @"b", @"c"] initial:@"b"];
        BP27WindowingModifierActivity *aa = [BP27WindowingModifierActivity activityWithType:@"arcSwipe" target:@"b" phase:2];
        aa.translation = CGPointMake(120, 0);
        [arc handleEvent:aa];
        assert([arc.selectedIdentifier isEqualToString:@"c"]);
        BP27FlexibleWindowingToAppExposeWindowingModifier *ex = [BP27FlexibleWindowingToAppExposeWindowingModifier new];
        assert([ex exposedFramesForSpace:p.activeSpace config:cfg].count == 1);
        BP27DockToStageZoomWindowingModifier *dz = [BP27DockToStageZoomWindowingModifier new];
        dz.sourceDockFrame = CGRectMake(500, 800, 60, 60);
        dz.targetStageFrame = CGRectMake(100, 100, 800, 600);
        dz.zoomProgress = 0.5;
        CGRect mid = [dz interpolatedFrame];
        assert(approx(mid.origin.x, 300.0) && approx(mid.size.width, 430.0));
        BP27WindowingUsageMetric *um = [BP27WindowingUsageMetric new];
        [um recordStageItems:@[full]];
        assert(um.transitionCount == 1 && um.trackedItems.count == 1);
        [um reset];
        assert(um.transitionCount == 0);
        printf("6. HomeGesture, ArcSwipe, AppExpose, DockToStageZoom, UsageMetric\n");
        printf("all windowing tree checks passed\n");
    }
    return 0;
}
