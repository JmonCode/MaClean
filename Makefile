APP := dist/MaClean.app
VERSION := $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' App/Info.plist)
DMG := dist/MaClean-$(VERSION).dmg
BUNDLE_ID ?= local.maclean.app
SIGN_IDENTITY ?= -
NOTARY_PROFILE ?=
SDKROOT ?= $(if $(wildcard /Library/Developer/CommandLineTools/SDKs/MacOSX15.sdk),/Library/Developer/CommandLineTools/SDKs/MacOSX15.sdk,$(shell xcrun --sdk macosx --show-sdk-path))
MODULE_CACHE := $(CURDIR)/.build/module-cache
CODESIGN_OPTIONS := $(if $(filter -,$(SIGN_IDENTITY)),,--options runtime --timestamp)

.PHONY: app check release

app:
	SDKROOT="$(SDKROOT)" SWIFTPM_MODULECACHE_OVERRIDE="$(MODULE_CACHE)" CLANG_MODULE_CACHE_PATH="$(MODULE_CACHE)" swift build -c release --disable-sandbox -j 1
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS"
	mkdir -p "$(APP)/Contents/Resources"
	cp .build/release/MaClean "$(APP)/Contents/MacOS/MaClean"
	cp App/Info.plist "$(APP)/Contents/Info.plist"
	/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $(BUNDLE_ID)" "$(APP)/Contents/Info.plist"
	cp App/Assets/MaCleanMascotHeader.png "$(APP)/Contents/Resources/MaCleanMascotHeader.png"
	cp App/Assets/MaClean.icns "$(APP)/Contents/Resources/MaClean.icns"
	xattr -cr "$(APP)"
	xattr -d com.apple.FinderInfo "$(APP)" 2>/dev/null || true
	codesign --force $(CODESIGN_OPTIONS) --sign "$(SIGN_IDENTITY)" "$(APP)"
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

release:
	@test "$(BUNDLE_ID)" != "local.maclean.app" || (echo "BUNDLE_ID에 소유한 역방향 도메인 식별자를 지정하세요" >&2; exit 1)
	@test "$(SIGN_IDENTITY)" != "-" || (echo "SIGN_IDENTITY에 Developer ID Application 인증서를 지정하세요" >&2; exit 1)
	@test -n "$(NOTARY_PROFILE)" || (echo "NOTARY_PROFILE에 notarytool 키체인 프로필을 지정하세요" >&2; exit 1)
	$(MAKE) app BUNDLE_ID="$(BUNDLE_ID)" SIGN_IDENTITY="$(SIGN_IDENTITY)"
	$(MAKE) check
	rm -f "$(DMG)"
	hdiutil create -volname MaClean -srcfolder "$(APP)" -ov -format UDZO "$(DMG)"
	xcrun notarytool submit "$(DMG)" --keychain-profile "$(NOTARY_PROFILE)" --wait
	xcrun stapler staple "$(DMG)"
	xcrun stapler validate "$(DMG)"
	spctl -a -vv -t open --context context:primary-signature "$(DMG)"
	shasum -a 256 "$(DMG)"
