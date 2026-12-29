// BP27CoreEntry.m - Single constructor entrypoint for Backport27Core.dylib.
// Calls BP27_InitPaths() first, checks target build (20A8372), and never touches SpringBoard singletons here.

#import "Compat/BP27Compat.h"
#import "Display/BP27DisplaySlice.h"
#import "WindowManager/BP27FlexibleLayout.h"
#import "WindowControls/BP27WindowControls.h"
#include <sys/sysctl.h>

extern void BP27_RegisterTopAffordanceSlice(void);
extern void BP27_InstallLiftCompatShims(void);

__attribute__((constructor)) static void bp27_core_init(void) {
    @autoreleasepool {
        BP27_InitPaths();
        if (!BP27_SwitchEnabled("all")) {
            BP27_DebugLog("core", @"disabled by Backport27.off.all");
            return;
        }
        char build[64] = {0};
        size_t len = sizeof(build) - 1;
        (void)sysctlbyname("kern.osversion", build, &len, NULL, 0);
        if (!BP27_IsTargetBuild()) {
            BP27_Anomaly("core", @"skipping: running on build %s, expected %s",
                         build[0] ? build : "?", kBP27TargetBuild);
            return;
        }
        BP27_Log("core", @"Backport27Core 0.1.0 loaded (build %s, root=%s, all slices 0-6)",
                 build, BP27_RootDir());
        // Vertical slices register here strictly in layer order after preflight checks pass:
        BP27_InstallLiftCompatShims();
        BP27_RegisterDisplaySlice();
        BP27_RegisterWindowManagerSlice();
        BP27_RegisterWindowControlsAndMenuBarSlice();
        BP27_RegisterLiveWiring();
        BP27_RegisterTopAffordanceSlice();
        BP27_RegisterSystemUISlice();
    }
}
