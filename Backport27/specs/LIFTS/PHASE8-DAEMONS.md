# Phase 8 — Full Daemon Audit & Parity (`PTR`, `BBD`, `AUD` / `MediaExperience`)

## 1. `Backport27PTR` (`pointeruid`, `arm64e`, build `20A8372`)
Implemented in `Daemons/PTR/BP27PTR.m` (zero hardcoded addresses, kill switches `ptr`, `ptr_layerclass`, `ptr_hidden`, `ptr_scene`, `ptr_hover`, `ptr_shake`, `ptr_settings`):
- `PUIDPointerShapeView +layerClass` → `CALayer` (drops `CABackdropLayer`).
- `PUIDDisplayContext setSystemPointerRenderingController:` → `hiddenForPerformanceReasons` hides duplicate rendering root view when `systemPointerWindow` exists.
- `PUIDPointerController displayAttached:pointerRenderingScene:systemPointerScene:` → nil `systemPointerScene` portal suppression guard.
- `PUIDPointerController _movePointerToDisplay:` → clears stale non-system active hover regions and exit timers on display switch.
- `PUIDPointerController pointerEventStreamProvider:didReceivePointerEvent:` → exact `27.3.1` `shakeToFind` detector decoded from `0x100015cb0..0x100015d00` (`wiggleCount=8`, `gestureInterval=0.1`, `decayInterval=0.1`, `scaleFactor=0.5`, `maxScaleUpFactor=5.0`, `slopeVariance=0.2`, `updateInterval=1/120`), runtime `dlsym` for `IOHIDEventGetType`/`IOHIDEventGetFloatValue`.
- `PUIDPointerSettings setDefaultValues` → exact `27.3.1` defaults decoded from `0x100015500..0x100015770` (`tapToClickButtonDownTime=0.073`, `delayBeforeUnhidingOnTrackpadTouchDown=0.125`, `autohideDurationForSystemPointer/Focused=3.25`, `Mouse=8.0`, `customMorphInitialVelocityProgressMultiplier=20.0`, `pressedScale` `1.0/0.11`, `customShapeMorph` `1.0/0.24`).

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
