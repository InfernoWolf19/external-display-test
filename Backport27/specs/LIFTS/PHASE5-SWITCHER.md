# Phase 5 — `SBFluidSwitcher*`, `SBContinuousExpose*`, & `SBSwitcherController` Lifts + TopAffordance Fix

## Summary
- **Scope:** Full `bodydiff27` triage across all 17 core switcher/gesture/modifier/settings classes (`16.0` `20A8372` vs `27.3.1` `24C101`), `a2c27.py` symbolic `ldrsw`→`IVOFF(...)` upgrade, static lift of 5 `16.0`-preflight-compatible `27.3.1` methods into `WindowManager/Lifted/BP27SwitcherContainerLift.gen.c` (**57 insns, 0 unlifted, 0 live raw pointers**), live SpringBoard Phase 5A–5E hooks in `WindowManager/BP27SwitcherPhase5.m` (kill switch `Backport27.off.lift_switcher`, default **ON**), and live fixes for both user-reported Phase 3 traffic-light bugs.

## User-Reported Device Fixes (Phase 3 Log `01:05:11Z`)
1. **Traffic lights wrong position:** `BP27TopAffordance.m` previously constrained `wrapper.leadingAnchor = vc.view.leadingAnchor + 12pt`, offsetting the capsule right of center because `16.0`'s `SBTopAffordanceViewController.view` is centered at the top edge. Fixed by mounting `BP27WindowControlsWrapperView` onto `vc.view.superview` (`SBMedusaDecoratedDeviceApplicationSceneViewController.view`) at `leading + 14pt, top + 8pt` (`trailing - 14pt` in RTL), with RTL capsule alignment inside `BP27WindowControlsView` / `BP27WindowControlsWrapperView`.
2. **Residual blur after pressing Close and reopening app:**
   - Verified `dsc160 @ 0x1c6457c4c` (`affordancePresenceController:didChangeToPresence:`): `presence == 0` means visible (`alpha=1.0`), `presence != 0` means hidden (`alpha=0.0`).
   - Added hooks on `setHidden:forReason:animated:`, `affordancePresenceController:didChangeToPresence:`, `viewDidLayoutSubviews`, and `viewDidDisappear:`.
   - Hid **all 6** stock `16.0` pill views (`_dotsView`, `_pillContentsView`, `_pillBackgroundContainerView`, `_pillBackgroundView`, `_captureOnlyPillBackgroundView`, `_pillShadowView`) while traffic lights are active and restored them cleanly when disabled.
   - Added `-[BP27WindowControlsView resetInteractionState]` / `-[BP27WindowControlsViewController resetInteractionState]` and called `bp27_hide_and_reset_wrapper(vc, YES)` synchronously **before** firing `_closeAction` so iOS 16.0 CoreAnimation cannot retain a stale `CABackdropLayer` blur snapshot across close/reopen.

## `bodydiff27` Totals (`bodydiff_phase5a..5e.{json,md}`)
| Sub-phase | Class | 16.0 | 27.3.1 | Same | SigΔ | +27.3.1 | -16.0 |
|---|---|---:|---:|---:|---:|---:|---:|
| 5A | `SBFluidSwitcherItemContainer` | 183 | 240 | 175 | 1 | +64 | -7 |
| 5A | `SBFluidSwitcherItemContainerHeaderView` | 22 | 34 | 22 | 0 | +12 | 0 |
| 5A | `SBFluidSwitcherItemContainerFooterView` | 37 | 41 | 36 | 0 | +5 | -1 |
| 5A | `SBFluidSwitcherLayoutContext` | 41 | 43 | 39 | 0 | +4 | -2 |
| 5A | `SBFluidSwitcherContentView` | 12 | 16 | 12 | 0 | +4 | 0 |
| 5B | `SBFluidSwitcherGestureManager` | 244 | 314 | 177 | 0 | +137 | -67 |
| 5B | `SBFluidSwitcherGestureWorkspaceTransaction` | 77 | 97 | 65 | 0 | +32 | -12 |
| 5C | `SBContinuousExposeAppToAppModifier` | 21 | 45 | 18 | 0 | +27 | -3 |
| 5C | `SBContinuousExposeRootSwitcherModifier` | 22 | 34 | 17 | 0 | +17 | -5 |
| 5C | `SBFullScreenToHomeIconZoomSwitcherModifier` | 44 | 83 | 43 | 0 | +40 | -1 |
| 5C | `SBHomeGestureSwitcherModifier` | 97 | 100 | 95 | 0 | +5 | -2 |
| 5D | `SBFluidSwitcherViewController` | 564 | 947 | 488 | 1 | +458 | -75 |
| 5E | `SBSwitcherController` | 131 | 392 | 109 | 0 | +283 | -22 |
| 5E | `SBAppSwitcherSettings` | 215 | 233 | 209 | 0 | +24 | -6 |
| 5E | `SBMedusaSettings` | 281 | 289 | 279 | 0 | +10 | -2 |
| 5E | `SBAppSwitcherSnapshotImageCache` | 59 | 56 | 53 | 0 | +3 | -6 |
| 5E | `SBFluidSwitcherAnimationSettings` | 278 | 345 | 278 | 0 | +67 | 0 |

