# CENSUS-IPADOS27 — Multi-Process Binary Census (`16.0 20A8372` → `27.3.1 24C101`)

Measured directly from the extracted **`iPad14,3`/`14,4`/`14,5`/`14,6`** caches and daemon binaries (no guessing, no hearsay).

## 0. Extracted Artifacts (Outside Git Repo, `/Users/infernowolf19/Downloads/stage-manager/analysis/`)

| Artifact | Build | UUID / Size | Status |
|---|---|---|---|
| `dsc160/com.apple.dyld/dyld_shared_cache_arm64e` | **16.0 `20A8372`** | `92381BEE-55B3-36E3-B3AF-9709707638FC` (2,595 images, 42 subcaches, 3.0 GB) | Verified from `Archive.zip` |
| `dsc162/20C65__iPad14,3_4_5_6/dyld_shared_cache_arm64e` | **16.2 `20C65`** | `C3B25855-82CD-3726-9C3D-7BD4460FF26A` (3.1 GB) | Extracted for reference |
| `dsc2731/24C101__iPad14,3_4_5_6/dyld_shared_cache_arm64e` | **27.3.1 `24C101`** | `8A95C9D8-1676-35F5-944F-7AF628869BD1` (4,783 images, 81 subcaches, 7.0 GB) | Extracted (OS `27.3`, Format `NewFormatTLVs`, Slide v5) |
| `FeatureFlags160/` | 16.0 `20A8372` | 281 plists (`SpringBoard.plist` 26 keys, `UIKit.plist` 45 keys) | Extracted |
| `FeatureFlags2731/` | 27.3.1 `24C101` | 19 domain plists (`SpringBoard.plist` 89, `UIKit.plist` 111, `MediaExperience.plist` 50, `AudioSession.plist` 7) | Ranged HTTP pull (8.6 MB) |
| `bins2731/` | 27.3.1 `24C101` | `SpringBoard.app/SpringBoard`, `usr/libexec/backboardd` (800 KB), `usr/libexec/audiomxd` (145 KB), `PointerUIServices.framework/Support/pointeruid`, `com.apple.PointerUI.pointeruid.plist` | Ranged HTTP pull |

> **Local `16.0` (`20A8372`) binaries verified on disk** (used for exact `ipsw class-dump --diff` reports under `specs/LIFTS/`):
> - `/Users/infernowolf19/Downloads/stage-manager/libexec/backboardd` (1.2 MB) — diff: `specs/LIFTS/daemon_diff_backboardd.md`
> - `/Users/infernowolf19/Downloads/stage-manager/sbin/mediaserverd` (199 KB; `audiomxd` did not exist separately on `16.0`)
> - `/Users/infernowolf19/Downloads/stage-manager/CoreServices/SpringBoard.app/SpringBoard` (107 KB)
> - `/Users/infernowolf19/Downloads/stage-manager/analysis/bins160/Library/PrivateFrameworks/PointerUIServices.framework/Support/pointeruid` (376 KB) — diff: `specs/LIFTS/daemon_diff_pointeruid.md`
> - `/Users/infernowolf19/Downloads/stage-manager/analysis/bins160/Library/ControlCenter/Bundles/ContinuousExposeModule.bundle/ContinuousExposeModule`

---

## 1. Headline Feasibility Verdict: **GO** (Dramatically Better Than Expected!)

**Almost the entire iPadOS 27.3.1 windowing, display, pointer, and audio stack is still 100% Objective-C!**

