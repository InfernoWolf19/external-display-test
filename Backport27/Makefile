TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Backport27 Backport27Core Backport27PTR Backport27AUD Backport27BBD Backport27AV Backport27UIK Backport27Settings

# Boot guard loader: pure C on libSystem only. The ONLY dylib with the SpringBoard filter plist.
# CI fails the build if it links anything outside /usr/lib and /System/Library.
Backport27_FILES = Guard/BPGuard.c
Backport27_CFLAGS = -Wall -Wextra -Werror

# Core SpringBoard tweak: installed outside DynamicLibraries and loaded solely by BPGuard.c.
Backport27Core_FILES = Diag/BP27CoreEntry.m Compat/BP27Compat.m Display/BP27DisplayProvider.m Display/BP27ExtendedDisplayController.m Display/BP27DisplayScale.m Display/BP27PerDisplayChrome.m Display/BP27KeyboardFocus.m WindowManager/BP27FlexibleLayout.m WindowManager/BP27LiftRT.m WindowManager/Lifted/BP27AutoLayoutLift.gen.c WindowManager/Lifted/BP27Wave1Lift.gen.c WindowManager/Lifted/BP27Wave2Lift.gen.c WindowManager/BP27Wave2.m WindowManager/Lifted/BP27Wave3Lift.gen.c WindowManager/BP27Wave3.m WindowManager/Lifted/BP27Wave4Lift.gen.c WindowManager/BP27Wave4.m WindowManager/Lifted/BP27Wave5Lift.gen.c WindowManager/BP27Wave5.m WindowManager/Lifted/BP27Wave7Lift.gen.c WindowManager/BP27Wave7.m WindowManager/Lifted/BP27Wave8Lift.gen.c WindowManager/BP27Wave8.m WindowManager/Lifted/BP27FullLift.gen.c WindowManager/BP27FullHooks.m WindowManager/Lifted/BP27BigLift.gen.c WindowManager/BP27BigHooks.m WindowManager/Lifted/BP27BlockLift.gen.c WindowManager/BP27BlockHooks.m WindowManager/Lifted/BP27ExtLift.gen.c WindowManager/BP27ExtHooks.m WindowManager/Lifted/BP27Ext2Lift.gen.c WindowManager/BP27Ext2Hooks.m WindowManager/Lifted/BP27Ext3Lift.gen.c WindowManager/BP27Ext3Hooks.m WindowManager/Lifted/BP27Ext4Lift.gen.c WindowManager/BP27Ext4Hooks.m WindowManager/Lifted/BP27Ext5Lift.gen.c WindowManager/BP27Ext5Hooks.m WindowManager/Lifted/BP27Ext6Lift.gen.c WindowManager/BP27Ext6Hooks.m WindowManager/Lifted/BP27Ext7Lift.gen.c WindowManager/BP27Ext7Hooks.m WindowManager/Lifted/BP27Ext8Lift.gen.c WindowManager/BP27Ext8Hooks.m WindowManager/Lifted/BP27Ext9Lift.gen.c WindowManager/BP27Ext9Hooks.m WindowManager/Lifted/BP27Ext10Lift.gen.c WindowManager/BP27Ext10Hooks.m WindowManager/Lifted/BP27Ext11Lift.gen.c WindowManager/BP27Ext11Hooks.m WindowManager/Lifted/BP27Ext12Lift.gen.c WindowManager/BP27Ext12Hooks.m WindowManager/Lifted/BP27Ext13Lift.gen.c WindowManager/BP27Ext13Hooks.m WindowManager/Lifted/BP27Ext14Lift.gen.c WindowManager/BP27Ext14Hooks.m WindowManager/Lifted/BP27Ext15Lift.gen.c WindowManager/BP27Ext15Hooks.m WindowManager/Lifted/BP27Ext16Lift.gen.c WindowManager/BP27Ext16Hooks.m WindowManager/Lifted/BP27Ext17Lift.gen.c WindowManager/BP27Ext17Hooks.m WindowManager/Lifted/BP27Ext18Lift.gen.c WindowManager/BP27Ext18Hooks.m WindowManager/Lifted/BP27Ext19Lift.gen.c WindowManager/BP27Ext19Hooks.m WindowManager/Lifted/BP27Ext20Lift.gen.c WindowManager/BP27Ext20Hooks.m WindowManager/Lifted/BP27Ext21Lift.gen.c WindowManager/BP27Ext21Hooks.m WindowManager/Lifted/BP27Ext22Lift.gen.c WindowManager/BP27Ext22Hooks.m WindowManager/Lifted/BP27Ext23Lift.gen.c WindowManager/BP27Ext23Hooks.m WindowManager/BP27LiveAutoLayout.m WindowManager/Lifted/BP27SwitcherContainerLift.gen.c WindowManager/Lifted/BP27MilestoneCLift.gen.c WindowManager/BP27MilestoneC.m WindowManager/BP27WindowingTree.m WindowManager/BP27WindowingModeCoordinator.m WindowManager/BP27WindowingAdapter.m WindowManager/BP27SwitcherLiveFixes.m WindowManager/BP27SwitcherPhase5.m WindowManager/BP27SwitcherAnimations.m WindowManager/BP27WindowManagerSlice.m WindowControls/BP27WindowControlsView.m WindowControls/BP27WindowControls.m WindowControls/BP27MenuBar.m WindowControls/BP27LiveWiring.m SystemUI/BP27TopAffordance.m SystemUI/BP27SystemUI.m
Backport27Core_CFLAGS = -fobjc-arc -Wall -Werror -Wno-deprecated-declarations -I. -Itools/a2c27
Backport27Core_FRAMEWORKS = Foundation CoreGraphics UIKit QuartzCore
Backport27Core_INSTALL_PATH = /usr/lib/Backport27

