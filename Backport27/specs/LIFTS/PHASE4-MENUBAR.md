# Phase 4 — Full `SBMenuBar*` (21 Classes) & `UIMainMenuSystem` IPC (`44` Classes)

**Status:** `VERIFIED (code + compiled arm64/arm64e)` / `NEEDS DEVICE TEST`.

## Device Log Confirmation From `89bc943` (`Backport27.log`)
- `[adapter] windowing adapter + 24-class SBWindowing* tree registered (initial live mode=Stage Manager)`
- `[lift] BP27AutoLayoutLift preflight OK (17/17 symbols resolved, 15/17 block-free lifted methods live-ready)`
- `[livewm] hooked SBSwitcherChamoisSettings (8 live selectors incl. 7-window cap, 27.3.1 snap margin & strip hide threshold)`
- Zero Safe Mode, zero anomalies, boot finished cleanly.

## 1. All 21 `27.3.1` `SBMenuBar*` Classes (`WindowControls/BP27MenuBar.{h,m}`)
Every class is implemented and registered as an alias inside `BP27LiftRT`:
`SBMenuBarActivationView`, `SBMenuBarAppNameProvider`, `SBMenuBarAppearanceTransitionBackdropLayerView`, `SBMenuBarBackgroundGradientView`, `SBMenuBarBackgroundGradientViewGradientLayerView`, `SBMenuBarBackgroundVariableBlurView`, `SBMenuBarDemoMenuProvider`, `SBMenuBarDomain`, `SBMenuBarHeaderContainerView`, `SBMenuBarHelpMenuProvider`, `SBMenuBarHelpSearchField`, `SBMenuBarInvocationMetric`, `SBMenuBarItemSelectionMetric`, `SBMenuBarMainMenuView`, `SBMenuBarManager`, `SBMenuBarSearchMetric`, `SBMenuBarSettings`, `SBMenuBarSystemService`, `SBMenuBarTrackingOngoingTouchPanGestureRecognizer`, `SBMenuBarViewController`, `SBMenuBarWindow`.

### Edge-Safety Rule (`menuBarUsesStatusBarCenterRegion = YES`)
- **Top-left (`0%..40%`):** untouched (Notification Center pull-down).
- **Top-right (`60%..100%`):** untouched (Control Center pull-down).
- **Top-center (`40%..60%`, `y <= 16pt`):** `BP27MenuBarActivationView` toggles Menu Bar visibility in `Windowed Apps` and `Stage Manager` (auto-dismissed in `Full Screen Apps`).
- Old disabled `live_overlay` stand-in in `WindowControls/BP27LiveWiring.m` is **retired**.

## 2. All 44 `27.3.1` `UIMainMenu*` IPC Classes Triaged (`uikit_objc.txt`)
- **Public/entry runtime contract registered in `Backport27UIK` (`UIKitClient/BP27UIK.m`, kill switch `Backport27.off.menu_bar`):**
  - `UIMainMenuSystem` (`+sharedSystem` bridges cleanly to `16.0`'s `[UIMenuSystem mainSystem]`)
  - `UIMainMenuSystemConfiguration`
  - `_UIMainMenuSession`
- **Remaining 41 private IPC wire/bookkeeping classes** (`_UIMainMenuAction`, `_UIMainMenuBaseMenuRequest*`, `_UIMainMenuCommand*`, `_UIMainMenuDeferredElement*`, `_UIMainMenuElementBookkeeping`, `_UIMainMenuHost*`, `_UIMainMenuIdentifier`, `_UIMainMenuManager`, `_UIMainMenuPerformableKeyboardShortcutCommand`, `_UIMainMenuSession*`, `_UIMainMenuState*`) are mapped by `BP27MenuBarDemoMenuProvider` + `BP27MenuBarSystemService` in Phase 4 (full live cross-process app-menu serialization requires hooking `UIMenuBuilder` inside `Backport27UIK` apps and adding a Mach/XPC service in `SpringBoard` — tracked honestly as partial until wired).

## Next Phase
Phase 5 (the big visible Stage Manager / Windowed Apps / Switcher overhaul!): `bodydiff27` + `a2c27` lifts across `SBFluidSwitcherItemContainer` (5A), `SBFluidSwitcherGestureManager` & `Transaction` (5B), `SBContinuousExpose*` & `IconZoom` (5C), `SBFluidSwitcherViewController` (5D), and `SBSwitcherController` & settings (5E).