| Image / Binary | 16.0 ObjC lines | 27.3.1 ObjC lines | 27.3.1 Swift lines | Notes |
|---|---:|---:|---:|---|
| **`SpringBoard`** | 1,970 classes | **3,074 classes** (207,564 lines) | **0** | **100% Objective-C!** (+1,393 / -289 classes) |
| **`QuartzCore`** | 5,571 | 7,165 | **0** | 100% ObjC |
| **`SpringBoardFoundation`** | 6,980 | 7,898 | **0** | 100% ObjC |
| **`SpringBoardServices`** | 4,214 | 7,107 | **0** | 100% ObjC |
| **`SpringBoardUIServices`** | 7,315 | 11,360 | **0** | 100% ObjC |
| **`SpringBoardUI`** | 2,154 | 1,863 | **0** | 100% ObjC |
| **`SpringBoardHome`** | 27,653 | 40,646 | 1,641 | Mostly ObjC |
| **`FrontBoard`** | 3,982 | 4,412 | **0** | 100% ObjC |
| **`FrontBoardServices`** | 4,855 | 6,196 | **0** | 100% ObjC |
| **`BackBoardServices`** | 4,218 | 6,723 | **0** | 100% ObjC |
| **`BackBoardHIDEventFoundation`** | 1,209 | 2,005 | 126 | Almost all ObjC |
| **`BackBoardHIDTouchEventProcessor`** *(new)* | — | 3,265 | 37 | Split out of `backboardd` |
| **`PointerUIServices`** | 599 | 610 | **0** | Barely changed! |
| **`PointerUISystemServices`** | 112 | 172 | **0** | Barely changed! |
| **`pointeruid`** | 376 KB (on disk) | ~35 ObjC classes | **0** | Tiny, 100% ObjC (`specs/LIFTS/daemon_diff_pointeruid.md`) |
| **`backboardd`** | 1.2 MB (on disk) | 800 KB | **0** | Clean `BKDisplay*`/`BKKeyboard*`/`BKTVOut*` (`specs/LIFTS/daemon_diff_backboardd.md`) |
| **`MediaExperience`** | 1,735 (26 cls) | 5,511 (107 cls) | **0** | 100% ObjC (loaded by thin 145 KB `audiomxd`) |
| **`AudioSession`** | 594 | 1,333 | **0** | 100% ObjC |
| **`AudioSessionServer`** | 290 | 450 | **0** | 100% ObjC |
| **`UIKitServices`** | 1,661 | 2,315 | **0** | 100% ObjC |
| **`BaseBoard`** | 4,203 | 5,083 | **0** | 100% ObjC |
| **`AVKit`** | 12,341 | 21,668 | 3,265 | Swift additions in newer controls |
| **`UIKitCore`** | 194,664 | 264,616 | **36,640** | Largest Swift jump; must scope strictly to windowing/menu/kbd/screen classes |

### New Helper Frameworks Linked Directly by `SpringBoard` 27.3.1
Only **5** new frameworks are directly linked by `SpringBoard` 27.3.1 (and all are surprisingly compact):

| Framework | ObjC lines | Swift lines | Role |
|---|---:|---:|---|
| `SpringBoardDisplay` | 365 | 1,140 | `SBDDisplayProfileManager`, `SBDDisplayModeSettingsService`, `SBDDisplayScaleMapping`, `ManagedDisplaysController`, `ExtendedDisplaysController`, `MirroredDisplaysController`, `DisplayStateSceneExtension` |
| `SpringBoardDisplayServices` | 67 | 33 | `DisplayResizableSceneExtension`, `ContinuityDragAndDropSceneSpecification` |
| `SystemUIWindowingKit` | 253 | 333 | **Traffic-light window controls:** `SWKWindowControlsViewController`, `WindowControlView`, `WindowControlsView`, `WindowControlsContextMenuAccessoryView` |
| `SystemUIDisplayUtilities` | 479 | 35 | Display geometry/math utilities |
| `ShellSceneKit` | 1,375 | 3,839 | Shared shell scene infrastructure |

*(Other new 27.3.1 frameworks seen in the cache — `TrackpadAndMouseSupport` 100/54, `SceneHosting` 638/625, `CoreMaterial3D` 506/1,253, `ProDisplayLibrary` 257/5,788, `EXDisplayPipe` 1/0, `CoreAudioOrchestration` 1,141/6,050 — are NOT directly linked by `SpringBoard` itself; check dynamically where needed.)*

---

## 2. How Apple Replaced Stage Manager (`16.0` → `27.3.1`)

