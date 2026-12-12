TARGET := iphone:clang:16.5:15.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = NFCForge
NFCForge_FILES = main.m AppDelegate.m NFCForgeUI.m MRZScannerViewController.m ReadVaultViewController.m WriteConsoleViewController.m EmulateViewController.m RFLabViewController.m ../shared/NFCForgeCore.c ../shared/NFCForgePassportCore.c ../shared/NFCForgeCryptoPro.c ../shared/NFCForgeSmartParser.m ../shared/NFCForgeVault.m ../shared/NFCForgeInterop.m ../shared/NFCForgeClient.m
NFCForge_CFLAGS = -fobjc-arc -I../shared -Wno-unused-function
NFCForge_FRAMEWORKS = Foundation UIKit CoreGraphics QuartzCore AVFoundation Vision CoreMedia CoreVideo UniformTypeIdentifiers
NFCForge_PRIVATE_FRAMEWORKS = NearField NearFieldAccessory
NFCForge_CODESIGN_FLAGS = -S../entitlements.plist

include $(THEOS_MAKE_PATH)/application.mk
