# Backport27 Master Subsystem Parity Matrix (`20A8372` vs `24C101`)

Generated directly from `dsc160` (`SpringBoard` + `SpringBoardFoundation` + `DisplayAndBrightnessSettings` + `ContinuousExposeModule`) vs `dsc2731` (`SpringBoard` + `SpringBoardFoundation` + `DisplayAndBrightnessSettings` + `SystemUIWindowingKit`).

Status legend:
- `VERIFIED` — implemented and verified against `27.3.1` ARM64e bytecode (Unicorn / host test / build)
- `PARTIAL` — real pieces ported, remaining `27.3.1` deltas still open
- `MISSING` — not yet ported into `Backport27`
- `NEEDS DEVICE TEST` — code complete and locally built, awaiting live iPad verification

---

## 1. Settings (`com.apple.Preferences`)
| Item | 16.0 | 27.3.1 | Status |
|---|---|---|---|
| `SBChamoisWindowingEverEnabled` gate | Present in `DBSMultitaskingContinuousExposeController` (`0x200e667c4`) | Removed from `SBAppSwitcherDefaults` | `VERIFIED` / `NEEDS DEVICE TEST` (`Settings/BP27Settings.m`, switch `smtoggle`) |
| Exact `27.3.1` `SBAppSwitcherDefaults` keys | Missing `medusaMultitaskingEnabled` & 4 `flexibleWindowing*` keys | 24 properties verified at `0x1bc8d7314` / `0x1bc98d440` | `VERIFIED` / `NEEDS DEVICE TEST` (`Settings/BP27Settings.m`, switch `native_settings`) |
| Windowing Mode picker (`Off` / `Windowed Apps` / `Stage Manager`) | Stage Manager On/Off only | 3-way mode selector | `VERIFIED` / `NEEDS DEVICE TEST` (animated 3-card visual picker w/ Reduce Motion support, 10 live `27.3.1` toggles in `Settings/BP27Settings.m`; see `specs/LIFTS/PHASE6-SETTINGS-CC.md`) |
| Strip / Dock / External Display sub-toggles | Inside `DBSContinuousExposeLayoutTableViewCell` | Exposed via `SBChamoisHideStrips*` / `SBChamoisHideDock*` | `VERIFIED` / `NEEDS DEVICE TEST` (`BP27Settings.m`) |
| Standalone top-level *Multitasking & Gestures* pane | Under `Home Screen & Dock` | Dedicated top-level pane | `VERIFIED` / `NEEDS DEVICE TEST` (`PSUIPrefsListController` top-level row in `Settings/BP27Settings.m`) |

## 2. Control Center (`ContinuousExposeModule.bundle`)
| Item | 16.0 | 27.3.1 | Status |
|---|---|---|---|
| `isContinuousExposeEverEnabled` / `setContinuousExposeEnabled:` bypass | Gates toggle behind `SpringBoardEducation` (`0x48e0`) | Removed | `VERIFIED` / `NEEDS DEVICE TEST` (`SystemUI/BP27SystemUI.m`, switch `smtoggle`) |
| Atomic sync with `SBMedusaMultitaskingEnabled` & mode coordinator | Not present | Unified windowing mode state | `VERIFIED` / `NEEDS DEVICE TEST` (`BP27SystemUI.m` routes CC through `BP27WindowingModeCoordinator`) |
| `ControlCenterInChamoisExtended` | Absent | `FeatureComplete` | `VERIFIED` / `NEEDS EXT DISPLAY` (`SystemUI/BP27SystemUI.m` `SBControlCenterController` hook; see `specs/LIFTS/PHASE6-SETTINGS-CC.md`) |