### Removed from `SpringBoard` (replaced outright)
- **Chamois data/layout engine (6 removed):** `SBChamoisOverlappingController`, `SBChamoisOverlappingModel`, `SBMutableChamoisOverlappingModel`, `SBSwitcherChamoisLayoutAttributes`, `SBSwitcherChamoisSettings`, `SBChamoisDisplayPrototypeController`
- **Legacy Continuous Expose modifiers (11 removed):** `SBAppExposeContinuousExposeSwitcherModifier`, `SBContinuousExposeChangeSizingModifier`, `SBContinuousExposeCrossblurModifier`, `SBContinuousExposeWindowDragModifierEvent`, `SBContinuousExposeWindowDragSwitcherModifier`, `SBInlineAppExposeContinuousExposeSwitcherModifier`, `SBPeekHomeScreenContinuousExposeSwitcherModifier`, `SBRevealContinuousExposeStripOverflowGestureWorkspaceTransaction`, `SBRevealContinuousExposeStripsGestureWorkspaceTransaction`, etc.
- **Legacy External/Extended Display classes (10 removed):** `SBSystemShellExtendedDisplayControllerPolicy(+Factory)`, `SBSystemShellExtendedDisplayResolver(+Factory)`, `SBSystemShellExternalDisplaySceneManager`, `SBExternalDisplayApplicationSceneEntity`, `SBExternalDisplayArrangementItem`, `SBExternalDisplayCoverSheetBacklightBlankingWindow`, `SBExternalDisplayEducationObserver`, `SBExternalDisplayRuntimeAvailabilitySettings`

### Added in `SpringBoard` 27.3.1 (the real architecture we will port)
1. **Flexible Windowing Engine (`SBFlexibleWindowing*`, 13 classes — 100% ObjC):**
   - `SBFlexibleWindowingAutoLayoutController` (**only 17 methods!** — snapping, clustering, occlusion, occupied area, owned rect edges, groupings, expose frames, compacted frames)
   - `SBFlexibleWindowingAutoLayoutItem` / `SBMutableFlexibleWindowingAutoLayoutItem`
   - `SBFlexibleWindowingAutoLayoutSpace` / `SBMutableFlexibleWindowingAutoLayoutSpace`
   - `SBFlexibleWindowingAutoLayoutGroup`
   - `SBFlexibleWindowingWindowDragSwitcherModifier`
   - `SBFlexibleWindowingItemResizeGestureSwitcherModifier`
   - `SBFlexibleWindowingHomeGestureSwitcherModifier`
   - `SBFlexibleWindowingArcSwipeSwitcherModifier`
   - `SBFlexibleWindowingExposeToHomePeekWindowingModifier`
   - `SBFlexibleWindowingToAppExposeWindowingModifier`
   - `SBSwitcherFlexibleWindowingSnapPaddingSettings`
2. **Unified Windowing Modifiers (`SB*WindowingModifier`, 41 non-Butterfly classes — 100% ObjC):**
   - `SBRootWindowingModifier`, `SBDefaultWindowingModifier`, `SBStripLayoutWindowingModifier`, `SBStripModelWindowingModifier`, `SBWindowingStrip`, `SBAppExposeWindowingModifier`, `SBAppExposeToAppWindowingModifier`, `SBAppExposeToHomeWindowingModifier`, `SBExposeWindowingModifier`, `SBHomePeekWindowingModifier`, `SBDockToStageZoomWindowingModifier`, `SBPinAppLayoutWindowingModifier`, `SBPinDesktopSpaceDisplayItemsWindowingModifier`, `SBRestoreDesktopSpaceWindowingModifier`, `SBSceneResizeForReservedStripWindowingModifier`, `SBSplitResizeWindowingModifier`, `SBWindowingLayoutFormatAdapter` (8 methods), `SBSwitcherWindowingConfiguration`, `SBSwitcherWindowingSettings`, `SBWindowingItemViewModel(+Modifier)`, etc.
   - *(Note: 47 `SBButterfly*` classes are foldable-device modifiers — out of scope for iPad Pro M2.)*
