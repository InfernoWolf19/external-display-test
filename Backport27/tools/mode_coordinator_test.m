// mode_coordinator_test.m - Host unit tests for BP27WindowingModeCoordinator.
// Build & run on macOS:
//   clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation -IBackport27 \
//     Backport27/WindowManager/BP27WindowingModeCoordinator.m Backport27/tools/mode_coordinator_test.m \
//     -o /tmp/mode_coordinator_test && /tmp/mode_coordinator_test

#import <Foundation/Foundation.h>
#import "WindowManager/BP27WindowingModeCoordinator.h"
#include <stdio.h>

static int gFails;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); gFails++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSString *suite = [NSString stringWithFormat:@"com.infernowolf19.backport27.test.%d", (int)getpid()];
        NSUserDefaults *defs = [[NSUserDefaults alloc] initWithSuiteName:suite];
        [defs removePersistentDomainForName:suite];

        printf("1. canonical truth table (Off / WindowedApps / StageManager)\n");
        BP27ModeResolution rOff = [BP27WindowingModeCoordinator resolveFromMedusa:NO chamois:NO];
        CHECK(rOff.mode == BP27WindowingModeOff && !rOff.usesFlexibleWindowing && !rOff.allowsClassicSplitView && !rOff.conflictRepaired);
        BP27ModeResolution rWin = [BP27WindowingModeCoordinator resolveFromMedusa:YES chamois:NO];
        CHECK(rWin.mode == BP27WindowingModeWindowed && rWin.usesFlexibleWindowing && !rWin.allowsClassicSplitView && !rWin.conflictRepaired);
        BP27ModeResolution rSM = [BP27WindowingModeCoordinator resolveFromMedusa:YES chamois:YES];
        CHECK(rSM.mode == BP27WindowingModeStageManager && rSM.usesFlexibleWindowing && !rSM.allowsClassicSplitView && !rSM.conflictRepaired);

        printf("2. contradictory persisted state repair (chamois=YES, medusa=NO -> StageManager)\n");
        [defs setBool:NO forKey:kBP27KeyMedusaMultitaskingEnabled];
        [defs setBool:YES forKey:kBP27KeyChamoisWindowingEnabled];
        BP27WindowingModeCoordinator *coord = [[BP27WindowingModeCoordinator alloc] initWithDefaults:defs];
        CHECK(coord.currentMode == BP27WindowingModeStageManager);
        CHECK([defs boolForKey:kBP27KeyMedusaMultitaskingEnabled] == YES);
        CHECK([defs boolForKey:kBP27KeyChamoisWindowingEnabled] == YES);

        printf("3. Stage Manager CC toggle preserves previous non-stage mode (WindowedApps)\n");
        BOOL applied = NO;
        [coord applyMode:BP27WindowingModeWindowed externalDisplayConnected:NO didApply:&applied];
        CHECK(applied && coord.currentMode == BP27WindowingModeWindowed);
        [coord toggleStageManagerEnabled:YES externalDisplayConnected:NO didApply:&applied];
        CHECK(applied && coord.currentMode == BP27WindowingModeStageManager);
        CHECK(coord.previousNonStageMode == BP27WindowingModeWindowed);
        [coord toggleStageManagerEnabled:NO externalDisplayConnected:NO didApply:&applied];
        CHECK(applied && coord.currentMode == BP27WindowingModeWindowed);
        CHECK([defs boolForKey:kBP27KeyMedusaMultitaskingEnabled] == YES);
        CHECK([defs boolForKey:kBP27KeyChamoisWindowingEnabled] == NO);

        printf("4. external display mirroring sync policy\n");
        [defs setBool:YES forKey:kBP27KeySyncExternalMirroring];
        BP27ModeResolution toOff = [coord applyMode:BP27WindowingModeOff externalDisplayConnected:YES didApply:&applied];
        CHECK(toOff.hasMirroringRecommendation && toOff.recommendedMirroringEnabled == YES);
        BP27ModeResolution toWin = [coord applyMode:BP27WindowingModeWindowed externalDisplayConnected:YES didApply:&applied];
        CHECK(toWin.hasMirroringRecommendation && toWin.recommendedMirroringEnabled == NO);
        BP27ModeResolution winToSM = [coord applyMode:BP27WindowingModeStageManager externalDisplayConnected:YES didApply:&applied];
        CHECK(!winToSM.hasMirroringRecommendation);

        [defs setBool:NO forKey:kBP27KeySyncExternalMirroring];
        BP27ModeResolution noSync = [coord applyMode:BP27WindowingModeOff externalDisplayConnected:YES didApply:&applied];
        CHECK(!noSync.hasMirroringRecommendation);

        printf("5. display names match native 27.3.1 labels\n");
        CHECK([[BP27WindowingModeCoordinator displayNameForMode:BP27WindowingModeOff] isEqualToString:@"Off"]);
        CHECK([[BP27WindowingModeCoordinator displayNameForMode:BP27WindowingModeWindowed] isEqualToString:@"Windowed Apps"]);
        CHECK([[BP27WindowingModeCoordinator displayNameForMode:BP27WindowingModeStageManager] isEqualToString:@"Stage Manager"]);

        [defs removePersistentDomainForName:suite];
        printf(gFails ? "FAILED: %d check(s)\n" : "all mode coordinator checks passed\n", gFails);
        return gFails ? 1 : 0;
    }
}
