# Slice 3 Spec — In-App Client Contracts (`UIKitCore` & `AVKit`)

**Source:** iPadOS 27.3.1 (`24C101`, `iPad14,3`) `UIKitCore` + `AVKit` vs iPadOS 16.0 (`20A8372`).

## 1. `Backport27UIK` (`com.apple.UIKit`)

Three faithful `27.3.1` client clusters inside `UIKitCore`:
1. **Windowing & Live Resize (15 classes):**
   - `UISceneWindowingBehaviors` (`isClosable`, `isMiniaturizable`)
   - `UISceneWindowingControlStyle` (`automaticStyle`, `minimalStyle`, `unifiedStyle`)
   - `_UIWindowSceneLiveResizeDiffAction` / `_UIWindowSceneWindowingModeDiffAction`
2. **Main Menu IPC (48 classes):**
   - `UIMainMenuSystem` + `_UIMainMenu*RequestAction` / `Response` (wired in Slice 5 alongside `SBMenuBarManager`).
3. **Keyboard Visual Mode & Scene Presentation (59 classes):**
   - 16.0 already ships `UIKeyboardVisualModeManager` (`useVisualModeWindowed`, `windowingSoftwareKeyboardAllowed`, `visualMode`, `enhancedWindowingModeDidChange:`, `windowingModeEnabled`).
   - 27.3.1 extends it with per-scene/display awareness (`softwareKeyboardAllowedOnExternalScreen`, `softwareKeyboardAllowedForActiveKeyboardSceneDelegate`, `shouldShowWithinAppWindow`, `textEntryFocusOnExternalDisplay`, `hardwareKeyboardAttached`).
   - **Zero `Backport162` workarounds:** no `uik_hidefix`, no `uik_k4acc`, no process-global multi-window statics, kill switch checked *before* installing any hook.

## 2. `Backport27AV` (`com.apple.AVKit`)

- Keeps `AVPlayerViewController._secondScreenConnection` from latching `readyToConnect = YES` when an external screen is operating as a main-like extended display (`_isMainLikeScreen`).
- Ensures `AVSecondScreenController addConnectionForPlayer:playerLayer:` re-evaluates readiness cleanly on extended displays.

## Architecture Note ("One Giant Tweak")
`Backport27` **is already a single Sileo package** (`com.infernowolf19.backport27`). Inside that single `.deb`, each dylib carries a strict process filter (`SpringBoard`, `backboardd`, `pointeruid`, `mediaserverd`, `com.apple.UIKit`, `com.apple.AVKit`) so daemon code never loads into apps, app code never loads into daemons, and the pure-C `BPGuard.c` loader protects SpringBoard against bootloops.
