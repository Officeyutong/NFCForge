TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = NFCForgeNFCD
NFCForgeNFCD_USE_MODULES = 0
NFCForgeNFCD_FILES = Tweak.xm ../shared/NFCForgeCore.c
NFCForgeNFCD_CFLAGS = -fobjc-arc -I../shared -Wno-unused-function
ifeq ($(THEOS_CURRENT_ARCH),arm64e)
NFCForgeNFCD_CFLAGS += -fptrauth-calls -fptrauth-returns -fptrauth-intrinsics -fptrauth-auth-traps
endif
NFCForgeNFCD_LDFLAGS = -B$(THEOS)/toolchain/linux/iphone/bin
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
NFCForgeNFCD_LDFLAGS += -lroothide
endif
NFCForgeNFCD_FRAMEWORKS = Foundation
NFCForgeNFCD_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk

after-NFCForgeNFCD-all::
	@python3 fix_arm64e_cfstring.py "$(THEOS_OBJ_DIR)/NFCForgeNFCD.dylib"
	@$(THEOS)/toolchain/linux/iphone/bin/ldid -S "$(THEOS_OBJ_DIR)/NFCForgeNFCD.dylib"
