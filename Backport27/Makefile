TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Backport27 Backport27Core Backport27PTR Backport27AUD Backport27BBD Backport27AV Backport27UIK

# Boot guard loader: pure C on libSystem only. The ONLY dylib with the SpringBoard filter plist.
# CI fails the build if it links anything outside /usr/lib and /System/Library.
Backport27_FILES = Guard/BPGuard.c
Backport27_CFLAGS = -Wall -Wextra -Werror

# Core SpringBoard tweak: installed outside DynamicLibraries and loaded solely by BPGuard.c.
Backport27Core_FILES = Diag/BP27CoreEntry.m Compat/BP27Compat.m Display/BP27DisplayProvider.m Display/BP27ExtendedDisplayController.m Display/BP27KeyboardFocus.m WindowManager/BP27FlexibleLayout.m WindowManager/BP27WindowManagerSlice.m WindowControls/BP27WindowControls.m WindowControls/BP27MenuBar.m
Backport27Core_CFLAGS = -fobjc-arc -Wall -Werror -Wno-deprecated-declarations -I.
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

include $(THEOS_MAKE_PATH)/tweak.mk

# Drop the placeholder plist Theos copies next to the core dylib.
after-stage::
	$(ECHO_NOTHING)rm -f "$(THEOS_STAGING_DIR)/usr/lib/Backport27/Backport27Core.plist"$(ECHO_END)