3. **Menu Bar (`SBMenuBar*`, 25 classes — 100% ObjC):**
   - `SBMenuBarManager` (172 methods), `SBMenuBarViewController`, `SBMenuBarWindow`, `SBMenuBarMainMenuView`, `SBMenuBarActivationView`, `SBMenuBarAppNameProvider`, `SBMenuBarHelpMenuProvider`, `SBMenuBarHelpSearchField`, `SBMenuBarBackgroundVariableBlurView`, `SBMenuBarBackgroundGradientView`, `SBMenuBarSettings`, `SBMenuBarSystemService`, `SBStatusBarMenuBarView`, etc.
   - `UIKitCore` counterpart: 48 `*MainMenu*` classes (`UIMainMenuSystem`, `_UIMainMenu`, `_UIMainMenuAction`, `_UIMainMenuCommand`, `_UIMainMenuBaseMenuRequest*`, `_UIMainMenuCommandInvocation*`).
4. **Traffic-Light Window Controls:**
   - `SpringBoard`: `SBWindowControlsWrapperView` (4 methods)
   - `SystemUIWindowingKit`: `SWKWindowControlsViewController`, `WindowControlView`, `WindowControlsView`, `WindowControlsContextMenuAccessoryView` (compact Swift/ObjC — **586 total dump lines!** — cleanly reimplementable in ObjC using `CALayer`/`CAStateController`/`UIContextMenuInteraction`).
   - `UIKitCore`: `UISceneWindowingBehaviors`, `UISceneWindowingControlStyle`, `_UISceneWindowingControl{Extension,HostComponent,ClientComponent,ClientSettings}`.
5. **Extended Display Controller & Services (replaces `SBSystemShell*`):**
   - `SBExtendedDisplayController` (19 methods) + `SpringBoardDisplay` (`SBDDisplayProfileManager`, `SBDDisplayModeSettingsService`, `SBDDisplayScaleMapping`, `ManagedDisplaysController`, `ExtendedDisplaysController`, `MirroredDisplaysController`, `DisplayStateSceneExtension`)
   - `SBExternalDisplayService` (21 methods) + `SBExternalDisplayServiceConnectionListenerFactory`, `SBExternalDisplayServiceParticipantSceneExtension/ClientComponent`
   - `SBExternalDisplayEducationSession` + `SBExternalDisplayEducationPillViewController`
   - `SBExternalDisplayLayoutPublisherFactory`, `SBExternalDisplaySceneSnapshotRequestStrategy`
6. **Keyboard Focus Pipeline (48 classes — 100% ObjC):**
   - Complete replacement of 16.0's ad-hoc focus lock logic: `SBKeyboardFocusResolutionPipeline`, `SBKeyboardFocusPolicyEnforcerPipeline`, `SBKeyboardFocusCoordinator`, `SBKeyboardFocusCoalition`, `SBEmbeddedChamoisKeyboardFocusCoalition`, `SBExclusiveMultiDisplayCoalition`, `SBFocusRedirectResolutionStage`, `SBKeyboardArbiterResolutionStage`, `SBSpringBoardFocusLockResolutionStage`, `SBSpringBoardOutboundFocusResolutionStage`, `SBSystemUISceneResolutionStage`.
7. **Pointer & Resize:**
   - `SBEdgeResizeSystemPointerInteractionHelper`, `SBMousePointerHostingViewController`, `SBPointerLockStatusHostComponent/SceneExtension`, `SBLiveWindowResizeGestureWorkspaceTransaction`, `SBSceneResizeFluidGestureWorkspaceTransaction`, `SBSceneResizeFinishedActionExtension/HostComponent`.
