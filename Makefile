TARGET = iphone:clang:latest:14.0
ARCHS = arm64 arm64e

ifeq ($(GITHUB_ACTIONS),true)
export INSTALL = 0
export FINALPACKAGE = 1
endif

export DEBUG = 0
INSTALL_TARGET_PROCESSES = discover

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = XHSCommentIPFilter

XHSCommentIPFilter_FILES = XHSCommentIPFilter.xm XHSDataSource.xm XHSRuntimeHooks.xm XHSRegionMatcher.m XHSSettings.m
XHSCommentIPFilter_CFLAGS = -fobjc-arc -w
XHSCommentIPFilter_FRAMEWORKS = UIKit Foundation
XHSCommentIPFilter_LOGOS_DEFAULT_GENERATOR = internal

export THEOS_STRICT_LOGOS = 0
export ERROR_ON_WARNINGS = 0

include $(THEOS_MAKE_PATH)/tweak.mk

clean::
	@rm -rf .theos packages

# 编译完成后复制 dylib 到 dist/ 目录，方便注入 IPA
after-all::
	@mkdir -p dist
	@DYLIB=$$(find .theos -name "XHSCommentIPFilter.dylib" | head -1); \
	if [ -n "$$DYLIB" ]; then \
		cp "$$DYLIB" dist/XHSCommentIPFilter.dylib; \
		echo "==> dylib copied to dist/XHSCommentIPFilter.dylib"; \
	fi
