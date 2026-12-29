# Wave 6 — Settings, Control Center & Mode Coordinator Audit

## Zero Dead Toggles Verified (`Backport27/Settings/BP27Settings.m`)
Every single exposed control maps to a live SpringBoard runtime consumer verified by `grep`:
| UI Control | Persisted Key(s) | Live Consumer |
|---|---|---|
| 3-Card Visual Picker (`Full Screen Apps` / `Windowed Apps` / `Stage Manager`) | `BP27WindowingMode`, `SBMedusaMultitaskingEnabled`, `SBChamoisWindowingEnabled`, `BP27PreviousNonStageWindowingMode` | `BP27SwitcherLiveFixes.m`, `BP27SystemUI.m`, `BP27TopAffordance.m`, `BP27Wave2..5.m` |
| **Show Recent Apps** (`LAYOUT` preview + toggle) | `!SBChamoisHideStrips` (synced to `BP27StageManagerHideStrips`) | `BP27SwitcherLiveFixes.m`, `BP27SystemUI.m` |
| **Show Dock** (`LAYOUT` preview + toggle) | `!SBChamoisHideDock` (synced to `BP27StageManagerHideDock`) | `BP27SwitcherLiveFixes.m`, `BP27SystemUI.m` |
| **Double-Tap Window Top to Zoom** | `SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled` | `BP27TopAffordance.m` |

## Honestly Deferred (Kept Hidden Until Live Hooks Ship)
- `Corner Swipe Gestures` & `Four & Five-Finger Gestures`: remain hidden until gesture-routing preference checks are explicitly wired in `SBFluidSwitcherGestureManager`.
- `Restore Previous Windows`: remains hidden until live stage persistence hooks are wired in SpringBoard.
- External display sub-toggles (`Auto-Create Stage`, `Sync Mirroring`, `Hide Recent Apps (External)`, `Hide Dock (External)`): remain hidden until external display hardware verification in Wave 7.

## Verification
- `mode_coordinator_test`: **5/5** strict `-Wall -Wextra -Werror` host tests passed.
- Control Center `isContinuousExposeEnabled` returns `YES` **only** in Stage Manager (`OFF` in Full Screen Apps and Windowed Apps); `hideStrip` / `hideDock` match Stage Manager prefs; `_refreshState` runs live on mode changes.
