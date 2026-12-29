// BP27WindowingAdapter.m - Safe runtime bridge connecting BP27WindowingModeCoordinator and
// BP27FlexibleWindowingAutoLayoutController into SpringBoard's live windowing lifecycle.
// Zero SpringBoard singletons touched inside constructors.

#import "Compat/BP27Compat.h"
#import "WindowManager/BP27FlexibleLayout.h"
#import "WindowManager/BP27WindowingModeCoordinator.h"
#import "WindowManager/BP27WindowingTree.h"
#import <objc/message.h>
#include <notify.h>

static BP27WindowingModeCoordinator *gCoordinator;
static BP27FlexibleWindowingAutoLayoutController *gLayoutController;
static BP27WindowingSwitcherPersonality *gPersonality;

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

BP27WindowingSwitcherPersonality *BP27_SharedPersonality(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gPersonality = [[BP27WindowingSwitcherPersonality alloc] initWithBounds:CGRectMake(0, 0, 1194, 834) screenScale:2.0];
        gPersonality.layoutController = BP27_SharedLayoutController();
    });
    return gPersonality;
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

extern BP27WindowingMode BP27_CurrentLiveMode(void);

void BP27_RegisterWindowingAdapter(void) {
    if (!BP27_SwitchEnabled("window_manager")) return;

    BP27WindowingMode live = BP27_CurrentLiveMode();
    int tok = 0;
    notify_register_dispatch("com.infernowolf19.backport27.windowing_mode_changed", &tok, dispatch_get_main_queue(), ^(int token) {
        (void)token;
        BP27WindowingMode m = BP27_CurrentLiveMode();
        BOOL extConnected = bp27_external_display_connected();
        BP27_Log("adapter", @"live mode synced: %@ (ext=%d)",
                 [BP27WindowingModeCoordinator displayNameForMode:m], extConnected ? 1 : 0);
    });

    BP27_RegisterWindowingTreeClasses();
    (void)BP27_SharedLayoutController();
    (void)BP27_SharedPersonality();
    BP27_Log("adapter", @"windowing adapter + 24-class SBWindowing* tree registered (initial live mode=%@)",
             [BP27WindowingModeCoordinator displayNameForMode:live]);
}
