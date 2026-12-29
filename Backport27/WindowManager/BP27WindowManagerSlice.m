// BP27WindowManagerSlice.m - Registers Backport27's Slice 4 WindowManager core in SpringBoard.
// Zero singletons called during constructor.

#import "Compat/BP27Compat.h"
#import "WindowManager/BP27FlexibleLayout.h"

extern void BP27_RegisterSwitcherAnimations(void);
extern void BP27_RegisterWindowingAdapter(void);
extern void BP27_RegisterSwitcherLiveFixes(void);
extern void BP27_RegisterSwitcherPhase5(void);
extern void BP27_RegisterMilestoneC(void);
extern void BP27_RegisterWave2(void);
extern void BP27_RegisterWave3(void);
extern void BP27_RegisterWave4(void);
extern void BP27_RegisterWave5(void);
extern void BP27_RegisterWave7(void);
extern void BP27_RegisterWave8(void);
extern void BP27_RegisterFullHooks(void);
extern void BP27_RegisterBigHooks(void);
extern void BP27_RegisterBlockHooks(void);
extern void BP27_RegisterExtHooks(void);
extern void BP27_RegisterExt2Hooks(void);
extern void BP27_RegisterExt3Hooks(void);
extern void BP27_RegisterExt4Hooks(void);
extern void BP27_RegisterExt5Hooks(void);
extern void BP27_RegisterExt6Hooks(void);
extern void BP27_RegisterExt7Hooks(void);
extern void BP27_RegisterExt8Hooks(void);
extern void BP27_RegisterExt9Hooks(void);
extern void BP27_RegisterExt10Hooks(void);
extern void BP27_RegisterExt11Hooks(void);
extern void BP27_RegisterExt12Hooks(void);
extern void BP27_RegisterExt13Hooks(void);
extern void BP27_RegisterExt14Hooks(void);
extern void BP27_RegisterExt15Hooks(void);
extern void BP27_RegisterExt16Hooks(void);
extern void BP27_RegisterExt17Hooks(void);
extern void BP27_RegisterExt18Hooks(void);
extern void BP27_RegisterExt19Hooks(void);
extern void BP27_RegisterExt20Hooks(void);
extern void BP27_RegisterExt21Hooks(void);
extern void BP27_RegisterExt22Hooks(void);
extern void BP27_RegisterExt23Hooks(void);
extern const char *bp27_wave1_preflight_all(void);

void BP27_RegisterWindowManagerSlice(void) {
    if (!BP27_SwitchEnabled("window_manager")) {
        BP27_DebugLog("wm", @"window_manager disabled by kill switch");
        return;
    }
    BP27_RegisterSwitcherAnimations();
    BP27_RegisterWindowingAdapter();
    BP27_RegisterSwitcherLiveFixes();
    BP27_RegisterSwitcherPhase5();
    BP27_RegisterMilestoneC();
    BP27_RegisterWave2();
    BP27_RegisterWave3();
    BP27_RegisterWave4();
    BP27_RegisterWave5();
    BP27_RegisterWave7();
    BP27_RegisterWave8();
    BP27_RegisterFullHooks();
    BP27_RegisterBigHooks();
    BP27_RegisterBlockHooks();
    BP27_RegisterExtHooks();
    BP27_RegisterExt2Hooks();
    BP27_RegisterExt3Hooks();
    BP27_RegisterExt4Hooks();
    BP27_RegisterExt5Hooks();
    BP27_RegisterExt6Hooks();
    BP27_RegisterExt7Hooks();
    BP27_RegisterExt8Hooks();
    BP27_RegisterExt9Hooks();
    BP27_RegisterExt10Hooks();
    BP27_RegisterExt11Hooks();
    BP27_RegisterExt12Hooks();
    BP27_RegisterExt13Hooks();
    BP27_RegisterExt14Hooks();
    BP27_RegisterExt15Hooks();
    BP27_RegisterExt16Hooks();
    BP27_RegisterExt17Hooks();
    BP27_RegisterExt18Hooks();
    BP27_RegisterExt19Hooks();
    BP27_RegisterExt20Hooks();
    BP27_RegisterExt21Hooks();
    BP27_RegisterExt22Hooks();
    BP27_RegisterExt23Hooks();
    if (BP27_SwitchEnabled("lift_windowing")) {
        const char *miss = bp27_wave1_preflight_all();
        if (!miss) {
            BP27_Log("w1", @"BP27Wave1Lift preflight OK (6/6 lifted 27.3.1 SBWindowing* methods ready)");
        } else {
            BP27_Anomaly("w1", @"BP27Wave1Lift preflight missing: %s", miss);
        }
    }
    BP27_Log("wm", @"Slice 4 live Windowed Apps + Stage Manager engine + lifted Waves 0-8 + FullPass registered");
}
