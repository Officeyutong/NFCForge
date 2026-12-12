TARGET := iphone:clang:16.5:15.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

TOOL_NAME = nfcforge
nfcforge_FILES = main.m ../shared/NFCForgeCore.c ../shared/NFCForgePassportCore.c ../shared/NFCForgeCryptoPro.c ../shared/NFCForgeSmartParser.m ../shared/NFCForgeVault.m ../shared/NFCForgeInterop.m ../shared/NFCForgeClient.m
nfcforge_CFLAGS = -fobjc-arc -I../shared -Wno-unused-function
nfcforge_FRAMEWORKS = Foundation
nfcforge_PRIVATE_FRAMEWORKS = NearField NearFieldAccessory
nfcforge_CODESIGN_FLAGS = -S../entitlements.plist

include $(THEOS_MAKE_PATH)/tool.mk
