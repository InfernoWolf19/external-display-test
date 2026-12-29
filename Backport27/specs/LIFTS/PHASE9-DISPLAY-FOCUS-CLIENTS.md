# Phase 9 — Display Scale/Arrangement, `SBKeyboardFocus*`, Per-Display Chrome, & `UIK`/`AV`

## 1. Display Scale & Arrangement (`Display/BP27DisplayScale.m`)
- Clean Objective-C ports of `SBDDisplayScaleMapping` (`logicalSizeForPixelSize:`, `pixelSizeForLogicalSize:`, `clampedDisplayScale:`) and `SBDisplayArrangementItem` (edge placement & pixel-rounded frame resolution), aliased inside `BP27LiftRT`.
- Existing live hooks preserved intact: `BP27DisplayProvider.m` (confirmed registered in device `Backport27.log`) and `BP27ExtendedDisplayController.m`.

## 2. `SBKeyboardFocus*` Coalition & Pipeline Architecture (`Display/BP27KeyboardFocus.m`)
- Inventoried directly from `2731/sb_objc.txt` (core classes: `SBKeyboardFocusCoordinator`, `SBKeyboardFocusSceneController`, `SBKeyboardFocusCoalition`, `SBExclusiveMultiDisplayCoalition`, `SBSingleMemberKeyboardFocusCoalition`, `SBKeyboardFocusCoalitionMember`, `SBKeyboardFocusCoalitionMemberPreferences`, `SBKeyboardFocusCoalitionPolicyEnforcer`, `SBKeyboardFocusResolutionPipeline`, `SBKeyboardFocusResolutionContext`, `SBKeyboardFocusPolicyEnforcerPipeline`, `SBKeyboardFocusPolicy`, `SBKeyboardFocusAccessibilityResolutionStage`, `SBKeyboardFocusVisibilityGraphNavigator`, `SBKeyboardArbiterResolutionStage`, `SBFocusRedirectResolutionStage`, `SBSpringBoardFocusLockResolutionStage`, `SBSpringBoardOutboundFocusResolutionStage`, `SBSystemUISceneResolutionStage`, `SBKeyboardFocusScenePolicyEnforcer`, `SBKeyboardFocusSceneProvider`, `SBKeyboardFocusSceneSettingPolicyEnforcer`, `SBKeyboardFocusService`, `SBKeyboardFocusTarget`, `SBKeyboardFocusArbitrationReason`, `SBKeyboardFocusLockReason`, `SBKeyboardFocusRequestReason`, `SBKeyboardFocusRedirection`, `SBMutableKeyboardFocus*`, `SBAdditionalEnvironmentDeferralsPolicyEnforcer`, `SBCameraButtonPolicyEnforcer`, `SBSystemKeyCommandCoalitionPolicyEnforcer`, `SBSystemKeyCommandScenePolicyEnforcer`, `_SBKeyboardFocus*`).
- **Live runtime:** `BP27KeyboardFocus.m` layers disconnect recovery cleanly onto `16.0`'s `SBWorkspaceKeyboardFocusController` (`initWithWorkspace:`, `windowSceneDidConnect:`, `windowSceneDidDisconnect:`, `_setKeyboardFocusPolicy:`) and registers `BP27LiftRT` aliases for the 5 core pipeline entry classes. Full 39-class XPC/coalition replacement remains `PARTIAL` pending external-display testing.

## 3. Per-Display Chrome (`Display/BP27PerDisplayChrome.m`)
- Aliases `SBStatusBarWindow`, `_SBStatusBarWindowRootViewController`, `SBWindowSceneStatusBarModeAssertion`, `SBRecordingIndicatorDisplayPowerManager`, and `SBRecordingIndicatorAboveBlankingWindow` (mapped to `SBRecordingIndicatorWindow` on `16.0`).

## 4. `UIKitCore` & `AVKit` Clients (`UIKitClient/BP27UIK.m`, `AVKitClient/BP27AV.m`)
- `BP27UIK.m` already registers `UIMainMenuSystem`, `UIMainMenuSystemConfiguration`, and `_UIMainMenuSession` (Phase 4) and guards against SpringBoard injection.
- `2731/uikit_objc.txt` delta check: `7` `*Windowing*` classes and `2` `*KeyboardVisualMode*` classes in direct `@interface` grep (additional private `_UI*` subclasses exist). Full cross-process `UIMenuBuilder` XPC serialization and `UISceneWindowingBehaviors` live-resize diff actions remain `PARTIAL` pending live app testing.
- `BP27AV.m` (`AVSecondScreenController`) remains intact; external-display video playback verification is pending hardware.
