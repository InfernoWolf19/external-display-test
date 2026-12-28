TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Backport27 Backport27Core Backport27PTR

# Boot guard loader: pure C on libSystem only. The ONLY dylib with the SpringBoard filter plist.
# CI fails the build if it links anything outside /usr/lib and /System/Library.
Backport27_FILES = Guard/BPGuard.c
Backport27_CFLAGS = -Wall -Wextra -Werror

# Core SpringBoard tweak: installed outside DynamicLibraries and loaded solely by BPGuard.c.
Backport27Core_FILES = Diag/BP27CoreEntry.m Compat/BP27Compat.m
Backport27Core_CFLAGS = -fobjc-arc -Wall -Werror -Wno-deprecated-declarations -I.
Backport27Core_FRAMEWORKS = Foundation CoreGraphics UIKit QuartzCore
Backport27Core_INSTALL_PATH = /usr/lib/Backport27

# pointeruid daemon component (filter: pointeruid executable; arm64e; build 20A8372).
Backport27PTR_FILES = Daemons/PTR/BP27PTR.m
Backport27PTR_ARCHS = arm64e
Backport27PTR_CFLAGS = -fobjc-arc -Wall -Werror -Wno-deprecated-declarations
Backport27PTR_FRAMEWORKS = Foundation UIKit QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk

# Drop the placeholder plist Theos copies next to the core dylib.
after-stage::
	$(ECHO_NOTHING)rm -f "$(THEOS_STAGING_DIR)/usr/lib/Backport27/Backport27Core.plist"$(ECHO_END)