## 3. Mode-Conflict Coordinator (Full Screen / Windowed Apps / Stage Manager / Extended Display)
| Item | 16.0 | 27.3.1 | Status |
|---|---|---|---|
| Single canonical mode state machine (`Off` / `WindowedApps` / `StageManager`) | Separate `chamoisWindowingEnabled` bool only | `medusaMultitaskingEnabled` + `chamoisWindowingEnabled` + `shouldUpdateExternalDisplayMirroringWhenWindowManagementStyleUpdates` | `VERIFIED` / `NEEDS DEVICE TEST` (`BP27WindowingModeCoordinator.{h,m}` + 5/5 host tests) |
| Contradictory persisted-state normalization (`chamois=YES, medusa=NO`) | Undefined | Canonicalized to `StageManager` | `VERIFIED` / `NEEDS DEVICE TEST` |
| Re-entrant notification guard (CC ↔ Settings ↔ SpringBoard) | None | Single dispatch authority (`isApplyingTransition`) | `VERIFIED` / `NEEDS DEVICE TEST` |
| External display mirroring sync policy on mode change | Manual only | Controlled by `SBShouldToggleExternalDisplayMirroringWhenWindowManagementStyleUpdates` | `VERIFIED` / `NEEDS DEVICE TEST` |
| Classic Split View / Slide Over mutual exclusion | Implicit inside 16.0 Chamois | Explicit mode transition rules | `VERIFIED` / `NEEDS DEVICE TEST` |

## 4. Three-Dot Menu / Window Controls (`SBTopAffordance*` & `SystemUIWindowingKit`)
Class delta: `16.0` has `7` classes (`SBTopAffordanceDotView`, `SBTopAffordanceDotsView`, `SBTopAffordanceMenuInteractionMetric`, `SBTopAffordanceViewController`, `_SBTopAffordanceView`, ...); `27.3.1` **removed** the 3-dot views and unified `SBTopAffordanceViewController` with **`SWKWindowControlsViewControllerDelegate` (`SystemUIWindowingKit`)** + **21 new `SBMenuBar*` classes**.
| Item | 16.0 | 27.3.1 | Status |
|---|---|---|---|
| `_setTopAffordanceTransitionDefaultValues` springs | `0x1c5f104c8` | `0x22a44dac8` | `VERIFIED` (13/13 keys identical — 0 diffs) |
| `SBTopAffordanceViewController` logic / hit-testing / presence / actions | 16.0 dots menu (`hitTestExtend = 20pt` identical) | `SWKWindowControls` + `SBTopAffordanceControlling` | `VERIFIED` / `NEEDS DEVICE TEST` (`BP27TopAffordance.m` 10 live hooks: top-leading `superview` corner mount, hides all 6 stock pill views, hooks `setHidden:forReason:animated:` / `didChangeToPresence:` / `viewDidDisappear:` / pre-close blur teardown; see `specs/LIFTS/PHASE5-SWITCHER.md`) |
| Traffic-light `SBWindowControlsWrapperView` + `SBMenuBarManager` | Absent | 21 `SBMenuBar*` + `SystemUIWindowingKit` | `VERIFIED` / `NEEDS DEVICE TEST` (1:1 `SystemUIWindowingKit` 4-state `dim/compact/hover/active`, exact `0x2bbdfa2f0`/`0x2bbdfa318` capsule tables `41/92/116 x 22/36/44`, `0x2bbdf8058` translation, `0x2bbdf8a58` menu attachment, `hoverTimeout`, `accessibilityPerformEscape`, `HorizontalDistribution`, wrapper enlarged `124x48`; live 21-class `SBMenuBar*` w/ `BP27_TopAffordanceApplyTilingZone` + `SBMainWorkspace.mainWindowScene.layoutStateProvider` app name + sandbox-safe Darwin `notify_set_state`/`notify_get_state` IPC bridge from `BP27UIK.m`) |

