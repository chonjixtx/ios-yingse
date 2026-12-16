export LC_ALL=C

# RootHide 原生构建：必须 roothide scheme + arm64e，包名带 .roothide
THEOS_PACKAGE_SCHEME ?= roothide
ARCHS = arm64e
TARGET := iphone:clang:latest:15.0

BASE_PACKAGE = com.ballkeymapper.tweak

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = BallKeyMapper
BallKeyMapper_FILES = Tweak.xm Sources/BKMConfig.m Sources/BKMTouchInjector.m Sources/BKMInputTap.m Sources/BKMOverlay.m
BallKeyMapper_FRAMEWORKS = UIKit CoreGraphics QuartzCore
BallKeyMapper_CFLAGS = -fobjc-arc -Wno-unused-parameter -Wno-objc-method-access
# Logos 生成的 hook 代码会弱链接 CydiaSubstrate，不要强链接
BallKeyMapper_LDFLAGS += -Wl,-weak_framework,CydiaSubstrate

# roothide 缺 rpath 会启动即崩，这里手动补两条
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
BallKeyMapper_LDFLAGS += -Wl,-rpath,@loader_path/.jbroot/Library/Frameworks
BallKeyMapper_LDFLAGS += -Wl,-rpath,@loader_path/.jbroot/usr/lib
endif

include $(THEOS_MAKE_PATH)/tweak.mk

before-package::
	@sed -i '' 's/^Version: .*/Version: $(VERSION)/' $(THEOS_STAGING_DIR)/DEBIAN/control 2>/dev/null || true
	@if [ "$(THEOS_PACKAGE_SCHEME)" = "roothide" ]; then \
		sed -i '' 's/^Package: .*/Package: $(BASE_PACKAGE).roothide/' $(THEOS_STAGING_DIR)/DEBIAN/control; \
	fi
