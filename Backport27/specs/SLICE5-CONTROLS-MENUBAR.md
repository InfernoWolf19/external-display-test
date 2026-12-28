# Slice 5 Spec — Window Controls (Traffic Lights), Tiling & Menu Bar

**Source:** iPadOS 27.3.1 (`24C101`, `iPad14,3`) `SpringBoard.framework` + `SystemUIWindowingKit.framework`.

## 1. Window Controls (`SBWindowControlsWrapperView` + `SWKWindowControlsViewController`)
Because 16.0's Swift 5.7 runtime cannot load 27.3.1 Swift 6.x slices, `SWKWindowControlsViewController` is cleanly reimplemented in Objective-C with the exact `27.3.1` interface:
- `elements` bitmask (`Close`, `Minimize`, `FullScreen` / `Tile`).
- `cornerOffset`, `placement`, `supportsHoverInteractions`, `contextMenuContainerView`, `delegate`.
- Long-press / hover context menu offering the `BP27TilingZone` actions (`Full Screen`, `Left/Right Half`, `Left/Center/Right Third`, `Quarters`) backed directly by `BP27FlexibleWindowingAutoLayoutController`'s `frameForTilingZone:inStageArea:configuration:`.
- Wrapped in `BP27WindowControlsWrapperView` (`pointInside:withEvent:` hit-testing only the traffic-light capsule, passing all other touches straight through to the app scene!).

## 2. Menu Bar (`SBMenuBarWindow` + `SBMenuBarViewController`)
- Hosted in a touch-pass-through `UIWindow` (`SBFTouchPassThroughWindow` / `BP27MenuBarWindow`) anchored to the top edge of the active `UIWindowScene`.
- Shows app name + standard menus (File / Edit / View / Window / Help with search filter) + Window tiling commands, auto-hidden when inactive and revealed via top-edge swipe or pointer hover.
- Uses standard `UIVisualEffectView` / `CABackdropLayer` blur (clean mapping for 16.0 `QuartzCore` without `CoreMaterial3D`).