# pointeruid daemon component (filter: pointeruid executable; arm64e; build 20A8372).
Backport27PTR_FILES = Daemons/PTR/BP27PTR.m
Backport27PTR_ARCHS = arm64e
Backport27PTR_CFLAGS = -fobjc-arc -Wall -Werror -Wno-deprecated-declarations
Backport27PTR_FRAMEWORKS = Foundation UIKit QuartzCore

# audio daemon component (filter: mediaserverd executable; arm64e; build 20A8372; QuiesceableWiredConnection bridge).
Backport27AUD_FILES = Daemons/AUD/BP27AUD.c
Backport27AUD_ARCHS = arm64e
Backport27AUD_CFLAGS = -Wall -Werror -Wno-deprecated-declarations
Backport27AUD_LDFLAGS = -lobjc
Backport27AUD_FRAMEWORKS = CoreFoundation CydiaSubstrate

# backboardd daemon component (filter: backboardd executable; arm64e; build 20A8372; clone mirroring + pointer exit).
Backport27BBD_FILES = Daemons/BBD/BP27BBD.m
Backport27BBD_ARCHS = arm64e
Backport27BBD_CFLAGS = -fobjc-arc -Wall -Werror -Wno-deprecated-declarations
Backport27BBD_FRAMEWORKS = Foundation CydiaSubstrate

# AVKit second-screen routing component (filter: com.apple.AVKit).
Backport27AV_FILES = AVKitClient/BP27AV.m
Backport27AV_CFLAGS = -fobjc-arc -Wall -Werror -Wno-deprecated-declarations
Backport27AV_FRAMEWORKS = Foundation UIKit

# in-app UIKitCore client component (filter: com.apple.UIKit; excludes SpringBoard).
Backport27UIK_FILES = UIKitClient/BP27UIK.m
Backport27UIK_CFLAGS = -fobjc-arc -Wall -Werror -Wno-deprecated-declarations
Backport27UIK_FRAMEWORKS = Foundation UIKit

# native Settings.app component (filter: com.apple.Preferences; Stage Manager education bypass + 27.3.1 multitasking rows).
Backport27Settings_FILES = Settings/BP27Settings.m
Backport27Settings_CFLAGS = -fobjc-arc -Wall -Werror -Wno-deprecated-declarations
Backport27Settings_FRAMEWORKS = Foundation UIKit

ifneq ($(BP_ONLY_PREFS),1)
include $(THEOS_MAKE_PATH)/tweak.mk
endif

# Drop the placeholder plist Theos copies next to the core dylib.
after-stage::
	$(ECHO_NOTHING)rm -f "$(THEOS_STAGING_DIR)/usr/lib/Backport27/Backport27Core.plist"$(ECHO_END)

# Settings pane (PreferenceLoader bundle: live kill switches, debug log viewer, respring).
ifneq ($(BP_SKIP_PREFS),1)
BUNDLE_NAME = Backport27Prefs
Backport27Prefs_FILES = Backport27Prefs/Backport27PrefsRootListController.m
Backport27Prefs_INSTALL_PATH = /Library/PreferenceBundles
Backport27Prefs_RESOURCE_DIRS = Backport27Prefs/Resources
Backport27Prefs_CFLAGS = -fobjc-arc -Wall -Werror -Wno-deprecated-declarations
Backport27Prefs_FRAMEWORKS = Foundation UIKit
ifneq ($(wildcard $(SYSROOT)/System/Library/PrivateFrameworks/Preferences.framework),)
Backport27Prefs_PRIVATE_FRAMEWORKS = Preferences
else
Backport27Prefs_LDFLAGS = -Wl,-undefined,dynamic_lookup
endif
include $(THEOS_MAKE_PATH)/bundle.mk
endif
