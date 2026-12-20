.PHONY: test project build dmg clean

APP := Kestrel
DERIVED := build/DerivedData
APP_PATH := $(DERIVED)/Build/Products/Release/$(APP).app

test:
	swift test --parallel

project:
	xcodegen generate

build: project
	xcodebuild \
		-project $(APP).xcodeproj \
		-scheme $(APP) \
		-configuration Release \
		-derivedDataPath $(DERIVED) \
		-destination 'platform=macOS' \
		CODE_SIGN_IDENTITY="-" \
		CODE_SIGNING_ALLOWED=YES \
		CODE_SIGNING_REQUIRED=NO \
		ARCHS="arm64 x86_64" \
		ONLY_ACTIVE_ARCH=NO \
		build

dmg: build
	mkdir -p build/dmg-staging build/release
	rm -rf build/dmg-staging/*
	cp -R "$(APP_PATH)" build/dmg-staging/
	ln -s /Applications build/dmg-staging/Applications
	hdiutil create -volname "$(APP)" -srcfolder build/dmg-staging -ov -format UDZO build/release/$(APP)-macOS.dmg

clean:
	rm -rf .build build $(APP).xcodeproj
