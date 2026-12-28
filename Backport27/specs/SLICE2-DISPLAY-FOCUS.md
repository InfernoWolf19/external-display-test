# Slice 2 Spec — Extended Display & Keyboard Focus Pipeline (`SpringBoard`)

**Source:** iPadOS 27.3.1 (`24C101`, `iPad14,3`) `SpringBoard.framework` + `SpringBoardDisplay.framework` vs iPadOS 16.0 (`20A8372`).

---

## 1. External / Extended Display Architecture

27.3.1 replaced 16.0's `SBSystemShellExtendedDisplayControllerPolicy` / `SBSystemShellExtendedDisplayResolver` / `SBSystemShellExternalDisplaySceneManager` with a clean split:

| Layer | 27.3.1 Class | Role |
|---|---|---|
| Policy & Hardware | `SBExtendedDisplayController` (19 methods) | Watches `backlightCoordinator`, `lockStateProvider`, `mousePointerManager:hardwarePointingDeviceAttachedDidChange:`, `connectedKeyboardSetDidChange:`, `windowSceneDidConnect:/DidDisconnect:`, `SBExternalDisplayDefaults`, `SBAppSwitcherDefaults`, and `SBExternalDisplayEducationSession`. |
| Arrangement | `SBDisplayArrangementItem` (10 methods) | `preferredArrangementOfDisplay:relativeTo:preferences:` returning `(displayIdentity, relativeDisplayIdentity, edge, offset)`. |
| Profile Bridge | `SBSSKDisplayProfileManager` → `SBDDisplayProfileManager` | Manages `managedDisplaysController`, `extendedDisplaysController`, `mirroredDisplaysController`, `resizableDisplayUUID`, `updateBacklightState:forEmbeddedDisplayConfiguration:`, `updateTransform:forDisplayConfiguration:`. |
| Mode Settings | `SBDDisplayModeSettingsService` (2 class methods) | `displayModeSettingsForDisplay:` / `setDisplayModeSettings:forDisplay:options:`. |
| Scale Mapping | `SBDDisplayScaleMapping` (`+withDisplay:`) | Maps `nativeResolution` + `nativePPI` + `scaleMethod` → `displayScaleToLogicalScale` & `supportedScales`. |
| IPC Service | `SBExternalDisplayService` + `_SBExternalDisplayServiceClient` | External display preferences/arrangement service for Settings & Control Centre. |
| Snapshots | `SBExternalDisplaySceneSnapshotRequestStrategy` | Snapshot strategy for extended display scenes. |

### `SpringBoardDisplay` (19 classes, compact)
Because 16.0's Swift 5.7 runtime cannot load 27.3.1 Swift 6.x slices, the 3 helper surfaces used by `SpringBoard` (`SBDDisplayProfileManager`, `SBDDisplayModeSettingsService`, `SBDDisplayScaleMapping`) are cleanly reimplemented in Objective-C inside `Backport27Core` (under `Compat/` + `Display/`).

---

## 2. Keyboard Focus Pipeline (replaces `SBWorkspaceKeyboardFocusController`)

39 new ObjC classes in 27.3.1 `SpringBoard`:
- **`SBKeyboardFocusCoordinator`** → coordinates focus arbitration across displays.
- **`SBKeyboardFocusSceneController`** → per-display/scene controller (embedded vs continuity dependencies).
- **`SBKeyboardFocusCoalition`** (`Embedded`, `EmbeddedChamois`, `EmbeddedContinuity`, `SingleMember`) → groups displays/members and collects `SBKeyboardFocusCoalitionMemberPreferences`.
- **`SBKeyboardFocusResolutionPipeline`** → runs ordered resolution stages (incl. `SBKeyboardFocusAccessibilityResolutionStage`, `SBKeyboardFocusVisibilityGraphNavigator`) producing `SBKeyboardFocusPolicy` (`keyboardFocusTarget`, `advicePolicy`, `sbWindowSceneAncestor`, `shouldSuppressRemoteDeferring`, `suppressCameraButtonDeferringToApplications`).
- **`SBKeyboardFocusPolicyEnforcerPipeline`** → applies the resolved policy via `SBKeyboardFocusScenePolicyEnforcer` & `SBKeyboardFocusSceneSettingPolicyEnforcer` (and `SBKeyboardFocusCoalitionPolicyEnforcer`).

---

## 3. Per-Display System Chrome

Added in 27.3.1:
- `SBStatusBarWindow` / `_SBStatusBarWindowRootViewController` / `SBWindowSceneStatusBarModeAssertion`
- `SBRecordingIndicatorDisplayPowerManager` / `SBRecordingIndicatorAboveBlankingWindow`
- `SBDockToStageZoomWindowingModifier`

---

## Implementation Plan for Slice 2
1. **Stage A (`Display/BP27DisplayScale.m` + `Display/BP27DisplayArrangement.m`):** ObjC port of `SBDDisplayScaleMapping` (native resolution/PPI → logical scale map) and `SBDisplayArrangementItem` (`edge`/`offset` persistence & preferred arrangement).
2. **Stage B (`Display/BP27ExtendedDisplayController.m`):** Faithful port of `SBExtendedDisplayController`'s hardware gating (pointer + keyboard connection window, mirroring toggle re-evaluation, embedded backlight updates, unplug handling) hooked cleanly onto 16.0's `SBSystemShellExtendedDisplayControllerPolicy` / `SBExternalDisplayController` + `SBExternalDisplayDefaults`.
3. **Stage C (`Display/BP27KeyboardFocus.m`):** Minimal faithful focus coalition/policy layer per display scene (tracks active `SBWindowScene` + target `FBScene` + remote deferring rules for extended + embedded displays).
4. **Stage D (`Display/BP27PerDisplayChrome.m`):** Per-display status bar mode assertions, dock presence, and recording indicator routing.
