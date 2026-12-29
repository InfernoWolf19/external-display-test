// BP27LiveWiring.m - Attaches the real Phase 4 SBMenuBarManager to live SBWindowScene instances.
// The old opt-in switcher-card traffic-light overlay & UIRectEdgeTop stand-in are RETIRED:
//   - Traffic lights now mount natively inside live SBTopAffordanceViewController (Phase 3).
//   - Menu Bar now mounts via SBMenuBarManager with a safe top-center activation strip (Phase 4).
// Kill switch: Backport27.off.menu_bar

#import "Compat/BP27Compat.h"
#import "WindowControls/BP27MenuBar.h"
#import <UIKit/UIKit.h>

void BP27_RegisterLiveWiring(void) {
    if (!BP27_SwitchEnabled("menu_bar")) {
        BP27_Log("live", @"menu_bar disabled by kill switch");
        return;
    }
    [[NSNotificationCenter defaultCenter] addObserverForName:UISceneDidActivateNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        if ([note.object isKindOfClass:[UIWindowScene class]]) {
            [[BP27MenuBarManager sharedManager] attachToWindowScene:(UIWindowScene *)note.object];
        }
    }];
    BP27_Log("live", @"live SBMenuBarManager scene observer registered (old live_overlay stand-in retired)");
}
