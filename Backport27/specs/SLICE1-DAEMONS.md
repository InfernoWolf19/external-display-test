# Slice 1 Spec — Daemons (`backboardd`, `pointeruid`, `mediaserverd`/`MediaExperience`)

**Source:** iPadOS 27.3.1 (`24C101`, `iPad14,3`) vs iPadOS 16.0 (`20A8372`, `iPad14,3`).
**Inputs verified locally:**
- `backboardd`: `libexec/backboardd` (16.0, 1.21 MB) vs `bins2731/usr/libexec/backboardd` (27.3.1, 800 KB) + `BackBoardHIDTouchEventProcessor.framework` (27.3.1 DSC).
- `pointeruid`: `bins160/.../PointerUIServices.framework/Support/pointeruid` (16.0, 376 KB) vs `bins2731/.../PointerUIServices.framework/Support/pointeruid` (27.3.1).
- `audio`: `sbin/mediaserverd` (16.0, 203 KB) vs `bins2731/usr/libexec/audiomxd` (27.3.1, 145 KB) + `MediaExperience.framework` (16.0 DSC vs 27.3.1 DSC).

---

## 1. `Backport27PTR` (`pointeruid`)

`pointeruid` 27.3.1 links **zero new dylibs** (`+0 -0`) and adds only **2 classes** (`PUIDPointerShapeFilterBackgroundView`, `PUIDPointerView`) over 16.0 (37 → 39 classes).

### Faithful 27.3.1 behavioral deltas
1. **Plain `CALayer` on `PUIDPointerShapeView`** (drops `+layerClass` returning `CABackdropLayer` in 16.0) — prevents backdrop blur artifacts when hiding/moving across displays.
2. **`hiddenForPerformanceReasons` on `PUIDPointerRenderingRootViewController`**: when `systemPointerScene != nil`, hide the rendering root view so the pointer renders exclusively through the system pointer window's portal view.
3. **Nil `systemPointerScene` guard**: skip system pointer window creation and system client portal source collection when `systemPointerScene == nil`.
4. **Hover region ownership & display-change cleanup**:
   - New XPC/controller API `setOverridesHoverRegions:display:` tracking `_hoverRegionOverridingClientsByDisplay`.
   - Clear non-overriding stale client hover regions across display transitions so resize arrows / hover shapes don't stick.
5. **Visibility, orientation, and gesture autohide**:
   - `pointerOrientationDidChange:duration:` + `_isHiddenForOrientationChange` + `_orientationChangeTimer`.
   - `_activeGestureMask`, `_isHiddenForActiveGesture`, `_shouldHideWhileGesturingForEventSource:`, `_autohideDurationForEventSource:isFocusedOnItem:settings:`.
   - `hidePointerAnimated:`, `pointerVisibilityDidChange:`, `_hiddenForPerformanceReasons`, `_pointerIsVisible`.
6. **Clipping, feathering & maskPath**:
   - `setClippingRegion:cornerRadius:` / `removeClippingRegion` on `PUIDPointerRenderingRootViewController`.
   - `feather` / `presentationFeather` / `maskPath` on `PUIDPointerShapeView`.
   - *(Optional/deferred)* Shake-to-find (`_detectShakeToFindGesture`, `_performShakeToFindScalingAnimation`).

---

## 2. `Backport27BBD` (`backboardd`)

27.3.1 moved `BKMousePointer*`, `BKHIDDirectTouch*`, `BKDigitizer*`, `BKTouch*`, and `BKDisplayAnnotation*` out of `backboardd` into `BackBoardHIDTouchEventProcessor.framework` (a pure packaging split — on 16.0 all of them live in `/usr/libexec/backboardd`).

### Faithful 27.3.1 behavioral deltas
1. **Clone mirroring (`BKDisplayCloneMirroringManager`)**:
   - Replaces ad-hoc single-client fields in `BKTVOutController` with request cache (`BKDisplayCloneMirrorRequestCache`), client records (`BKDisplayCloneMirrorRequestClient`), clone records (`BKDisplayCloneRecord`), and death watchers.
2. **Display service (`BKDisplayServiceServer`)**:
   - Adds `setScreenBlankNotificationSuppressedDisplayUUIDs:` (system-shell gated).
