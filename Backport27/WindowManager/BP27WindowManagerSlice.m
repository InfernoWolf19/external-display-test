// BP27WindowManagerSlice.m - Registers Backport27's Slice 4 WindowManager core in SpringBoard.
// Zero singletons called during constructor.

#import "Compat/BP27Compat.h"
#import "WindowManager/BP27FlexibleLayout.h"

extern void BP27_RegisterSwitcherAnimations(void);
extern void BP27_RegisterWindowingAdapter(void);
extern void BP27_RegisterSwitcherLiveFixes(void);
extern void BP27_RegisterSwitcherPhase5(void);
extern void BP27_RegisterMilestoneC(void);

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
    BP27_Log("wm", @"Slice 4 live Windowed Apps + Stage Manager engine + lifted Milestones B/C registered");
}