8. **Daemons (`backboardd`, `pointeruid`, `audiomxd`/`MediaExperience`):**
   - **`backboardd`:** `BKDisplayCloneMirroringManager`, `BKDisplayCloneMirrorRequestCache`, `BKDisplayCloneMirrorRequestClient`, `BKDisplayCloneRecord`, `BKDisplayController`, `BKDisplayServiceServer`, `BKTVOutController`, `BKKeyboardHIDEventProcessor`, `BKMainDisplayObserver`, `BKOrientationManager` + `BackBoardHIDTouchEventProcessor.framework` (3,265 ObjC lines).
   - **`pointeruid`:** ~35 ObjC classes (same core design as 16.0, adding `PUIDPointerShapeMorphingView`, `PUIDPointerShapeFilterBackgroundView`, `PUIDPointerAccessoryContainerView`, `PUIDTouchHistory`, `PUIDPointerRecenteringContext`).
   - **`audiomxd` + `MediaExperience`:** Thin 145 KB `audiomxd` host loading `MediaExperience.framework` (100% ObjC, 107 classes: `VAConnectedPortsInfoCache`, `VAPortCacheEntry`, `MXUserPreferredInputRouteCache`, `MXVolumeClientRouteConfiguration`, `DisplayModeRefreshRateObserver`, `NSDictionary(PickableRoute)`).

---

## 3. Key FeatureFlags Added by `27.3.1`

- **`SpringBoard.plist` (26 → 89 keys):** `FlexibleWindowing`, `ChamoisPerDisplayWindowSizing`, `ChamoisWindowDragInteraction`, `ControlCenterInChamoisExtended`, `CrossDisplayCameraSnapshotting`, `DisplayHandoffEnabled`, `HiddenWindowsPill`, `OpenApplicationWindowsContextMenu`, `RecentDocumentsContextMenu`, `PerDisplayPowerStates`, `SpeakeasyStatusBarWindowRotation` (all `FeatureComplete` / `Enabled`).
- **`UIKit.plist` (45 → 111 keys):** `enhanced_main_menu`, `scene_menu_hoist_title_menu`, `full_screen_keyboard`, `keyboard_frontboard_scenes`, `systemshell_applies_top_level_scene_regions`, `redesigned_text_cursor` (`almond_new_window_sizing`, `new_splitviewcontroller`, `catalyst_pointer_interaction`, `keyboard_camera` removed).
- **`MediaExperience.plist` (50 keys):** `MoveMXRoutingToAudiomxdOnMac`, `SystemRemoteDisplay`, `DisplaySynchronizationOnMac`, `QuiesceableWiredConnection`, `InterruptOnRouteDisconnect`, `SessionSceneSupport`, `RoutingContextCallbacks`, `TopologyHealing`, `BulkCopyOfRouteDescriptor`, `CachingPortProperties`.
- **`AudioSession.plist` (7 keys):** `MultiRouteExpansion`, `ClientSideCachingEnabled`, `SampleRateCachingEnabled`, `OffloadActivationOffACQ`, `WorkloopOptimization`.

---

## 4. Real Hard Walls on iPadOS 16.0 (`20A8372`) & Exact Strategy