## 5. `SBFluidSwitcher*` Transitions, Gestures & Item Container (`33` shared classes, `+6 / -2`)
| Item | 16.0 | 27.3.1 | Status |
|---|---|---|---|
| `SBFluidSwitcherAnimationSettings _setHomeGestureAnimationDefaultValues` | 8 springs w/ `retargetImpulse = 0.016–0.02`, mismatched top/bottom rows | 8 unified curves, `retargetImpulse = 0.0` | `VERIFIED` / `NEEDS DEVICE TEST` (`BP27SwitcherAnimations.m`) |
| `SBFluidSwitcherAnimationSettings setDefaultValues` (`homeScreenOpacitySettings`) | `0.601 / 0.444` | `1.0 / 0.230` | `VERIFIED` / `NEEDS DEVICE TEST` (`BP27SwitcherAnimations.m`) |
| `_setEntityPresentationDefaultValues` & `_setKeyboardShortcutDefaultValues` | `0x1c5f10634`, `0x1c5f10674` | `0x22a44dc34`, `0x22a44dc74` | `VERIFIED` (0 diffs) |
| `SBFluidSwitcherItemContainer` (`183` vs `240` methods) | Uses `isOccludedInCenterStage`, `supportsSwitcherDragAndDrop` | Adds `isOccludedInContinuousExposeStage`, `titleAndIconOpacity`, `pointerInteractionHitTestPadding`, `splitterWidth`, `slideOverMargin`, `blurthroughView` | `VERIFIED` / `NEEDS DEVICE TEST` (`BP27SwitcherPhase5.m` + `BP27SwitcherContainerLift.gen.c` 5/5 lifted, symbolic `IVOFF`, HeaderView/FooterView/ContentView hooks, shadow & corner-radius sync; see `specs/LIFTS/PHASE5-SWITCHER.md`) |
| `SBFluidSwitcherGestureManager` (`244` vs `314` methods) | 16.0 trapezoid exclusion + floating gesture gates | Constant/percentage distance trapezoids + unified windowing gestures | `PARTIAL` (floating Slide Over swipe-up/pin exclusion live in `BP27SwitcherPhase5.m`; full trapezoid lift open) |
| `SBFluidSwitcherViewController` (`+458 / -75`) | Stock 16.0 | 27.3.1 | `PARTIAL` (`bodydiff_phase5d.{json,md}` triaged; live overlay auto-hide fix active; full lift open) |
| `SBFluidSwitcherGestureWorkspaceTransaction` (`+32 / -12`) | Stock 16.0 | 27.3.1 | `PARTIAL` (`_begin/end/isDeferringCompletionForReason:` + cleanup hooks live in `BP27SwitcherPhase5.m`) |
| `SBAppSwitcherSettings` / `SBMedusaSettings` / `SBFluidSwitcherAnimationSettings` | Stock 16.0 defaults | 27.3.1 `setDefaultValues` | `VERIFIED` / `NEEDS DEVICE TEST` (exact constants decoded from `0x22ab47f9c`, `0x22aa15d20`, `0x22a44bfd4` applied live in `BP27SwitcherPhase5.m`) |

