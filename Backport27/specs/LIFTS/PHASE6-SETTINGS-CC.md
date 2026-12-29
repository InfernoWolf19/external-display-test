# Phase 6 — Standalone *Multitasking & Gestures* Settings Pane & `ControlCenterInChamoisExtended`

## Changes
1. **`Settings/BP27Settings.m` (kill switches: `native_settings`, `smtoggle`):**
   - Added standalone top-level **Multitasking & Gestures** row inside `PSUIPrefsListController` (rounded indigo SF Symbol `squares.below.rectangle` icon + live subtitle reflecting `Full Screen Apps` / `Windowed Apps` / `Stage Manager`), pushing `DBSMultitaskingContinuousExposeController` directly while keeping `Home Screen & Dock` summary synced.
   - Upgraded `BP27MultitaskingOptionCard` with looping Core Animation mini-previews for all 3 modes (gentle home-bar pulse / gliding overlapping traffic-light windows / shifting strip + stage window), strictly respecting `UIAccessibilityIsReduceMotionEnabled()`.
   - Added live `27.3.1` toggles (`Recent Apps (Built-In)`, `Dock (Built-In)`, `Double-Tap Window Top to Zoom`, `Restore Previous Windows`, `Corner Swipe Gestures`, `Four & Five-Finger Gestures`, `Auto-Create Stage on External Display`, `Sync Mirroring on Mode Change`, `Hide Recent Apps (External)`, `Hide Dock (External)`), firing `com.infernowolf19.backport27.windowing_mode_changed` on toggle via `setPreferenceValue:specifier:`.
2. **`SystemUI/BP27SystemUI.m`:**
   - Added `ControlCenterInChamoisExtended` hook on `SBControlCenterController` alongside existing `SBContinuousExposeModuleController` education bypass and coordinator-backed mode switching.

## Honest Status
- **(a) Live-hooked & host-verified:** Settings top-level pane, animated 3-card picker, 10 live `27.3.1` toggles, CC education bypass + coordinator sync.
- **(b) Pending device test:** Visual layout of top-level row & mini-preview animations on device; `ControlCenterInChamoisExtended` on an external display.
