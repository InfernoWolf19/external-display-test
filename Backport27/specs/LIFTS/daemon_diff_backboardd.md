# ObjC diff: backboardd

```diff
@@ Classes: +29 added, -92 removed, ~49 changed @@
+ BKAccelerometerManager : NSObject  (10 methods)
+ BKDisplayCloneMirrorRequestCache : NSObject  (3 methods)
+ BKDisplayCloneMirrorRequestClient : NSObject  (3 methods)
+ BKDisplayCloneMirroringManager : NSObject  (23 methods)
+ BKDisplayCloneRecord : NSObject  (3 methods)
+ BKDisplayRenderOverlaySet : NSObject  (12 methods)
+ BKDisplayServiceServer : NSObject  (6 methods)
+ BKEventSenderPositionDictionary : NSObject  (2 methods)
+ BKFirstBootSimulatorGenerationToken : NSObject  (5 methods)
+ BKHIDEventClient : NSObject  (20 methods)
+ BKHIDEventGenericGestureDispatcherHack : NSObject  (8 methods)
+ BKHIDEventServerFarm : NSObject  (18 methods)
+ BKHIDHapticFeedbackController : NSObject  (7 methods)
+ BKHIDHapticFeedbackInterface : NSObject  (1 methods)
+ BKHIDNavigationSwipeEventProcessor : NSObject  (6 methods)
+ BKHIDTouchSensitiveButtonEventProcessor : NSObject  (4 methods)
+ BKHIDTouchSensitiveButtonScanningController : NSObject  (9 methods)
+ BKHIDUISensorControllerServer : NSObject  (13 methods)
+ BKHIDUISensorCoordinator : NSObject  (1 methods)
+ BKHIDUISensorGroup : NSObject  (3 methods)
+ BKProximityServerClientRecord : NSObject  (1 methods)
+ BKSecureRenderingClient : NSObject  (8 methods)
+ BKSecureRenderingServiceListener : NSObject  (4 methods)
+ BKSenderPositionKey : NSObject  (4 methods)
+ BKTimeout : NSObject  (3 methods)
+ _BKHIDKeyboardDevicePropertiesContainer : NSObject  (4 methods)
+ _BKSSecureDrawingMonitorLegacyReporter : NSObject  (1 methods)
+ _BKTouchSensitiveButtonEventRecord : NSObject  (2 methods)
+ _BKTouchSensitiveButtonKey : NSObject  (6 methods)
- BKAverageTimeIntervalEventStatistic
- BKCAContextDestination
- BKCADisplayMonitor
- BKCADisplayProviderImpl
- BKDigitizerEventSchedulerBase
- BKDigitizerEventSchedulerImmediate
- BKDigitizerEventSchedulerWithDisplayLink
- BKDigitizerEventSchedulerWithPostponementToNextVSync
- BKDigitizerTouchStreamAggregate
- BKDigitizerTouchStreamClient
- BKDirectTouchPerDisplayInfo
- BKDirectTouchState
- BKDisplayAnnotation
- BKDisplayAnnotationCanceledStyle
- BKDisplayAnnotationColorVariationStyle
- BKDisplayAnnotationContainedSubnodeRenderer
- BKDisplayAnnotationController
- BKDisplayAnnotationCrosshatchedBackgroundStyle
- BKDisplayAnnotationEllipseStyle
- BKDisplayAnnotationEmphasizedStyle
- BKDisplayAnnotationLocation
- BKDisplayAnnotationMinimalStyle
- BKDisplayAnnotationNullRenderer
- BKDisplayAnnotationPointerStyle
- BKDisplayAnnotationRectangleStyle
- BKDisplayAnnotationRenderer
- BKDisplayAnnotationShapeContent
- BKDisplayAnnotationStringContent
- BKDisplayAnnotationStyle
- BKDisplayAnnotationStyleSheet
- BKDisplayAnnotationTextBackgroundStyle
- BKDisplayAnnotationTextStyle
- BKDisplayLink
- BKEventStatistic
- BKEventStatisticsLoggingController
- BKHIDDirectTouchEventProcessor
- BKHIDEventPoster
- BKHIDMousePointerEventProcessor
- BKHIDPostableEvent
- BKHexadecimalIntegerEventStatistic
- BKIntegerEventStatistic
- BKMRUEventStatistics
- BKMouseDestination
- BKMouseEventAccumulator
- BKMousePointerAnalyticsReporter
- BKMousePointerAnimation
- BKMousePointerAnimationDriver
- BKMousePointerAnnotationController
- BKMousePointerButtonDownRepositionAssertion
- BKMousePointerCAAnimationDriver
- BKMousePointerController
- BKMousePointerControllerConfiguration
- BKMousePointerDeviceAvailabilityMonitor
- BKMousePointerDisplayRenderer
- BKMousePointerEventStatisticsLogger
- BKMousePointerRegion
- BKMousePointerRegionArrangement
- BKMousePointerScrollAnimationDriver
- BKMousePointerServiceServer
- BKMutableMousePointerRegionArrangement
- BKNamespaceNode
- BKTetherController
- BKTouchAnnotationController
- BKTouchContact
- BKTouchContactSet
- BKTouchDeliveryObservationManager
- BKTouchDeliveryPolicyServer
- BKTouchDeliveryStatisticsLoggingObserver
- BKTouchDestination
- BKTouchDestinationStatistic
- BKTouchDestinationStats
- BKTouchEventServer
- BKTouchPadInfo
- BKTouchPadManager
- BKUserEventTimer
- _BKCloneMirroringClient
- _BKEventUpdateGeneration
- _BKMouseDeviceEventState
- _BKMouseEventGlobalRoute
- _BKMousePointerDeviceAvailabilityMonitorObserverContext
- _BKMousePointerRegionLayoutDescriptor
- _BKMousePointerSenderProperties
- _BKMousePointerServerClientPerDisplay
- _BKMousePointerServerClientRecord
- _BKMouseSimpleDispatcher
- _BKMovingMedian
- _BKRuleResolutionTranscript
- _BKSceneHostClientRecord
- _BKTouchAuthenticationSlotRecord
- _BKUpdateEventClient
- _MockBKDisplayController
- _MockHitTestContext
 BKAccelerometerClientUIApp
+   -initWithPid:sendRight:queue:delegate:
-   -initWithPid:sendRight:queue:
 BKAccelerometerInterface
+   -orientationProvider:deviceOrientationMayHaveChanged:changeSource:isDeviceOrientationLocked:
+   <BKOrientationObserver>
+   @property -debugDescription [?,C,R,T@"NSString"]
-   -orientationManager:deviceOrientationMayHaveChanged:changeSource:isDeviceOrientationLocked:
-   <BKOrientationManagerObserver>
-   @property -debugDescription [C,R,T@"NSString"]
 BKAccessibility
+   +_applyExtendedHitTestInformationForCAScreenCoordinates:displayUUID:toPathAttributes:forEvent:secureName:excludeContextIDs:
+   +_applyExtendedHitTestInformationForCAScreenCoordinates:displayUUID:toPathAttributes:secureName:excludeContextIDs:
+   +_staging_applyExtendedHitTestInformationForCAScreenCoordinates:displayUUID:toPathAttributes:forEvent:secureName:excludeContextIDs:
 BKAlternateSystemApp
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKAlternateSystemAppServer
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKBootUIOverlayVendor
+   -_displaysForBootUI
+   -_overlayForDisplays:level:
 BKBootUIPresenter
+   -_queue_acquireActivityAssertionForReason:generation:continuation:
+   -_queue_appendDescriptionToStream:
+   -_queue_continueAddingOverlayForReason:generation:
+   -appendDescriptionToStream:
+   -debugDescription
+   -setSystemActivityAssertion:
+   -systemActivityAssertion
+   -unsustainOverlayForReason:
+   <BKSystemShellObserver>
+   <BSDescriptionStreaming>
+   @property -debugDescription [?,C,R,T@"NSString"]
+   @property -systemActivityAssertion [&,N,T@"SWSystemActivityAssertion",V_systemActivityAssertion]
-   @property -debugDescription [C,R,T@"NSString"]
 BKButtonHIDEventProcessor
+   -_lock_armLongPressTimerForRecord:senderID:page:usage:timeout:
+   -_lock_cancelLongPressTimerForRecord:
+   -_lock_ensureDeathWatcherForPID:
+   -_lock_recomputeEffectiveTimeouts
+   -_lock_removeDeathWatcherForPID:
+   -_longPressTimerFiredForSenderID:page:usage:record:
+   -didInitializeRegistryWithContext:
+   -removeLongPressTimeoutsForPID:
+   -setLongPressTimeouts:forPID:
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKDisplayBootUIRenderOverlay
+   -appendDescriptionToStream:
+   @property -debugDescription [?,C,R,T@"NSString"]
-   -descriptionBuilderWithMultilinePrefix:
-   @property -debugDescription [C,R,T@"NSString"]
 BKDisplayBrightnessController
+   -_initWithBrightnessSystem:systemShellSentinel:orientationManager:
+   -appendDescriptionToStream:
+   -description
+   -orientationProvider:userInterfaceOrientationMayHaveChanged:isDeviceOrientationLocked:
+   <BKOrientationObserver>
+   <BSDescriptionStreaming>
+   @property -debugDescription [?,C,R,T@"NSString"]
-   -_initWithBrightnessSystem:systemShellSentinel:
-   -backlightArchitectureVersion
-   @property -debugDescription [C,R,T@"NSString"]
 BKDisplayBrightnessUpdateTransaction
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKDisplayController
+   -allDisplaysAreBlanked
+   -convertContextLocation:inTargetID:toScreenLocationForDisplayUUID:
+   -convertReferenceLocation:toScreenLocationForDisplayUUID:
+   -convertScreenLocation:toReferenceLocationForDisplayUUID:
+   -convertScreenLocation:toTargetID:displayUUID:
+   -dealloc
+   -displayForUUID:
+   -geometryForDisplayUUID:
+   -getClientTaskNamePort:clientConnectionIdentifier:forTargetID:displayUUID:
+   -hitTestLayerInformationFromHitTestResults:
+   -hostTargetIDForEmbeddedTargetID:displayUUID:
+   -scaleForDisplay:
+   -sensorController:modeDidChange:
+   -targetIDAtScreenLocation:displayUUID:options:securityAnalysis:results:
+   -transformFromLayerId:contextID:displayUUID:
+   <BKDisplayRenderSpace>
+   <BKHIDUISensorModeChangeObserver>
+   @property -debugDescription [?,C,R,T@"NSString"]
+   @property -description [C,R,T@"NSString"]
+   @property -hash [R,TQ]
+   @property -superclass [R,T#]
-   -applySceneHostSettingsToHostingChain:
-   -contextIDAtCAScreenLocation:displayUUID:options:results:
-   -convertCAScreenLocation:toContextID:displayUUID:
-   -convertReferenceLocation:toCAScreenLocationForDisplayUUID:
-   -display:didBlank:
-   -hostContextIDForEmbeddedContextID:displayUUID:
-   -removeSceneHostSettingsForContextID:
-   -setSceneHostSettings:
-   -setSceneHostSettings:forContextID:
-   -taskPortForContextID:displayUUID:
 BKDisplayRenderOverlay
+   -appendDescriptionToStream:
+   -debugDescription
+   -isEmpty
+   -overlays
+   -setInterstitial:
+   <BKDisplayRenderOverlayPresentable>
+   <BSDescriptionStreaming>
+   @property -debugDescription [?,C,R,T@"NSString"]
+   @property -empty [GisEmpty,N,R,TB]
+   @property -overlays [N,R,T@"NSArray"]
-   -descriptionBuilderWithMultilinePrefix:
-   -descriptionWithMultilinePrefix:
-   -succinctDescriptionBuilder
-   <BSDescriptionProviding>
-   @property -debugDescription [C,R,T@"NSString"]
 BKDisplayRenderOverlayAppleLogo
+   +isSupportedOnMultipleDisplays
+   +targetDisplayUniqueIdForDisplay:
+   -appendDescriptionToStream:
-   -descriptionBuilderWithMultilinePrefix:
 BKDisplayRenderOverlayImage
+   -appendDescriptionToStream:
+   @property -debugDescription [?,C,R,T@"NSString"]
-   -descriptionBuilderWithMultilinePrefix:
-   @property -debugDescription [C,R,T@"NSString"]
 BKDisplayRenderOverlayPinkForTesting
+   -appendDescriptionToStream:
-   -descriptionBuilderWithMultilinePrefix:
 BKDisplayRenderOverlaySpinny
+   -appendDescriptionToStream:
-   -descriptionBuilderWithMultilinePrefix:
 BKFirstBootDetector
+   -systemShellWillBootstrap
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKFirstBootKernelSemaphoreToken
+   -didCompleteFirstBootTasks
+   -isProbablyFirstBoot
+   @property -debugDescription [?,C,R,T@"NSString"]
-   -isTokenSet
-   -unsetToken
-   @property -debugDescription [C,R,T@"NSString"]
 BKHIDKeyboardSignpostEventProcessor
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKHIDProximityEventProcessor
+   -_lock_postDetectionMaskChangeToObservers
+   -_locked_notifyIfNeededCurrentDetectionMaskChangeWithTimstamp:
+   -_shouldPostLPATransitionEventsForSensorController:
+   -connectionDidTerminate:
+   -sensorController:modeDidChange:
+   -setObservesProximitySensorDetectionMaskChanges:
+   <BKHIDDomainServiceDelegate>
+   <BKSProximitySensorServer_IPC>
+   @property -debugDescription [?,C,R,T@"NSString"]
-   -sensorModeDidChange:
-   @property -debugDescription [C,R,T@"NSString"]
 BKHIDStudyLogEventProcessor
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKHIDSystemInterface
+   -dispatcherForEvent:sender:
+   -genericGestureDispatcherHack
+   -performWhenDeliveryManagerAvailable:
+   -sensorCoordinator
+   -serverFarm
+   @property -debugDescription [?,C,R,T@"NSString"]
+   @property -genericGestureDispatcherHack [N,R,T@"BKHIDEventGenericGestureDispatcherHack",V_genericGestureDispatcherHack]
+   @property -sensorCoordinator [N,R,T@"BKHIDUISensorCoordinator",V_sensorCoordinator]
+   @property -serverFarm [N,R,T@"BKHIDEventServerFarm",V_serverFarm]
-   -dispatcherForEventType:
-   @property -debugDescription [C,R,T@"NSString"]
 BKHIDUIDiscreteProximityServiceWrapper
+   -proximityDidUnoccludeAfterScreenWake
+   -supportsProximityLPAEventTransitions
+   -updateCharacteristics:
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKHIDUIHostStateDigitizerServiceWrapper
+   -applyGroupedProperties:forGroup:
+   -digitizerID
+   -displayUUID
+   -group
+   -initWithIOHIDService:displayUUID:group:
+   -propertyKey
+   -proximityDidUnoccludeAfterScreenWake
+   -sensorDidDisconnect
+   -setDigitizerID:
+   -setDisplayUUID:
+   -setGroup:
+   -supportsProximityLPAEventTransitions
+   -updateCharacteristics:
+   <BKHIDUISensorGroupableConfiguring>
+   @property -debugDescription [?,C,R,T@"NSString"]
+   @property -digitizerID [C,N,T@"NSNumber",V_digitizerID]
+   @property -displayUUID [C,N,T@"NSString",V_displayUUID]
+   @property -group [&,N,T@"BKHIDUISensorGroup",V_group]
-   -previousHostStateDictionary
-   -setPreviousHostStateDictionary:
-   @property -debugDescription [C,R,T@"NSString"]
-   @property -previousHostStateDictionary [&,N,T@"NSDictionary",V_previousHostStateDictionary]
 BKHIDUIHostStateProximityServiceWrapper
+   -proximityDidUnoccludeAfterScreenWake
+   -supportsProximityLPAEventTransitions
+   -updateCharacteristics:
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKHIDUISensorConfiguratorFactory
+   -sensorConfiguratorForDisplayUUID:
-   +_digitizerServiceWrapper
-   +_proximityServiceWrapper
-   +characteristicsForCurrentPlatform
-   +sensorConfiguratorForCurrentPlatform
 BKHIDUISensorController
+   -dealloc
+   -hasExternalClients
+   -initWithSensorConfiguration:group:displayBrightnessController:displayUUID:internalDisplay:
+   -isInternalDisplay
+   -sensorGroup
+   -setDisplayUUID:
+   -setSensorGroup:
+   @property -displayUUID [C,N,T@"NSString",V_displayUUID]
+   @property -hasExternalClients [D,N,R,TB]
+   @property -internalDisplay [GisInternalDisplay,N,R,TB,V_internalDisplay]
+   @property -sensorGroup [&,N,T@"BKHIDUISensorGroup",V_sensorGroup]
-   +sharedInstance
-   -addSensorModeChangeObserver:
-   -applySensorMode:requestOrigin:
-   -initWithSensorConfiguration:displayBrightnessController:
-   -removeModesForVersionedPID:
-   -requestEstimatedProximityEventsWithTimeout:versionedPID:
-   -requestProximityStatusEventForReason:versionedPID:
-   -resetCalibration
-   -sensorCharacteristics
 BKHIDUISensorServiceMatchingWrapper
+   -dealloc
+   -proximityDidUnoccludeAfterScreenWake
+   -supportsProximityLPAEventTransitions
+   -updateCharacteristics:
+   @property -debugDescription [?,C,R,T@"NSString"]
-   -activeMode
-   -serviceWrappers
-   -setActiveMode:
-   -setServiceWrappers:
-   @property -activeMode [&,N,T@"BKSHIDUISensorMode",V_activeMode]
-   @property -debugDescription [C,R,T@"NSString"]
-   @property -serviceWrappers [C,N,T@"NSArray",V_serviceWrappers]
 BKHIDUIServiceConfiguringAggregator
+   -proximityDidUnoccludeAfterScreenWake
+   -supportsProximityLPAEventTransitions
+   -updateCharacteristics:
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKHIDUITouchDetectionModeDigitizerServiceWrapper
+   -proximityDidUnoccludeAfterScreenWake
+   -supportsProximityLPAEventTransitions
+   -updateCharacteristics:
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKHumanPresenceHIDEventProcessor
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKKeyboardHIDEventProcessor
+   -_commonInitWithContext:server:
+   -_lock_addModifierKeyDown:
+   -_lock_expireCapsLockStateForProductIdentifier:generation:
+   -_lock_publishUsableKeyboards:toServiceConnection:
+   -_lock_publishUsableKeyboardsToServiceConnections
+   -_lock_removeModifierKeyDown:
+   -_lock_setCapsLockState:forKeyboard:updateGS:
+   -allUsableDeviceProperties
+   -initWithContext:server:
+   -senderDisplayUUIDForAuthenticationMessage:
+   -setObservingUsableKeyboardConnections:
+   <BKGlobalKeyboardEventObserving>
+   <BKHIDDomainServiceDelegate>
+   <BKHIDEventAuthenticationMessageNamespaceResolving>
+   <BKSKeyboardServiceClientToServerIPC>
+   @property -allUsableDeviceProperties [C,D,T@"NSArray"]
+   @property -debugDescription [?,C,R,T@"NSString"]
-   -_lock_setCapsLockState:forKeyboard:
-   @property -debugDescription [C,R,T@"NSString"]
 BKKeyboardInfo
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKMainDisplayObserver
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKOrientationManager
+   -addOrientationObserver:
+   -currentRawDeviceOrientation
+   -displayOrientationController:interfaceOrientationDidChange:forDisplayUUID:
+   -displaySupportsRotation:
+   <BKDisplayOrientationObserver>
+   <BKOrientationProvider>
+   @property -currentRawDeviceOrientation [N,R,Tq]
+   @property -debugDescription [?,C,R,T@"NSString"]
-   -_queue_HIDService
-   -_queue_invalidateEntryForSystemLockProcess:
-   -_queue_isDeviceLockedForAllTypes:
-   -_queue_isDeviceLockedForAtLeastOneType:
-   -_queue_isOrientationLocked
-   -_queue_lockDeviceOrientation:deviceOrientation:versionedPID:
-   -_queue_noteEffectiveOrRawDeviceOrientationDidChange:changeSource:
-   -_queue_noteUserInterfaceOrientationDidChange:
-   -_queue_postDeviceOrientationLockChangedNotification
-   -_queue_postDeviceOrientationLockChangedNotification:
-   -_queue_postUpdatedLastUnambiguousDeviceOrientation:
-   -_queue_postUpdatedOrientation:
-   -_queue_postUpdatedRawAccelerometerDeviceOrientation:
-   -_queue_resetDeviceOrientation
-   -_queue_setCurrentRawAccelerometerDeviceOrientation:
-   -_queue_setCurrentUserInterfaceOrientation:
-   -_queue_setEffectiveDeviceOrientation:affectingLastEffectiveInterfaceOrientation:
-   -_queue_setHIDService:
-   -_queue_setInterruptEventThresholds:
-   -_queue_setLastUnambiguousDeviceOrientation:
-   -_queue_setOrientationEventsEnabled:
-   -_queue_setUpdateInterval:
-   -_queue_unlockDeviceOrientationForType:versionedPID:
-   -_queue_updateDeviceOrientation:changeSource:
-   -_queue_updateDeviceOrientationFromCoreMotion:
-   -_queue_updateDeviceOrientationSynchronously
-   -_queue_updateDeviceOrientationWithTemporaryManager
-   -_systemAppDidCheckin:
-   -addObserver:
-   -currentRawAccelerometerDeviceOrientation
-   -interruptEventThresholds
-   -matcher:servicesDidMatch:
-   -removeObserver:
-   -serviceDidDisappear:
-   -setInterruptEventThresholds:
-   -setUpdateInterval:
-   -updateInterval
-   <BKIOHIDServiceDisappearanceObserver>
-   <BKIOHIDServiceMatchObserver>
-   @property -currentRawAccelerometerDeviceOrientation [N,R,Tq]
-   @property -debugDescription [C,R,T@"NSString"]
-   @property -interruptEventThresholds [N,Tf]
-   @property -queue_HIDService [&,G_queue_HIDService,N,S_queue_setHIDService:,T@"BKIOHIDService",V_queue_HIDService]
-   @property -updateInterval [N,Td]
 BKSecureDrawingMonitor
+   -_reportersForDisplayUUID:
+   -addSecureDrawingViolationReporter:forDisplayUUID:
+   -removeSecureDrawingViolationReporter:
+   -removeSecureDrawingViolationReporter:forDisplayUUID:
-   -isSecureModeEnabled
-   -setSecureModeEnabled:
-   @property -secureModeEnabled [GisSecureModeEnabled,TB,V_secureModeEnabled]
 BKSmartCoverHIDEventProcessor
+   -_currentMaskForUsage:service:mask:maskIfEngaged:
+   -_wakeAnimationStyle
+   -magicKeyboardExtendedMatcher
+   -magicKeyboardExtendedServices
+   -matcher:servicesDidMatch:
+   -matcherQueue
+   -serviceDidDisappear:
+   -setMagicKeyboardExtendedMatcher:
+   -setMagicKeyboardExtendedServices:
+   -setMatcherQueue:
+   <BKIOHIDServiceDisappearanceObserver>
+   <BKIOHIDServiceMatchObserver>
+   <BKSmartCoverObserving>
+   @property -debugDescription [?,C,R,T@"NSString"]
+   @property -magicKeyboardExtendedMatcher [&,N,T@"BKIOHIDServiceMatcher",V_magicKeyboardExtendedMatcher]
+   @property -magicKeyboardExtendedServices [&,N,T@"NSMutableSet",V_magicKeyboardExtendedServices]
+   @property -matcherQueue [&,N,T@"NSObject<OS_dispatch_queue>",V_matcherQueue]
-   -_currentMaskForUsage:HIDSystem:mask:maskIfEngaged:
-   @property -debugDescription [C,R,T@"NSString"]
 BKSystemShellClient
+   -appendDescriptionToStream:
+   -debugDescription
+   <BSDescriptionStreaming>
+   @property -debugDescription [?,C,R,T@"NSString"]
-   -appendDescriptionToFormatter:
-   <BSDescriptionStreamable>
-   @property -debugDescription [C,R,T@"NSString"]
 BKSystemShellControlServiceListener
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKSystemShellDescriptor
+   -appendDescriptionToStream:
+   -debugDescription
+   -succinctDescription
+   <BSDescriptionStreaming>
+   @property -debugDescription [?,C,R,T@"NSString"]
-   -appendDescriptionToFormatter:
-   <BSDescriptionStreamable>
-   @property -debugDescription [C,R,T@"NSString"]
 BKSystemShellSentinel
+   +dataMigrationQueue
+   -_lock_checkInWithRemoteCompletionBlock:
+   -_lock_completeCheckInForShell:
+   -_lock_completeCheckInForShell:completionBlock:
+   -checkInAfterDataMigrationUsingCompletionBlock:
+   -checkInBypassingDataMigrationUsingCompletionBlock:
+   -shouldAllowSceneHostSettingsChangeForAuditToken:
+   -shouldAllowTouchDetachmentForAuditToken:
+   -startServerWithDataMigration
+   -startServerWithoutDataMigration
+   <BKSSystemShellDataMigrationCheckInServerInterface>
+   <BKTouchEventServerClientActionAuthority>
+   @property -debugDescription [?,C,R,T@"NSString"]
-   -checkInAndWaitForDataMigration:completionBlock:
-   -startSystemAppCheckInServer
-   @property -debugDescription [C,R,T@"NSString"]
 BKSystemShellServiceListener
+   -_activateConnection:withContext:
+   -_dataMigrationCheckInListener:didReceiveConnection:withContext:
+   -_remoteTokenIsAlreadyConnected:
+   -_shellListener:didReceiveConnection:withContext:
+   -_validateConnection:withContext:forListenerLabel:
+   -activateForDataMigration
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKTVOutController
+   -displayIsConnected:
+   -supportCloningToDisplay:
+   -windowServerDisplayForDisplayIdentifier:
+   -windowServerDisplayForDisplayUUID:
+   -windowServerDisplays
+   <BKDisplayCloneMirroringManagerInformationProvider>
+   @property -debugDescription [?,C,R,T@"NSString"]
+   @property -windowServerDisplays [C,N,R,T@"NSArray"]
-   -_handleIapServerConnectionDied
-   -_tetherSettingChanged:
-   -cloneMirroringClientDidExit:
-   <_BKCloneMirroringClientDelegate>
-   @property -debugDescription [C,R,T@"NSString"]
 BKTouchDeliveryGenericGestureFocusObserver
+   -destinationPIDMatchesHapticFeedbackRequestPID:
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 BKUISensorClient
-   -dealloc
 BKWatchdogService
+   -setTvOutController:
+   -tvOutController
+   @property -tvOutController [&,N,T@"BKTVOutController",V_tvOutController]
 _BKKeyDownKey
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]
 _BKKeyboardEventExtras
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]

@@ Protocols: +36 added, -22 removed, ~10 changed @@
+ BKDisplayCloneMirrorRequestsDelegate
+ BKDisplayCloneMirroringManagerInformationProvider
+ BKDisplayOrientationObserver
+ BKDisplayRenderOverlayPresentable
+ BKDisplayRenderSpace
+ BKGlobalKeyboardEventObserving
+ BKHIDEventAuthenticationMessageNamespaceResolving
+ BKHIDEventDeliveryManagerIncomingServiceConnectionHandler
+ BKHIDEventDeliveryManagerProviding
+ BKHIDEventDeliveryManagerServerRuleChangeAuthority
+ BKHIDEventDeliveryObserverIncomingServiceConnectionHandler
+ BKHIDHapticFeedbackInterface
+ BKHIDUISensorGroupableConfiguring
+ BKIOHIDServicePersistentPropertyHandling
+ BKOrientationObserver
+ BKOrientationProvider
+ BKSDisplayServiceClientInterface
+ BKSDisplayServiceServerInterface
+ BKSHIDUISensorClientInterface
+ BKSHIDUISensorServerInterface
+ BKSKeyboardServiceClientToServerIPC
+ BKSKeyboardServiceServerToClientIPC
+ BKSProximitySensorClient_IPC
+ BKSProximitySensorServer_IPC
+ BKSSecureRenderingClientInterface
+ BKSSecureRenderingServerInterface
+ BKSSystemShellDataMigrationCheckInClientInterface
+ BKSSystemShellDataMigrationCheckInServerInterface
+ BKSecureDrawingViolationReporting
+ BKSmartCoverObserving
+ BKTouchDeliveryObservationManagerIncomingConnectionHandler
+ BKTouchEventServerClientActionAuthority
+ BKTouchEventServerIncomingServiceConnectionHandler
+ BKTouchStreamIncomingServiceConnectionHandler
+ BSDescriptionStreaming
+ BSProtobufSerializable
- BKCADisplayObserver
- BKCADisplayProvider
- BKDirectHitTestEventDispatcher
- BKDisplayAnnotationContent
- BKDisplayAnnotationStyle
- BKGlobalKeyboardObserver
- BKHIDUserEventNotifying
- BKMousePointerDeviceAvailabilityMonitorObserver
- BKMousePointerGlobalDevicePreferencesObserver
- BKMousePointerLifecycleObserver
- BKOrientationManagerObserver
- BKSTouchDeliveryObservationService_IPC
- BKSTouchDeliveryObserving_IPC
- BKSTouchDeliveryPolicyServerInterface
- BKSTouchEventClient_IPC
- BKSTouchEventServer_IPC
- BKSmartCoverObserver
- BKTouchLifecycleObserver
- NSFastEnumeration
- NSFastEnumerationReallyNeedsCount
- NSXPCConnectionDelegate
- _BKCloneMirroringClientDelegate
 BKFirstBootTokenProviding
+   -didCompleteFirstBootTasks
+   -isProbablyFirstBoot
-   -isTokenSet
-   -unsetToken
 BKHIDDomainServiceDelegate
+   -connectionDidTerminate:
+   -connectionWillBegin:
-   -connectionDidBegin:process:
-   -connectionDidTerminate:process:
 BKHIDEventDispatcherProviding
+   -dispatcherForEvent:sender:
-   -dispatcherForEventType:
 BKHIDSystemInterfacing
-   -deliveryManager
-   @property -deliveryManager [R,T@"BKHIDEventDeliveryManager"]
 BKHIDUISensorConfiguring
+   -proximityDidUnoccludeAfterScreenWake
+   -sensorDidDisconnect
+   -supportsProximityLPAEventTransitions
+   -updateCharacteristics:
 BKHIDUISensorModeChangeObserver
+   -sensorController:modeDidChange:
-   -sensorModeDidChange:
 BKIOHIDServiceMatcherDataProviding
+   -hoistOnThread:
+   -hoistOnThread:forSessionID:
 BKSSystemShellServerInterface
+   -checkInBypassingDataMigrationUsingCompletionBlock:
-   -checkInAndWaitForDataMigration:completionBlock:
 BKSystemShellObserver
+   -systemShellWillBootstrap
 NSObject
+   @property -debugDescription [?,C,R,T@"NSString"]
-   @property -debugDescription [C,R,T@"NSString"]

@@ Categories: +0 added, -1 removed, ~0 changed @@
- BKColorAdditions
```
