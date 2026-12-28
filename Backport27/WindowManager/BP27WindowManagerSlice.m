// BP27WindowManagerSlice.m - Registers Backport27's Slice 4 WindowManager core in SpringBoard.
// Zero singletons called during constructor.

#import "Compat/BP27Compat.h"
#import "WindowManager/BP27FlexibleLayout.h"

extern void BP27_RegisterSwitcherAnimations(void);

void BP27_RegisterWindowManagerSlice(void) {
    if (!BP27_SwitchEnabled("window_manager")) {
        BP27_DebugLog("wm", @"window_manager disabled by kill switch");
        return;
    }
    BP27_RegisterSwitcherAnimations();
    BP27_Log("wm", @"Slice 4 FlexibleWindowing layout engine + 27.3.1 switcher animations registered");
}
