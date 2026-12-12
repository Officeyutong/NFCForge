# NFCForge Suite: native App + CLI + nfcd extension. Empty scheme means rootful.
export THEOS_PACKAGE_SCHEME ?= roothide

TARGET := iphone:clang:16.5:15.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

SUBPROJECTS += tweak cli app

include $(THEOS_MAKE_PATH)/aggregate.mk

before-package::
	mkdir -p "$(THEOS_STAGING_DIR)/DEBIAN"
	sed 's|@INSTALL_PREFIX@|$(THEOS_PACKAGE_INSTALL_PREFIX)|g' packaging/postinst.in > "$(THEOS_STAGING_DIR)/DEBIAN/postinst"
	chmod 755 "$(THEOS_STAGING_DIR)/DEBIAN/postinst"
