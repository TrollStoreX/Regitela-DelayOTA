DEBUG = 0
FINALPACKAGE = 1

ARCHS = arm64

TARGET = iphone:clang:latest:17.0

PACKAGE_FORMAT = none

XCODEPROJ_NAME = Regitela

export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

PACKAGE_VERSION := $(shell grep -m1 'MARKETING_VERSION' $(XCODEPROJ_NAME).xcodeproj/project.pbxproj | sed -E 's/.*= *"?([^";]*)"?;.*/\1/')
IPA_NAME = Regitela_$(PACKAGE_VERSION).ipa

$(XCODEPROJ_NAME)_XCODEFLAGS = IPHONEOS_DEPLOYMENT_TARGET=17.0
$(XCODEPROJ_NAME)_CODESIGN_FLAGS = -SRegitela/Regitela.entitlements

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/xcodeproj.mk

after-package::
	@echo "Creating $(IPA_NAME)..."
	rm -rf $(THEOS_STAGING_DIR)/Payload
	mkdir -p $(THEOS_STAGING_DIR)/Payload $(THEOS_PACKAGE_DIR)
	cp -a $(THEOS_STAGING_DIR)/Applications/$(XCODEPROJ_NAME).app $(THEOS_STAGING_DIR)/Payload/
	rm -f $(THEOS_PACKAGE_DIR)/$(IPA_NAME)
	cd $(THEOS_STAGING_DIR) && zip -qry9 $(THEOS_PROJECT_DIR)/$(THEOS_PACKAGE_DIR)/$(IPA_NAME) Payload

clean::
	rm -rf $(THEOS_PACKAGE_DIR)
