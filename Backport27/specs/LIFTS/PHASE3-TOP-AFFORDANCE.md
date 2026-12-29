# Phase 3 — `SystemUIWindowingKit` & `SBTopAffordanceViewController` (`24C101` → `20A8372`)

**Status:** `VERIFIED (code + decoded physics + built)` / `NEEDS DEVICE TEST`.

## Device Log Confirmation From `965b4d4` (`Backport27.log`)
- `[lift] BP27AutoLayoutLift preflight OK (17/17 symbols resolved, 15/17 block-free lifted methods live-ready)`
- Zero Safe Mode, zero anomalies, live mode switching fired immediately with zero respring.

## Exact `27.3.1` `WindowControlsPrototypeSettings` Decoded (`0x2bbdee0ac`)
| Property | Exact `27.3.1` Value |
|---|---|
| `tapMorphSpring` | `dampingRatio = 0.72`, `response = 0.30`, `retargetImpulse = 0.016` |
| `hoverMorphSpring` | `dampingRatio = 0.72`, `response = 0.30`, `retargetImpulse = 0.016` |
| `bounceExpansionSpring` | `dampingRatio = 0.86`, `response = 0.15` |
| `bounceCollapseSpring` | `dampingRatio = 0.86`, `response = 0.15` |
| `bounceScale` | `0.96` (`init` sets `1.1`, `setDefaultValues` sets `0.96`) |

## `SBTopAffordanceViewController` `bodydiff27` Summary
- `16.0`: **85** methods · `27.3.1`: **50** methods · Same Sig: **25** · Only `27.3.1`: **25** · Only `16.0`: **60** (full JSON/MD in `specs/LIFTS/bodydiff_phase3_topaff.{json,md}`).

## Files Added / Upgraded
| File | Changes |
|---|---|
| `WindowControls/BP27WindowControlsView.{h,m}` | Faithful ObjC port of `WindowControlsPrototypeSettings`, `WindowControlView` (`xmark`/`minus`/`arrow.up.left.and.arrow.down.right` glyphs, hover+press spring morph, focused/unfocused colors), `WindowControlsView` (`Collapsed`/`Hovered`/`Expanded` state machine, `UIHoverGestureRecognizer`, `UIContextMenuInteraction`, Light/Dark adaptive blur, RTL leading/trailing placement, pass-through `pointInside:`), and `WindowControlsContextMenuAccessoryView` |
| `WindowControls/BP27WindowControls.{h,m}` | Full `SWKWindowControlsViewController` API (`initWithElements:placement:delegate:`, `focus`, `unfocus`, `isPresentingMenu`, `dismissMenuIfPresented`, `setHighlightedIfNeeded:animated:`, `updateAdaptiveStyle:adaptive:`, `transitionMenuBarControlsToPresented:animated:completion:`) + `BP27LiftRT` class aliases (`SWKWindowControlsViewController`, `SBWindowControlsWrapperView`) |
| `SystemUI/BP27TopAffordance.m` | 6 live hooks on `SBTopAffordanceViewController` (`viewDidLoad`, `updateContextMenuWithLayoutRole:...` w/ Zoom/Unzoom fix, `setHidden:`, `setOverrideUserInterfaceStyle:`, `setHighlighted:`, `dismissAnimated:`), `96×40 pt` wrapper preventing spring clipping, RTL placement sync, live `Double-Tap to Zoom`, hides `16.0` `_dotsView` whenever traffic lights are active |

## Honest Status Note
- Window controls now match `27.3.1`'s real spring physics, glyph reveal, focus/highlight/adaptive states, and context tiling menu wired directly to stock `UIAction`s (`_closeAction`, `_removeFromSetAction`, `_fullScreenAction`, `_leftSplitAction`, `_rightSplitAction`, `_maximizationAction`, `_moveToDisplayAction`).
- **Still pending for true multi-window feel & top-edge Menu Bar:** Phases **4** (`SBMenuBar*` 21 classes + `UIMainMenuSystem` IPC) and **5** (`SBFluidSwitcher*` / `SBContinuousExpose*` / `SBSwitcherController` — side strip, stage composition, drag/resize/switcher internals).

## Next Phase
Phase 4: Full `SBMenuBar*` (all 21 classes) + `UIMainMenuSystem` IPC (48 classes in `Backport27UIK`), retiring the disabled `BP27LiveWiring.m` stand-in.
