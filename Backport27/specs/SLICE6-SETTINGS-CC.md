# Slice 6 — Native Control Center & Settings Integration (iPadOS 27.3.1 → 16.0)

## What was verified in the binaries

### 1. Feature flags (`SpringBoard.plist`)
- **iPadOS 16.0 (`20A8372`)**: All 5 Chamois flags are already `FeatureComplete` (`ChamoisWindowingUI`, `ChamoisWindowingLivingOn`, `ChamoisExtendedDisplayLivingOn`, `ChamoisExternalDisplayController`, `ChamoisUISceneLifecycle`).
- **iPadOS 27.3.1 (`24C101`)**: Adds `FlexibleWindowing`, `ChamoisPerDisplayWindowSizing`, `ChamoisWindowDragInteraction`, and `ControlCenterInChamoisExtended` (all `FeatureComplete`).

### 2. Why Stage Manager was blocked on 16.0 (first-run education gate)
Both Control Center and Settings check `SBChamoisWindowingEverEnabled` before writing `SBChamoisWindowingEnabled`:
- **Control Center** (`SpringBoard`, `ContinuousExposeModule.bundle`):
  - `-[SBContinuousExposeModuleController setContinuousExposeEnabled:]` (`0x48e0`) calls `isContinuousExposeEverEnabled`. When `NO`, it writes `SBChamoisWindowingEverEnabled = YES` instead of `SBChamoisWindowingEnabled = YES` and triggers `com.apple.SpringBoardEducation`.
- **Settings** (`com.apple.Preferences`, `DisplayAndBrightnessSettings.framework`):
  - `-[DBSMultitaskingContinuousExposeController setContinuousExposeEnabled:specifier:]` (`0x200e667c4`) calls `CFPreferencesGetAppBooleanValue(CFSTR("SBChamoisWindowingEverEnabled"), CFSTR("com.apple.springboard"), NULL)`. When `NO`, it writes `kCFBooleanTrue` to `SBChamoisWindowingEverEnabled` instead of calling `setPreferenceValue:specifier:` and posting `DBSMultitaskingContinuousExposeEnablementChanged`.
- **iPadOS 27.3.1 (`24C101`)**: `chamoisEverEnabled` was **removed entirely** from `SBAppSwitcherDefaults`.

### 3. Exact `SBAppSwitcherDefaults` keys extracted from 27.3.1 (`0x1bc8d7314` / `0x1bc98d440`)
| Property | Defaults key | 27.3.1 Default |
|---|---|---|
| `chamoisWindowingEnabled` | `SBChamoisWindowingEnabled` | `NO` |
| `medusaMultitaskingEnabled` | `SBMedusaMultitaskingEnabled` | `_shouldMedusaMultitaskingBeEnabledByDefault` |
| `chamoisHideStrips` / `External` | `SBChamoisHideStrips` / `External` | `NO` |
| `chamoisHideDock` / `External` | `SBChamoisHideDock` / `External` | `NO` |
| `flexibleWindowingDoubleTapTopOfWindowToZoomEnabled` | `SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled` | `NO` |
| `flexibleWindowingManualStageCreationShouldRestorePreviousOpenWindows` | `SBFlexibleWindowingManualStageCreationShouldRestorePreviousOpenWindows` | `YES` |
| `flexibleWindowingAutomaticStageCreationEnabledExternal` | `SBFlexibleWindowingAutomaticStageCreationEnabledExternal` | `NO` |
| `shouldUpdateExternalDisplayMirroringWhenWindowManagementStyleUpdates` | `SBShouldToggleExternalDisplayMirroringWhenWindowManagementStyleUpdates` | `YES` |

## What Backport27 implements
- **`SystemUI/BP27SystemUI.m` (`Backport27Core.dylib`, `SpringBoard`)**:
  - Lazily hooks `SBContinuousExposeModuleController` (`setContinuousExposeEnabled:` and `isContinuousExposeEverEnabled`) when `ContinuousExposeModule.bundle` loads.
  - Writes `SBChamoisWindowingEnabled` directly (and sets `SBMedusaMultitaskingEnabled = YES` when enabling).
  - Controlled at call time by kill switch `Backport27.off.smtoggle`.
- **`Settings/BP27Settings.m` (`Backport27Settings.dylib`, `com.apple.Preferences`)**:
  - Lazily hooks `DBSMultitaskingContinuousExposeController` and `DBSHomeScreenPadListController` when `DisplayAndBrightnessSettings.framework` loads.
  - Bypasses the `EverEnabled` education gate (`smtoggle`).
  - Appends native iPadOS 27.3.1 **Windowing Mode** radio group (`Off` / `Windowed Apps` / `Stage Manager`) and **Windowing Options** switches using exact 27.3.1 defaults keys (`native_settings`), leaving Apple's `DBSContinuousExposeLayoutTableViewCell` intact.
  - Updates `-[DBSHomeScreenPadListController continuousExposeState:]` summary to `"Off"`, `"Windowed Apps"`, or `"Stage Manager"`.
  - Checked dynamically at call time via `Backport27.off.{all,smtoggle,native_settings}`.
- **`Backport27Prefs/`**: Kept strictly for developer kill switches, verbose logging, log viewer, and respring.
