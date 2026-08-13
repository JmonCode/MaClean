APP := dist/MaClean.app

.PHONY: app check

app:
	swift build -c release --disable-sandbox -j 1
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS"
	mkdir -p "$(APP)/Contents/Resources"
	cp .build/release/MaClean "$(APP)/Contents/MacOS/MaClean"
	cp App/Info.plist "$(APP)/Contents/Info.plist"
	cp App/Assets/MaCleanMascotHeader.png "$(APP)/Contents/Resources/MaCleanMascotHeader.png"
	cp App/Assets/MaClean.icns "$(APP)/Contents/Resources/MaClean.icns"
	xattr -cr "$(APP)"
	codesign --force --sign - "$(APP)"
	xattr -cr "$(APP)"
	find dist -maxdepth 1 -type d -name 'MaClean *.app' -exec rm -rf {} +

check:
	@verify_dir="$$(mktemp -d /tmp/maclean-check.XXXXXX)"; \
	trap 'rm -rf "$$verify_dir"' EXIT; \
	ditto --norsrc "$(APP)" "$$verify_dir/MaClean.app"; \
	xattr -cr "$$verify_dir/MaClean.app"; \
	codesign --verify --deep --strict "$$verify_dir/MaClean.app"
	test -f "$(APP)/Contents/Resources/MaCleanMascotHeader.png"
	test -f "$(APP)/Contents/Resources/MaClean.icns"
	.build/release/MaClean --self-test
