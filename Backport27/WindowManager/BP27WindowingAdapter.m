// BP27WindowingAdapter.m - Safe runtime bridge connecting BP27WindowingModeCoordinator and
// BP27FlexibleWindowingAutoLayoutController into SpringBoard's live windowing lifecycle.
// Zero SpringBoard singletons touched inside constructors.

#import "Compat/BP27Compat.h"
#import "WindowManager/BP27FlexibleLayout.h"
#import "WindowManager/BP27WindowingModeCoordinator.h"
#import <objc/message.h>
#include <notify.h>

static BP27WindowingModeCoordinator *gCoordinator;
static BP27FlexibleWindowingAutoLayoutController *gLayoutController;

BP27WindowingModeCoordinator *BP27_SharedModeCoordinator(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSUserDefaults *sbDefs = [[NSUserDefaults alloc] initWithSuiteName:@"com.apple.springboard"]
            ?: [NSUserDefaults standardUserDefaults];
        gCoordinator = [[BP27WindowingModeCoordinator alloc] initWithDefaults:sbDefs];
    });
    return gCoordinator;
}

BP27FlexibleWindowingAutoLayoutController *BP27_SharedLayoutController(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gLayoutController = [BP27FlexibleWindowingAutoLayoutController new];
    });
    return gLayoutController;
}

static BOOL bp27_external_display_connected(void) {
    Class sbCls = objc_getClass("SpringBoard");
    if (!sbCls) return NO;
    SEL sharedSel = @selector(sharedApplication);
    if (![sbCls respondsToSelector:sharedSel]) return NO;
    id sb = ((id (*)(id, SEL))objc_msgSend)(sbCls, sharedSel);
    id dm = BP27_GetObjIvar(sb, "_displayManager");
    if (!dm) return NO;
    SEL idsSel = NSSelectorFromString(@"connectedIdentities");
    if (![dm respondsToSelector:idsSel]) return NO;
    NSSet *ids = ((NSSet *(*)(id, SEL))objc_msgSend)(dm, idsSel);
    return ids.count > 1;
}

void BP27_RegisterWindowingAdapter(void) {
    if (!BP27_SwitchEnabled("window_manager")) return;

    BP27WindowingModeCoordinator *coord = BP27_SharedModeCoordinator();
    BP27ModeResolution initial = [coord syncAndRepairConflicts];
    if (initial.conflictRepaired) {
        BP27_Log("adapter", @"repaired conflicting windowing flags on startup -> %@ (medusa=%d chamois=%d)",
                 [BP27WindowingModeCoordinator displayNameForMode:initial.mode],
                 initial.medusaMultitaskingEnabled ? 1 : 0,
                 initial.chamoisWindowingEnabled ? 1 : 0);
    }

    int tok = 0;
    notify_register_dispatch("com.infernowolf19.backport27.windowing_mode_changed", &tok, dispatch_get_main_queue(), ^(int token) {
        (void)token;
        BP27ModeResolution res = [coord syncAndRepairConflicts];
        BOOL extConnected = bp27_external_display_connected();
        BP27_Log("adapter", @"mode synced: %@ (medusa=%d chamois=%d flex=%d classicSplit=%d ext=%d)",
                 [BP27WindowingModeCoordinator displayNameForMode:res.mode],
                 res.medusaMultitaskingEnabled ? 1 : 0,
                 res.chamoisWindowingEnabled ? 1 : 0,
                 res.usesFlexibleWindowing ? 1 : 0,
                 res.allowsClassicSplitView ? 1 : 0,
                 extConnected ? 1 : 0);
    });

    (void)BP27_SharedLayoutController();
    BP27_Log("adapter", @"windowing adapter registered (initial mode=%@)",
             [BP27WindowingModeCoordinator displayNameForMode:initial.mode]);
}