| Wall | Reality on 16.0 | Clean Strategy (No Band-Aids) |
|---|---|---|
| **Kernel / `IOMobileFramebuffer` / `AppleCLCD2`** | Fixed signed 16.0 kernel | Map `SBDDisplayScaleMapping` / `BKDisplayController` onto existing 16.0 IOMFB/CADisplay APIs. |
| **`QuartzCore` / Liquid Glass GPU shaders** | 16.0 lacks `CoreMaterial3D` shaders; `QuartzCore` itself is still 100% ObjC | Keep 16.0 `CABackdropLayer`/`MTMaterialView` rendering behind clean `SBMenuBarBackground*` / `SWK*` view interfaces. |
| **Small Swift Helper Frameworks** (`SystemUIWindowingKit`, `SpringBoardDisplay`, `ShellSceneKit`, etc.) | 16.0 ships Swift 5.7 runtime (cannot load Swift 6.x DSC slices) | Clean 1:1 ObjC reimplementation directly from `27.3.1` disassembly (sizes are tiny: 333–1,140 Swift lines!). |
| **`UIKitCore` 36k Swift lines** | Cannot load 27.3.1 `UIKitCore` Swift metadata into 16.0 apps | Port **only** the ObjC contracts apps actually need (`UIScreen`, keyboard, live resize, `UIMainMenuSystem`, `UISceneWindowingBehaviors`/`ControlStyle`, pointer). |
| **Non-DSC 16.0 Binaries (`backboardd`, `pointeruid`, `mediaserverd`)** | All present locally on disk (`16.0` has `mediaserverd` instead of `audiomxd`) | Exact class-dump diffs committed (`daemon_diff_backboardd.md`, `daemon_diff_pointeruid.md`); `BP27BBD.m`, `BP27PTR.m`, `BP27AUD.c` verified against real `16.0` selectors/ivars. |
| **Tooling: `tools/a2c` for `27.3.1`** | `27.3.1` uses `NewFormatTLVs` + Slide v5 | Upgrade `a2c` for `27.3.1` DSC layout and chained fixups (or use `ipsw dsc disass` as backend driver) so large ObjC bodies can be faithfully lifted & `tracecmp`-verified. |

---

## 5. Recommended Slice Order (Zero Workarounds, Device-Verified per Slice)

1. **Slice 0 (Now — Scaffold & Multi-Package Sileo CI):** Fix `.github/scripts/aptrepo.py` + `publish-apt-repo.sh` so `Backport162` and `Backport27` coexist cleanly on the same Sileo repo; add `.github/workflows/build-backport27.yml`, `Backport27/` layout (`Guard/BPGuard.c`, `Diag/`, `Compat/`, `tools/lint_dealloc.sh` covering `.cxx_destruct` + arbitrary IMP names), `control` (`Conflicts: com.infernowolf19.backport162, ...`).
2. **Slice 1 (Daemons: `BBD` + `PTR` + `AUD`):** Decode `16.0 ↔ 27.3.1` diffs for `backboardd` (display/clone/pointer pin & exit/HID), `pointeruid`, and `audiomxd`/`MediaExperience` (external display audio routing!) once the user supplies the 16.0 daemon binaries.
3. **Slice 2 (`Display` & Focus Pipeline in `SpringBoard`):** `SBExtendedDisplayController`, `SBDDisplayProfileManager`/`ScaleMapping`/`DisplayModeSettingsService`, `SBExternalDisplayService`, `SBKeyboardFocusResolutionPipeline` & coalitions, per-display status bar/dock/recording dot.
4. **Slice 3 (`UIKitClient` + `AVKitClient`):** 27.3.1 `UIScreen` bounds/lifecycle, live resize, keyboard visual mode/placement/framing/overlap (pure 27.3.1 — no `uik_hidefix`/`uik_k4acc`), `UISceneWindowingBehaviors`/`ControlStyle`, `UIMainMenuSystem` IPC client, `AVKit` routing.
5. **Slice 4 (`WindowManager` Core):** `SBFlexibleWindowingAutoLayoutController` + `Item`/`Space`/`Group`, `SBWindowingLayoutFormatAdapter`, `SBWindowingStrip`, `SBRootWindowingModifier` + `SBFlexibleWindowing*` modifiers (replacing Stage Manager + adding Windowed Apps Mode wholesale — no `p1_attrguard`/`p1_restoresync`!).
6. **Slice 5 (`WindowControls`, Tiling, Menu Bar):** `SBWindowControlsWrapperView` + `SWKWindowControlsViewController` (traffic lights + context menu), edge/corner snapping (halves/thirds/quarters), `SBMenuBarManager` + `SBMenuBarViewController` + `SBMenuBarWindow` + Help search.
7. **Slice 6 (`SystemUI`, Overlays, PiP, In-Call, `Preferences`, `ControlCenter`):** Embedded-display overlays, remote alerts, per-display in-call, PiP, Settings > Multitasking & Gestures + Display Arrangement UI, Control Centre toggles, extracted `27.3.1` loctables.
