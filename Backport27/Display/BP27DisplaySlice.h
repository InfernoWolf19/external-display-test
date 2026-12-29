// BP27DisplaySlice.h - Slice 2 (Extended Display & Keyboard Focus Pipeline) registration.

#ifndef BP27_DISPLAY_SLICE_H
#define BP27_DISPLAY_SLICE_H

#ifdef __cplusplus
extern "C" {
#endif

void BP27_RegisterDisplayProvider(void);
void BP27_RegisterExtendedDisplayController(void);
void BP27_RegisterKeyboardFocus(void);

// Registers all Slice 2 components (idempotent, never touches SpringBoard singletons during constructor).
void BP27_RegisterDisplaySlice(void);

// Callback hook invoked by ExtendedDisplayController on disconnect so KeyboardFocus clears stale scene refs.
void BP27_KeyboardFocusDidDisconnectDisplayUUID(NSString *displayUUID);

// SpringBoardDisplay 27.3.1 live defaults + scale mapping helpers (implemented in BP27DisplayScale.m).
void BP27_DisplayRecordConnectedDisplay(id displayConfig);
void BP27_DisplayRecordDisconnectedDisplayUUID(NSString *displayUUID);
double BP27_DisplayPreferredContentScale(void);
void BP27_DisplaySetCloningTargetUUID(NSString *targetUUID);
NSString *BP27_DisplayCloningTargetUUID(void);

#ifdef __cplusplus
}
#endif

#endif // BP27_DISPLAY_SLICE_H