## 6. `SBFlexibleWindowing*` & `SBWindowing*` (`0` in 16.0 vs `24` in 27.3.1)
| Item | Verification | Status |
|---|---|---|
| `_isDockVisibleForBoundingBox:` (`0x22a677ff8`) | **360/360** Unicorn bit-exact (lifted C via `a2c27`) | `VERIFIED` (`BP27AutoLayoutLift.gen.c` + `proof_autolayout_full.py`) |
| `_isStripVisibleForBoundingBox:` (`0x22a677d68`, LTR+RTL) | **432/432** Unicorn bit-exact (lifted C via `a2c27`) | `VERIFIED` (`BP27AutoLayoutLift.gen.c` + `proof_autolayout_full.py`) |
| `_stageAreaForBoundingBox:` (`0x22a677e90`) | **120/120** Unicorn bit-exact (lifted C via `a2c27`) | `VERIFIED` / **LIVE-HOOKED** (`BP27AutoLayoutLift.gen.c` + `BP27SwitcherLiveFixes.m`) |
| `_boundingBoxForSpace:` (`0x22a677830`) | Exact min/max across all items | `VERIFIED` (`BP27FlexibleLayout.m`) |
| `_updateOccupiedAreaForSpace:` (`0x22a676fb8`) | Exact 2D union slab area | `VERIFIED` (`BP27FlexibleLayout.m` + test #7) |
| `_updateOcclusionStatusForItemsInSpace:` (`0x22a676d24`) | Multi-rect full occlusion + Slide-Over rule | `VERIFIED` (`BP27FlexibleLayout.m` + test #7) |
| `_updateOwnedRectEdgesForSpace:` (`0x22a678268`) | Front-to-back `owned` vs `intersected` | `VERIFIED` (`BP27FlexibleLayout.m` + test #8) |
| `_updateGroupingsOnSpace:` (`0x22a677220`) | Excludes overlapped/Slide-Over; gap `<= interItemSpacing` | `VERIFIED` (`BP27FlexibleLayout.m` + test #8) |
| `SBSwitcherFlexibleWindowingSnapPaddingSettings` (`0x22ac2d958`) | Exact values extracted (`0, 5, 10, 10, 20`) | `VERIFIED` (`BP27FlexibleLayout.m`) |
| `_snapPositionOfItem:toRect:` (`0x22a675f10`) & `_snapSizeOfItem:toRect:` (`0x22a67690c`) | Lifted 0-unlifted, 0 raw ptrs (`BP27AutoLayoutLift.gen.c`) | `PARTIAL` (lifted & preflighted; standalone Unicorn harness pending) |
| `_updateCompactedFramesForSpace:` (`0x22a677adc`) | Exact clamp + `switcherPileCompactingFactor` (`0.6`) pull + `screenScale` rounding; lifted 0-unlifted | `VERIFIED` (`BP27AutoLayoutLift.gen.c` + test #9) |
| `_updateExposeFramesForSpace:` (`0x22a678604`) | **17/17 methods + 8/8 block closures lifted** (`4,985 insns, 0 unlifted, 0 raw ptrs`) | `VERIFIED` (`BP27AutoLayoutLift.gen.c` + `specs/LIFTS/PHASE2-WINDOWING-TREE.md`) |
| Live `SBWindowing*` modifier tree (all 24 classes) | All 24 classes + `SBDockToStageZoomWindowingModifier` + `BP27WindowingSettings` implemented, aliased & live-wired (`SBSwitcherChamoisSettings` 8 hooks) | `VERIFIED` / `NEEDS DEVICE TEST` (`BP27WindowingTree.{h,m}`, `windowing_tree_test.m` 6/6) |
| `maximumNumberOfAppsOnStage = 4` (16.0) vs unlimited (27.3.1) | Proven `_SBLayoutRoleMaskAppLayout = 0x3f6` (`7` non-center roles `1,2,5..9` valid in 16.0) | `VERIFIED` / `NEEDS DEVICE TEST` (`BP27SwitcherLiveFixes.m` raises Windowed Apps to `7`) |

## 7. Extended Display & Supporting Daemons (blocked on external display for live verification)
| Component | Status |
|---|---|
| `BP27DisplayProvider.m` (`SBSceneHostingDisplayControllerProvider`) | `NEEDS DEVICE TEST` (confirmed registered on device in `Backport27.log`!) |
| `BP27ExtendedDisplayController.m` + `BP27DisplayScale.m` + `BP27PerDisplayChrome.m` | `VERIFIED` / `NEEDS EXT DISPLAY` (1:1 `SBDDisplayScaleMapping +withDisplay:`, `SBDDisplayModeSettingsService` backed by exact `27.3.1` `SBDisplayModeSettings`/`SBExtendedDisplayContentsScaleAndDontFileRadars`/`SBExternalDisplayCloningTargetIdentifier`, `SBDDisplayProfileManager`, `SBDisplayArrangementItem`/`SSKDisplayArrangementItem`; see `specs/LIFTS/PHASE9-DISPLAY-FOCUS-CLIENTS.md`) |
| `BP27KeyboardFocus.m` | `PARTIAL` / `NEEDS EXT DISPLAY` (disconnect recovery live on `SBWorkspaceKeyboardFocusController`, 5 core pipeline aliases; full 39-class coalition replacement open) |
| `BP27PTR.m` (`pointeruid`, 6 verified live hooks) | `VERIFIED` / `NEEDS EXT DISPLAY` (`shakeToFind` exact `0x100015cb0..0x100015d00` + `PUIDPointerSettings setDefaultValues` exact `0x100015500..0x100015770`; kill switches `ptr_shake`, `ptr_settings`; see `specs/LIFTS/PHASE8-DAEMONS.md`) |
| `BP27AUD.c` (`mediaserverd` `QuiesceableWiredConnection` bridge) | `PARTIAL` / `NEEDS EXT DISPLAY` (`MediaExperience` `26→107` delta audited in `specs/LIFTS/PHASE8-DAEMONS.md`) |
| `BP27BBD.m` (`backboardd` clone mirroring + pointer exit) | `NEEDS EXT DISPLAY` (`specs/LIFTS/PHASE8-DAEMONS.md`) |
| `BP27AV.m` (`AVKit`) + `BP27UIK.m` (`UIKitCore`) | `VERIFIED` / `NEEDS DEVICE TEST` (full `UIMainMenuSystemConfiguration` 8-pref contract, `_UIMainMenuSession`/`Identifier`, `UIMainMenuSystem` rebuild + live Darwin `notify_set_state`/`notify_get_state` command bridge for New Window/Close/Undo/Redo/Copy/Paste, `windowingSoftwareKeyboardAllowed` hw-keyboard policy, `UISceneWindowingBehaviors`) |
| `Backport162` `16.0` bug audit (`Phase 7`) | `VERIFIED` (`specs/LIFTS/PHASE7-160-BUG-AUDIT.md`; `g1d_snapguard`, `g1d_emptydismiss`, `g2c_autohide`, `g2f_closepivot` ported; `G1D_RemovalOwner` & `g2c_scenemgr` open pending ext display) |
| `Guard/BPGuard.c` (boot guard) | `VERIFIED` (9/9 host tests) |
## 8. Waves 0–8 Strict `27.3.1` Lift Run Summary (Measured, `verify_errs=0` Across All 10 `.gen.c` Files)
| Wave | Scope | Lifted Methods (insns) | Pure-Leaf / Proof Unicorn | Live `16.0` Hooks | Honestly Open / Blocked |
|---|---|---:|---:|---:|---|
| Wave 0 | `a2c27` (`blraa`/`blrab` PAC fix, `x19-x28` `adrp`, `methname`/`const` folding, `super2`, `sret`, `jt`, `verify_lifted_c`) + `BP27AutoLayoutLift` | 17m + 8 blk (4,985) | **976/976** + 6/6 smoke | Live via `BP27LiveAutoLayout.m` | Device verification pending |
| Wave 1 | `SBWindowingStrip` / `FormatAdapter` + exact `27.3.1` `WindowingSettings` defaults | 6 (53) | **10/10** | Preflighted in `Slice 4` | 8 skipped (cold `dispatch_once` / `NSZone` / `27.3.1`-only `SBDisplayItemLayoutAttributes`) |
| Wave 2 | `HomeGesture`, `HomeGestureRoot`, `FullScreenToHomeIconZoom`, `FullScreenAppLayout`, `WindowDrag`, `ItemResize`, `ArcSwipe`, `Root`, `Default`, `SplitResize` | 160 (2,925) | **108/108** | **88** (`BP27Wave2.m`) | `presentationAttributesForShelf:` quarantined (nested-struct `x8` return); larger methods & `27.3.1`-only classes/ivars open |
| Wave 3 | `ContinuousExpose*`, `StripLayout/Model`, `Expose`, `HomePeek`, `AppExpose` | 82 (1,283) | **87/87** | **16** (`BP27Wave3.m`) | Larger (`>80` insn) methods & `27.3.1`-only Strip/Expose classes open |
| Wave 4 | `SBFluidSwitcherItemContainer`/`Header`/`Footer`, `GestureManager`, `GestureWorkspaceTx`, `ViewController`, `SBSwitcherController`, `SnapshotImageCache` | 142 (2,982) | **15/15** | **123** (`BP27Wave4.m`) | `_gestureType` (`_NSRequestConcreteImplementation`) & raw-ivar methods safely excluded; remaining `>60`-insn methods open |
| Wave 5 | `SBTopAffordanceViewController`, `SBWindowControlsWrapperView`, `SBMenuBar*` + `BP27WindowControlsView` / 21-class `BP27MenuBar` | 27 (435) | **6/6** | **9** (`BP27Wave5.m`) + 10 (`BP27TopAffordance.m`) | `updateWindowControlsLayout:` quarantined (custom struct arg); full `SBMenuBarManager` (172m) & Swift `SWK` deltas open |
| Wave 6 | `BP27Settings.m`, `BP27SystemUI.m`, `BP27WindowingModeCoordinator.m` | — | 5/5 host tests | 100% live (zero dead toggles) | Gesture/Restore-Windows/Ext-Display toggles kept hidden until live hooks ship |
| Wave 7 | `SBExtendedDisplayController`, `SBExternalDisplayService`, `SBKeyboardFocus*`, `BBD`/`PTR`/`AUD` | 9 (55) | **3/3** | 0 (`1` raw-ivar skipped) + existing `Display`/`BBD`/`PTR`/`AUD` | **Real 16.0 daemon binaries found on disk & diffed:** `daemon_diff_backboardd.md` (`+29/-92/~49`), `daemon_diff_pointeruid.md` (`+2/-0/~16`, incl. `shakeToFind`). Live dual-display verification still requires an external monitor; `audiomxd` did not exist separately on `16.0` (`sbin/mediaserverd` hosts it). |
| Wave 8 | `SBPIPController`, `SBPIPContainerViewController`, `SBTransientOverlay*`, `SBRemoteTransientOverlayHostVC` + `BP27UIK`/`BP27AV` | 58 (733) | **15/15** | **52** (`BP27Wave8.m`) | Remaining `>60`-insn methods + full `UIMainMenuSystem` XPC bridge |
| **Full Uncapped Pass** | All remaining shared-with-`16.0` methods (`max_insns=220`, NO per-class cap) across 19 core classes (`BP27FullLift.gen.c` + `BP27FullHooks.m`, incl. `CGRect`/`CGPoint`/`CGSize`/`UIEdgeInsets` struct args) | **+526 (+12,420)** | **30/30** | **+394** (`BP27FullHooks.m`) | `initialDiffuseShadowParameters`, `initialRimShadowParameters`, and `scrollViewWillEndDragging:withVelocity:targetContentOffset:` (`inout CGPoint *`) quarantined |
| **Big-Method Pass (audited)** | Remaining non-block shared methods (`221..650` insns) across 19 core classes (`BP27BigLift.gen.c` + `BP27BigHooks.m`) | **+1 (+335)** | **0/0** (1/1 compiled `-Werror`) | **+1** (`BP27BigHooks.m`) | 1 `const_addr` fn quarantined (`scrub_unsafe_lifted.py`; see `specs/LIFTS/BIG-PASS.md`) |
| **Stack-Block Auto-Lift Pass (audited)** | Auto-discovered `27.3.1` chained-rebase `Block_descriptor` + lifted block invoke closures (`tools/a2c27/lift_blocks27.py` -> `BP27BlockLift.gen.c` + `BP27BlockHooks.m`) | **+38m + 45 blk (+2,775 parent insns)** | **0/0** (38/38 compiled `-Werror`) | **+30** (`BP27BlockHooks.m`) | 8 `const_addr` + 1 `got_cls` `__objc_doubleobj` (`_blurItemContainer`) quarantined |
| **Extended 15-Class Pass (audited)** | Strictly-audited lift across 15 additional shared `SB*` classes (`tools/a2c27/lift_extended_wave.py --tag ext` -> `BP27ExtLift.gen.c` + `BP27ExtHooks.m`, skipping redundant `Settings` getters) | **+981 (+10,985)** | **111/111** | **+434** (`BP27ExtHooks.m`) | `_getContentScale:translation:fromRect:entity:` (`CGPoint *`) quarantined; 2 missing `dsc160` gsyms filtered; see `specs/LIFTS/EXT-PASS.md` |
| **Extended2 15-Class Pass (audited)** | Strictly-audited lift across 15 more shared `SB*` classes (`--tag ext2 --max-insns 220` -> `BP27Ext2Lift.gen.c` + `BP27Ext2Hooks.m`) | **+794 (+13,807)** | **627/627** | **+705** (`BP27Ext2Hooks.m`) | 8 fns quarantined; 3 missing `dsc160` gsyms filtered; 25 `CALLFN` + `NSRange`/`CALLSUPER` fixes; see `specs/LIFTS/EXT2-PASS.md` |
| **Extended3 20-Class Pass (audited)** | Strictly-audited lift across 20 core FloatingDock / Switcher / Modifier / Shelf / Grabber / IndirectPan classes (`--tag ext3 --max-insns 220` -> `BP27Ext3Lift.gen.c` + `BP27Ext3Hooks.m`) | **+598 (+10,536)** | **258/258** | **+447** (`BP27Ext3Hooks.m`) | 1 fn quarantined; 11 `CALLFN` + `NSRange`/`CALLSUPER` fixes; see `specs/LIFTS/EXT3-PASS.md` |
| **Extended4 25-Class Pass (audited)** | Strictly-audited lift across 25 core WindowScene / StatusBar / Shelf / AppExpose / SwitcherModifier classes (`--tag ext4 --max-insns 220` -> `BP27Ext4Lift.gen.c` + `BP27Ext4Hooks.m`) | **+480 (+11,941)** | **147/147** | **+426** (`BP27Ext4Hooks.m`) | 2 fns quarantined; 2 missing `dsc160` gsyms filtered; 9 `CALLFN` + 66 `CALLMSG`/`CALLSUPER` fixes; see `specs/LIFTS/EXT4-PASS.md` |
| **Extended5 25-Class Pass (audited)** | Strictly-audited lift across 25 core Display / Scene / Overlay / Transition / Modifier classes (`--tag ext5 --max-insns 220` -> `BP27Ext5Lift.gen.c` + `BP27Ext5Hooks.m`) | **+799 (+15,570)** | **234/234** | **+658** (`BP27Ext5Hooks.m`) | 2 fns quarantined; 1 missing `dsc160` gsym filtered; 6 `CALLFN` + 41 `CALLMSG`/`CALLSUPER` fixes; see `specs/LIFTS/EXT5-PASS.md` |
| **Extended6 21-Class Pass (audited)** | Strictly-audited lift across 21 core Modifier / Layout / Dock / Shadow / Gesture classes (`--tag ext6 --max-insns 220` -> `BP27Ext6Lift.gen.c` + `BP27Ext6Hooks.m`) | **+244 (+5,777)** | **138/138** | **+207** (`BP27Ext6Hooks.m`) | 2 `CALLFN` + 12 `CALLMSG`/`CALLSUPER` fixes; `0` quarantined; see `specs/LIFTS/EXT6-PASS.md` |
| **Extended7 20-Class Pass (audited)** | Strictly-audited lift across 20 core Switcher / Window / Resize / Pan / Grid classes (`--tag ext7 --max-insns 220` -> `BP27Ext7Lift.gen.c` + `BP27Ext7Hooks.m`) | **+189 (+5,769)** | **54/54** | **+157** (`BP27Ext7Hooks.m`) | 3 `_OUTLINED_FUNCTION_0` quarantined; 3 `CALLFN` + 24 `CALLMSG`/`CALLSUPER` fixes; see `specs/LIFTS/EXT7-PASS.md` |
| **Extended8 20-Class Pass (audited)** | Strictly-audited lift across 20 core Rotation / PIP / ContentView / LayoutState classes (`--tag ext8 --max-insns 220` -> `BP27Ext8Lift.gen.c` + `BP27Ext8Hooks.m`) | **+128 (+2,488)** | **27/27** | **+102** (`BP27Ext8Hooks.m`) | 1 `CALLFN` + 5 `CALLMSG`/`CALLSUPER` fixes; `0` quarantined; see `specs/LIFTS/EXT8-PASS.md` |
| **Extended9 20-Class Pass (audited)** | Strictly-audited lift across 20 core HomeGesture / MixedGrid / EntityRemoval / Highlight classes (`--tag ext9 --max-insns 220` -> `BP27Ext9Lift.gen.c` + `BP27Ext9Hooks.m`) | **+118 (+3,300+)** | **72/72** | **+94** (`BP27Ext9Hooks.m`) | 1 raw-self+offset + 1 unsafe quarantined; 6 missing `dsc160` `_SBHIconGridSizeClass*` gsyms filtered; see `specs/LIFTS/EXT9-PASS.md` |
| **Extended10 24-Class Pass (audited)** | Strictly-audited lift across 24 uncovered core `SB*` classes (`SBAppLayout`, `SBRecentAppLayouts`, `SBDeviceApplicationSceneView`, `SBFluidScrunchGestureRecognizer`, `SBBarSwipeAffordanceView`, `SBWindow`, `SBStatusBarStateAggregator`, etc.) | **+449 (+10,100+)** | **84/84** | **+350** (`BP27Ext10Hooks.m`) | 62 raw-self+offset / `_statusBarData` / weak-ivar fns quarantined; `templatesForTouchType:` deduplicated; 2 `CALLFN` + 8 `CALLMSG` fixes; see `specs/LIFTS/EXT10-PASS.md` |
| **Extended11 22-Class Pass (audited)** | Strictly-audited lift across 22 uncovered core `SB*` classes (`SBWorkspaceTransitionRequest`, `SBHomeGesturePanGestureRecognizer`, `SBApplicationSceneHandle`, `SBLayoutState`, `SBTraitsEmbeddedDisplayPipelineManager`, etc.) | **+250 (+4,301)** | **72/72** | **+196** (`BP27Ext11Hooks.m`) | 39 raw-self+offset quarantined; 1 missing `dsc160` gsym filtered; 3 `CALLFN` + 1 `CALLMSG` fixes; see `specs/LIFTS/EXT11-PASS.md` |
| **Extended12 Core-11 Reclaim (audited)** | Reclaim pass on the 11 core classes (`max_insns=650`) after fixing `a2c27.py` (`__TEXT.__oslogstring` + `0xfeedfacf` `dso_handle`), adding 7 `16.0` system classes, and enforcing dataflow `find_raw_self_offset` | **+21 (+850+)** | **21/21** compiled | **+15** (`BP27Ext12Hooks.m`) | 255 raw-ivar + 109 `27.3.1`-only-ivar + 23 `27.3.1`-only-cls skipped safely; see `specs/LIFTS/EXT12-PASS.md` |
| Earlier | `BP27SwitcherContainerLift.gen.c` (5m/57i) + `BP27MilestoneCLift.gen.c` (4m/22i) | 9 (79) | Verified | **4** (`BP27MilestoneC.m`) + Phase 5 | — |

**Grand total in final `.deb` (post-`deep_safety_audit.py` + `fix_msg_super_abi.py` + 346-fn raw-`self+offset` scrub):** **5,933 lifted `27.3.1` functions/blocks across 25 `.gen.c` files (`262` unique covered classes, `5,850` manifest entries; `0` `UNLIFTED`, `0` raw `27.3.1` pointers, `0` `/* const_addr */`, `0` dangling ADRP, `0` CFG SP overflows, `0` raw `self+offset` LD/ST OR add-addr ivars across all live-hooked files, `0` nested-struct/ptr-to-struct/float/`CALLFN`/`CALLMSG`/`CALLSUPER`/`NSRange` ABI mismatches, `0` `_cmd=0ULL` forwards, `0` missing `dsc160` gsyms), 3,074/3,074 Unicorn bit-exact cases + 6/6 smoke, 4,385 unique safe live SpringBoard hooks (`0` duplicates), plus 1:1 `SystemUIWindowingKit` 4-state controls, 1:1 `SpringBoardDisplay` scale/settings/predicate/profile layer, live `UIKitCore`<->`SBMenuBarManager` Darwin IPC bridge, `BP27PTR.m` `shakeToFind` + `PUIDPointerSettings setDefaultValues`, and safe `os_log_*_impl` no-op intercepts in `BP27LiftRT.m`.**
