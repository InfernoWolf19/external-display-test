# ObjC diff: pointeruid

```diff
@@ Classes: +2 added, -0 removed, ~16 changed @@
+ PUIDPointerShapeFilterBackgroundView : UIView  (5 methods)
+ PUIDPointerView : PUIDPointerShapeBackdropView  (0 methods)
 PUIDAppDelegate
+   @property -debugDescription [?,C,R,T@"NSString"]
+   @property -window [&,?,N,T@"UIWindow"]
-   -_setEventFetchThreadPriorityWhenPossible
-   @property -debugDescription [C,R,T@"NSString"]
-   @property -window [&,N,T@"UIWindow"]
 PUIDApplication
+   +_configureEventFetchingWorkloop:
 PUIDDisplayContext
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 PUIDDisplayContextFactoryImpl
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 PUIDMutablePointerState
+   -setShakeToFindPointerSizeMultiplier:
+   @property -shakeToFindPointerSizeMultiplier [D,N,Td]
 PUIDPointerController
+   -_autohideDurationForEventSource:isFocusedOnItem:settings:
+   -_cancelActiveGestureResetTimer
+   -_cancelOrientationChangeTimer
+   -_detectShakeToFindGesture
+   -_eventSourceWantsDecelerationOrRecentering:
+   -_getShakeToFindPointerSizeMultiplierAtTime:
+   -_hidePointerForReason:withOptions:
+   -_performShakeToFindWithPointerParentEvent:previousEvent:
+   -_pointerPositionFromPointerEvent:
+   -_removeOverridingHoverRegionClient:forDisplay:
+   -_requestPointerUpdate
+   -_restartActiveGestureResetTimer
+   -_restartOrientationChangeTimerWithDuration:
+   -_shouldHideWhileGesturingForEventSource:
+   -_transformForLayer:inContext:queue:completion:
+   -_underlappingContentAllowedForPointerAttributes:
+   -_updateActiveGestureMask:
+   -overridingHoverRegionClientsForDisplayContext:
+   -pointerOrientationDidChange:duration:
+   -pointerVisibilityDidChange:
+   -xpcClientContextController:didSetOverridesHoverRegions:display:forClient:
+   <PUIDPointerRenderingRootViewControllerDelegate>
+   @property -debugDescription [?,C,R,T@"NSString"]
-   -_underlappingContentAllowedInHitTestClientContext:
-   @property -debugDescription [C,R,T@"NSString"]
 PUIDPointerEventStreamController
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 PUIDPointerRenderingRootViewController
+   -_debugVisualizationForView:
+   -_debugVisualizationUpdate:
+   -_relativePositionAnimationParametersUsingSystemPointerPositionSettings:outXDamping:outXResponse:outYDamping:outYResponse:
+   -_updatePointerShapePosition:onAxis:isModel:
+   -delegate
+   -hidePointerAnimated:
+   -initWithDisplay:hiddenForPerformanceReasons:
+   -pointerIsVisible
+   -pointerShapeViewInterfaceOrientationDidChange:duration:
+   -pointerShapeViewVisibilityDidChange:
+   -removeClippingRegion
+   -setClippingRegion:cornerRadius:
+   -setDelegate:
+   -viewWillTransitionToSize:withTransitionCoordinator:
+   @property -debugDescription [?,C,R,T@"NSString"]
+   @property -delegate [N,T@"<PUIDPointerRenderingRootViewControllerDelegate>",V_delegate,W]
+   @property -pointerIsVisible [N,R,TB,V_pointerIsVisible]
-   -_relativePositionAnimationParametersUsingSystemPointerPositionSettings:forTextContent:outXDamping:outXResponse:outYDamping:outYResponse:
-   -hidePointer
-   -initWithDisplay:
-   @property -debugDescription [C,R,T@"NSString"]
 PUIDPointerSettings
+   -delayBeforeUnhidingAfterGesturing
+   -hiddenToVisibleTeleportingAnimationSettings
+   -pointerPositionProjectionScaleFactor
+   -setDelayBeforeUnhidingAfterGesturing:
+   -setHiddenToVisibleTeleportingAnimationSettings:
+   -setPointerPositionProjectionScaleFactor:
+   -setShakeToFindContractionAnimationSettings:
+   -setShakeToFindDecayInterval:
+   -setShakeToFindExpansionAnimationSettings:
+   -setShakeToFindGestureInterval:
+   -setShakeToFindMaxScaleUpFactor:
+   -setShakeToFindScaleFactor:
+   -setShakeToFindScaleUpdateInterval:
+   -setShakeToFindSlopeVarianceThreshold:
+   -setShakeToFindWiggleCount:
+   -setShouldAutohideAfterHitTestContextLoss:
+   -setShouldHideWhileGesturing:
+   -setSupportsTeleporting:
+   -setUseLowLatencyCATransactions:
+   -setVisibleToHiddenTeleportingAnimationSettings:
+   -shakeToFindContractionAnimationSettings
+   -shakeToFindDecayInterval
+   -shakeToFindExpansionAnimationSettings
+   -shakeToFindGestureInterval
+   -shakeToFindMaxScaleUpFactor
+   -shakeToFindScaleFactor
+   -shakeToFindScaleUpdateInterval
+   -shakeToFindSlopeVarianceThreshold
+   -shakeToFindWiggleCount
+   -shouldAutohideAfterHitTestContextLoss
+   -shouldHideWhileGesturing
+   -supportsTeleporting
+   -useLowLatencyCATransactions
+   -visibleToHiddenTeleportingAnimationSettings
+   @property -delayBeforeUnhidingAfterGesturing [N,Td,V_delayBeforeUnhidingAfterGesturing]
+   @property -hiddenToVisibleTeleportingAnimationSettings [&,N,T@"SBFFluidBehaviorSettings",V_hiddenToVisibleTeleportingAnimationSettings]
+   @property -pointerPositionProjectionScaleFactor [N,Td,V_pointerPositionProjectionScaleFactor]
+   @property -shakeToFindContractionAnimationSettings [&,N,T@"SBFFluidBehaviorSettings",V_shakeToFindContractionAnimationSettings]
+   @property -shakeToFindDecayInterval [N,Td,V_shakeToFindDecayInterval]
+   @property -shakeToFindExpansionAnimationSettings [&,N,T@"SBFFluidBehaviorSettings",V_shakeToFindExpansionAnimationSettings]
+   @property -shakeToFindGestureInterval [N,Td,V_shakeToFindGestureInterval]
+   @property -shakeToFindMaxScaleUpFactor [N,Td,V_shakeToFindMaxScaleUpFactor]
+   @property -shakeToFindScaleFactor [N,Td,V_shakeToFindScaleFactor]
+   @property -shakeToFindScaleUpdateInterval [N,Td,V_shakeToFindScaleUpdateInterval]
+   @property -shakeToFindSlopeVarianceThreshold [N,Td,V_shakeToFindSlopeVarianceThreshold]
+   @property -shakeToFindWiggleCount [N,TQ,V_shakeToFindWiggleCount]
+   @property -shouldAutohideAfterHitTestContextLoss [N,TB,V_shouldAutohideAfterHitTestContextLoss]
+   @property -shouldHideWhileGesturing [N,TB,V_shouldHideWhileGesturing]
+   @property -supportsTeleporting [N,TB,V_supportsTeleporting]
+   @property -useLowLatencyCATransactions [N,TB,V_useLowLatencyCATransactions]
+   @property -visibleToHiddenTeleportingAnimationSettings [&,N,T@"SBFFluidBehaviorSettings",V_visibleToHiddenTeleportingAnimationSettings]
 PUIDPointerShapeView
+   -_didUpdateToOrientation:duration:rotationDirection:
+   -_performShakeToFindScalingAnimation
+   -_pointerSizeMultiplier
+   -_setupAndUnhidePointerViewForPointerShape:
+   -didMoveToSuperview
+   -feather
+   -isVisible
+   -maskPath
+   -presentationFeather
+   -setFeather:
+   -setMaskPath:
+   -setShakeToFindPointerSizeMultiplier:
+   -shakeToFindPointerSizeMultiplier
+   @property -debugDescription [?,C,R,T@"NSString"]
+   @property -feather [N,Td,V_feather]
+   @property -isVisible [N,R,TB,V_isVisible]
+   @property -maskPath [N,T^{CGPath=},V_maskPath]
+   @property -presentationFeather [N,R,Td]
+   @property -shakeToFindPointerSizeMultiplier [N,Td,V_shakeToFindPointerSizeMultiplier]
-   +layerClass
-   -traitCollectionDidChange:
-   @property -debugDescription [C,R,T@"NSString"]
 PUIDPointerState
+   -shakeToFindPointerSizeMultiplier
+   @property -shakeToFindPointerSizeMultiplier [N,R,Td,V_shakeToFindPointerSizeMultiplier]
 PUIDSecurePassthroughWindow
+   -canBecomeKeyWindow
-   -_canBecomeKeyWindow
 PUIDSystemPointerRootViewController
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 PUIDXPCClientController
+   -_clientInteractionState
+   -_pointerVisibilityState
+   -setOverridesHoverRegions:display:
+   -setPointerVisibilityState:
+   -set_clientInteractionState:
+   -set_pointerVisibilityState:
+   @property -_clientInteractionState [Tq,V__clientInteractionState]
+   @property -_pointerVisibilityState [Tq,V__pointerVisibilityState]
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 _PUIDSceneBag
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 _PUIDXPCClientControllerTarget
+   -setOverridesHoverRegions:display:

@@ Protocols: +2 added, -0 removed, ~5 changed @@
+ PUIDPointerRenderingRootViewControllerDelegate
+ PUIDPointerShapeMoprhingSupporting
 NSObject
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 PSPointerDefaultServiceClientToServerInterface
+   -setOverridesHoverRegions:display:
 PUIDDisplayContextDelegate
+   -overridingHoverRegionClientsForDisplayContext:
 PUIDPointerShapeViewDelegate
+   -pointerShapeViewInterfaceOrientationDidChange:duration:
+   -pointerShapeViewVisibilityDidChange:
 UIApplicationDelegate
+   @property -window [&,?,N,T@"UIWindow"]
-   @property -window [&,N,T@"UIWindow"]

@@ Categories: no changes @@
```
