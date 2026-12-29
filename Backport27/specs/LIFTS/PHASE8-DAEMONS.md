# Phase 8 — Full Daemon Audit & Parity (`PTR`, `BBD`, `AUD` / `MediaExperience`)

## 1. `Backport27PTR` (`pointeruid`, `arm64e`, build `20A8372`)
Implemented in `Daemons/PTR/BP27PTR.m` (zero hardcoded addresses, kill switches `ptr`, `ptr_layerclass`, `ptr_hidden`, `ptr_scene`, `ptr_hover`):
- `PUIDPointerShapeView +layerClass` → `CALayer` (drops `CABackdropLayer`).
- `PUIDDisplayContext setSystemPointerRenderingController:` → `hiddenForPerformanceReasons` hides duplicate rendering root view when `systemPointerWindow` exists.
- `PUIDPointerController displayAttached:pointerRenderingScene:systemPointerScene:` → nil `systemPointerScene` portal suppression guard.
- `PUIDPointerController _movePointerToDisplay:` → clears stale non-system active hover regions and exit timers on display switch.
- **Shake-to-find (`_detectShakeToFindGesture` / `_performShakeToFindScalingAnimation`):** Audited against `2731/ptr_objc.txt` (not present as ObjC selectors in the stripped dump; likely moved to Swift/internal C helpers or newer pointer framework). Marked `OPEN / UNVERIFIED_IN_DUMP` rather than fabricating unverified hooks.

## 2. `Backport27BBD` (`backboardd`, `arm64e`, build `20A8372`)
Implemented in `Daemons/BBD/BP27BBD.m`:
- Per-destination clone mirroring request cache (`BP27CloneReq` modeling `BKDisplayCloneMirroringManager` / `RequestCache`, thread-safe via `gCloneMu`).
- `BKTVOutController` `updateClone` hook (`kVM_UpdateClone = 0x10004c930`, build-locked `20A8372`).
- MIG reply handling for `SetCloneMirroringModeForDestinationDisplay` / `RemoveCloneMirroringModeForDestinationDisplay` (modes `0..3`).
- External display hardware test required for live verification.

## 3. `Backport27AUD` (`mediaserverd`, `arm64e`, build `20A8372`)
Implemented in `Daemons/AUD/BP27AUD.c`:
- `QuiesceableWiredConnection` bridge replacing `16.0`'s single non-wireless route slot (`_vaemCopyPickableQuiesceableWiredPortsList` / `overridePortsList`).
- **`MediaExperience` class count delta (`160/mx_objc.txt` vs `2731/mx_objc.txt`):** `26` → `107` (**+81 new classes**). Core new clusters include:
  - Routing / endpoints: `MXAdditiveRoutingManager`, `MXAggregateEndpointCallback`, `MXAirPlayPredictedRoutesRegistry`, `MXAirPlayPredictedRouting`, `MXCustomEndpointCache`, `MXCustomRoutingController`, `MXCustomRoutingSession`, `MXCustomRoutingSessionController`, `MXEndpointDescriptorCache`, `MXResolvedEndpoint`, `MXRoutingContext*`, `MXRoutingPrewarming*`.
  - Session / policy / security: `MXCoreSessionIndependentAudioResource`, `MXCoreSessionIndependentInputAudioResource`, `MXCoreSessionSecure`, `MXExternalSecureInputPort`, `MXMediaEndowmentManager`, `MDENetworkPolicyAssertion`, `MDENetworkPolicyEngine`.
  - Diagnostics / platform: `MXBiomeStreams`, `MXRoutingContextReporting*`, `MXPendingVolumeOperationLog`, `MXSMVolumeSnapshot`, `MXNowPlayingAppManager`, `MXMusicVADPlaybackTracker`, `MXAppExtension*`, `MXAppProtectionManager`, `MXOSEligibilityHelper`, `MXExclaves`.
- **Honest status:** `BP27AUD.c` covers the external-display `QuiesceableWiredConnection` routing hook cleanly; full lifting of the 81 new `MediaExperience` classes (`MXRoutingContext*`, AirPlay prediction, Exclaves, Biome) is out of scope for `16.0` wired-display audio and marked `PARTIAL` pending external-display audio testing.
