APP := dist/MaClean.app
SDKROOT ?= $(if $(wildcard /Library/Developer/CommandLineTools/SDKs/MacOSX15.sdk),/Library/Developer/CommandLineTools/SDKs/MacOSX15.sdk,$(shell xcrun --sdk macosx --show-sdk-path))
MODULE_CACHE := $(CURDIR)/.build/module-cache

.PHONY: app check

app:
	SDKROOT="$(SDKROOT)" SWIFTPM_MODULECACHE_OVERRIDE="$(MODULE_CACHE)" CLANG_MODULE_CACHE_PATH="$(MODULE_CACHE)" swift build -c release --disable-sandbox -j 1
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS"
	mkdir -p "$(APP)/Contents/Resources"
	cp .build/release/MaClean "$(APP)/Contents/MacOS/MaClean"
	cp App/Info.plist "$(APP)/Contents/Info.plist"
	cp App/Assets/MaCleanMascotHeader.png "$(APP)/Contents/Resources/MaCleanMascotHeader.png"
	cp App/Assets/MaClean.icns "$(APP)/Contents/Resources/MaClean.icns"
	xattr -cr "$(APP)"
	xattr -d com.apple.FinderInfo "$(APP)" 2>/dev/null || true
	codesign --force --sign - "$(APP)"
	xattr -cr "$(APP)"
	xattr -d com.apple.FinderInfo "$(APP)" 2>/dev/null || true
	find dist -maxdepth 1 -type d -name 'MaClean *.app' -exec rm -rf {} +

check:
	test -f "$(APP)/Contents/Resources/MaCleanMascotHeader.png"
	test -f "$(APP)/Contents/Resources/MaClean.icns"
	"$(APP)/Contents/MacOS/MaClean" --self-test
	xattr -cr "$(APP)"
	xattr -d com.apple.FinderInfo "$(APP)" 2>/dev/null || true
	codesign --verify --deep --strict "$(APP)"