3. **Pointer routing & multi-display arrangement (`BKMousePointerController` + `BKMousePointerRegionArrangement`)**:
   - Posts exit events to global routes when the pointer leaves a display.
   - Adds `setDesignatedMainDisplayUUID:`, `setEventsDisabled:pid:`, `setSuppressAllEvents:`.
   - Adds `coalitionIdentifier`, `normalizedGlobalPosition:`, and `denormalizedAbsoluteGlobalPosition:`.
   - Passes `auditToken:` instead of raw `process:` on `setGlobalPointerPosition:*`.
   - Adds `mainDisplayCornerRadius` and `displayOrientationController` / `displayRenderSpace` hooks.
4. **Direct touch & external-display orientation (`BKHIDDirectTouchEventProcessor`)**:
   - Adds `chamoisDisplayUUID`, `_isPossibleChamoisTouchscreen:`, `setInterfaceOrientation:forDisplayUUID:`, and per-display touch lifecycle observers.

---

## 3. `Backport27AUD` (`mediaserverd` + `MediaExperience`)

On 27.3.1, Apple moved `MediaExperience` into `audiomxd` (16.0 hosts `MediaExperience` inside `mediaserverd`). `MediaExperience` grew from **26 → 107 classes** (+81).

### Key 27.3.1 external-display / wired audio routing changes
1. **Quiesceable Wired Connection** (replaces 16.0's single-slot non-wireless route displacement!):
   - Gated by `_MX_FeatureFlags_IsQuiesceableWiredConnectionEnabled` (and `_MX_FeatureFlags_IsSystemInputPickerEnabled`).
   - Core functions:
     - `_vaeIsQuiesceableWiredPort`
     - `_vaemCopyPickableQuiesceableWiredPortsList`
     - `_cmsmCopyPickableQuiesceableWiredPortsForRouteConfiguration`
     - `_cmsmCopyQuiesceableWiredPortsForRouteConfiguration`
     - `_cmsmCopyActiveNonQuiesceablePortsForRouteConfigurationScopeAndDevice`
     - `_cmsmUnpickQuiesceableWiredPortsRoutes`
   - Preferences & session API:
     - `-[MXSessionManager quiesceableWiredPortsAutoRouteOnConnectPreference]` / `getQuiesceableWiredPortAutoRouteOnConnectPreference:` / `setQuiesceableWiredPortPreference:autoRouteOnConnect:`
     - `-[MXCoreSession overridePortsList]` / `_CMSMUtility_CreateOverridePortsList`
   - **Result:** Wired external display / USB-C / headphone routes are modeled as *quiesceable wired ports* that stay pickable alongside the built-in speaker instead of forcibly displacing it — no `CannotOverride` policy-table hack needed once ported faithfully.
2. **System Remote Display routing context**:
   - Gated by `_MX_FeatureFlags_IsSystemRemoteDisplayContextEnabled`.
   - `FigRoutingContextFactory` / `FigRemoteRoutingContextFactory` / `FigResilientRemoteRoutingContextFactory`: `-copySystemRemoteDisplayContextWithAllocator:options:context:` and `-copySystemAudioInputContextWithAllocator:options:context:`.
   - `_FigRoutingManagerContextUtilities_IsContextSystemRemoteDisplay`, `_FigRoutingManagerContextUtilities_CopySystemRemoteDisplayContextUUID`, `_FigRoutingManagerHandleDescriptionChangedForRemoteDisplay`.
3. **Volume & topology modernization**:
   - `MXVolumeClientManager` / `MXVolumeClientRouteConfiguration` (`supportsVolumeControl`).
   - `MXSystemController +preferHeadphonesOverCarsAndSpeakersEnabled`.
   - `VAConnectedPortsInfoCache` / `VAPortCacheEntry` (port caching + topology healing).

---

## Implementation Order for Slice 1
1. **`Backport27PTR`** (smallest & cleanest — 0 new dylibs, 2 new classes, exact 16.0 ↔ 27.3.1 parity verifiable immediately).
2. **`Backport27AUD`** (decode `_vaeIsQuiesceableWiredPort` + `_vaemCopyPickableQuiesceableWiredPortsList` + `_cmsmUnpickQuiesceableWiredPortsRoutes` + `overridePortsList` in full, then port cleanly into `mediaserverd` `MediaExperience`).
3. **`Backport27BBD`** (port `BKDisplayCloneMirroringManager`, `BKDisplayServiceServer`, and `BKMousePointerController` multi-display exit/arrangement/coalition fixes cleanly onto `20A8372` `backboardd`).
