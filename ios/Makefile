.PHONY: generate build test install mac
SIM = platform=iOS Simulator,name=iPhone 17
DERIVED = build
LSREGISTER = /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
-include local.mk
INSTALL = xcrun devicectl device install app --device "$(DEVICE)" $(DERIVED)/Build/Products/Debug-iphoneos/Daypad.app

generate:
	xcodegen generate

build: generate
	xcodebuild -project Daypad.xcodeproj -scheme Daypad -destination '$(SIM)' -derivedDataPath $(DERIVED) build

test: generate
	xcodebuild -project Daypad.xcodeproj -scheme Daypad -destination '$(SIM)' -derivedDataPath $(DERIVED) test

install: generate
	@test -n "$(DEVICE)" && test -n "$(TEAM)" || { echo "set DEVICE and TEAM in ios/local.mk"; exit 1; }
	xcodebuild -project Daypad.xcodeproj -scheme Daypad -destination 'generic/platform=iOS' -derivedDataPath $(DERIVED) -allowProvisioningUpdates DEVELOPMENT_TEAM=$(TEAM) build
	xcrun devicectl list devices --timeout 10
	$(INSTALL) || { echo 'Install failed; retrying once in 5 seconds.' >&2; sleep 5; $(INSTALL); }
	xcrun devicectl device process launch --device "$(DEVICE)" com.waxmard.daypad

mac: generate
	@test -n "$(TEAM)" || { echo "set TEAM in ios/local.mk"; exit 1; }
	xcodebuild -project Daypad.xcodeproj -scheme DaypadMac -configuration Release -destination 'platform=macOS' -derivedDataPath $(DERIVED) -allowProvisioningUpdates -allowProvisioningDeviceRegistration DEVELOPMENT_TEAM=$(TEAM) build
	pkill -f '[D]aypad.app/Contents/MacOS/Daypad' || true
	for i in $$(seq 50); do pgrep -f '[D]aypad.app/Contents/MacOS/Daypad' >/dev/null || exit 0; sleep 0.1; done; echo 'Daypad is still open. Quit it and run make mac again.'; exit 1
	rm -rf /Applications/Daypad.app $(DERIVED)/Build/Products/Debug/Daypad.app
	ditto $(DERIVED)/Build/Products/Release/Daypad.app /Applications/Daypad.app
	$(LSREGISTER) -u $(DERIVED)/Build/Products/Release/Daypad.app || true
	mkdir -p $(HOME)/.local/bin
	install -m 755 $(DERIVED)/Build/Products/Release/pad $(HOME)/.local/bin/pad
	open /Applications/Daypad.app