## `a2c27.py` Toolchain Upgrade
- Extended `adrp + ldr` symbolic folding to also cover `ldrsw` (`_OBJC_IVAR_$_*` globals in `27.3.1`), emitting real runtime `IVOFF(LIFT27_IVS, idx)` lookups instead of raw `0x2724...` addresses.
- Regenerated `BP27SwitcherContainerLift.gen.c` via `tools/a2c27/gen_switcher.py`:
  - `bp27_sw_ic_isOccluded` (`0x22a3ba424`, 5 insns, `SBFluidSwitcherItemContainer._pageView`)
  - `bp27_sw_hv_multiWinAlpha` (`0x22ad54b7c`, 16 insns, `SBFluidSwitcherItemContainerHeaderView._textAlpha`)
  - `bp27_sw_hv_subtitleAlpha` (`0x22ad54bbc`, 16 insns, `SBFluidSwitcherItemContainerHeaderView._textAlpha`)
  - `bp27_sw_cv_isAppLayout` (`0x22aa44ad0`, 2 insns)
  - `bp27_sw_cv_canBecomeFocused` (`0x22aa44c88`, 18 insns)

## Exact `27.3.1` Settings Defaults Decoded & Applied Live (`BP27SwitcherPhase5.m`)
- **`SBAppSwitcherSettings setDefaultValues` (`0x22ab47f9c`):** `switcherCardScaleWhileCursorHovered=1.0154`, `switcherCardShadowOpacityWhileTouched=0.22`, `gridSwitcherPageScale=0.3`, `gridSwitcherHorizontalInterpageSpacingLandscape=58.5`, `spacingBetweenIconAndLabel=8.0`, `spacingBetweenLabelAndMultipleWindowsIndicator=8.0`, `spacingBetweenLabelAndSecondIcon=21.0`, `spacingBetweenBoundsCenterAndSecondIcon=3.0`, `offscreenCardScaleForFlyIn=0.8`, side-table getters `peekingCardScale=0.75`, `peekCascadingOffset=10.0`, `peekingAbsolutePerspectiveAngle=30.0`, `minPeekDistance=0.0`, `snapshotAspectRatioAcceptanceThreshold=0.1`.
- **`SBMedusaSettings setDefaultValues` (`0x22aa15d20`):** `dismissHitTestTopPadding=20.0`, `rimShadowOpacity=0.15`, `diffuseShadowOpacity=0.24`, `diffuseShadowOpacityWhileTouched=0.26`, `coronaRimShadowOpacity=0.5`, `blurFadeAnimationDuration=0.25`, `reduceMotionBlurFadeAnimationDuration=0.2`, `dropAnimationUnblurThresholdPercentage=0.5`, `cornerRadiusForInnerCorners=5.0`, `cornerRadiusForFloatingApps=10.0`, `cardDragOverSplitAppLayoutScale=0.96`, `draggingPlatterSideActivationGutterPadding=8.0`, `draggingPlatterFullscreenActivationRegionHeight=24.0`, `switcherPeekingWindowShadowOpacity=0.32`.
- **`SBFluidSwitcherAnimationSettings setDefaultValues` (`0x22a44bfd4`):** `dosidoScaleUpDelay=0.137`.

## Honest Status
- **(a) Live-hooked & host-verified:** `BP27SwitcherContainerLift.gen.c` (5/5 lifted, 0 unlifted, symbolic `IVOFF`), `BP27SwitcherPhase5.m` (5A container/header/footer/content, 5B floating gesture exclusion + transaction deferral reasons, 5C CE opacity NaN guard, 5E decoded `27.3.1` settings defaults), and `BP27TopAffordance.m` (10 hooks + top-leading corner mount + full pill/blur cleanup).
- **(b) Open / Partial:** Full static lifting of `SBFluidSwitcherViewController` (`+458/-75`), `SBSwitcherController` (`+283/-22`), `SBFluidSwitcherGestureManager` trapezoid math (`+137/-67`), and `SBContinuousExpose*` transition curves remains incremental work; on-device verification of Phases 3, 4, and 5 is pending user testing.
