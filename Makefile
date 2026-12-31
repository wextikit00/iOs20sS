SDK ?= $(CURDIR)/.build/sdks/iPhoneOS16.5.sdk
LDID ?= $(CURDIR)/.build/ldid/ldid
CLANG ?= clang
SWIFT_FRONTEND ?= $(CURDIR)/.build/swift58/usr/bin/swift-frontend
SWIFT_CLANG_RESOURCES ?= $(abspath $(dir $(SWIFT_FRONTEND))/../lib/swift/clang)
BUILD := .build
STAGE := $(BUILD)/stage
ROOTLESS := $(STAGE)/var/jb
PACKAGE := packages/com.meow.ios20ss_0.12.0_iphoneos-arm64.deb
IPA := packages/iOs20sS-0.12.0.ipa
CFLAGS := -target arm64-apple-ios16.0 -isysroot "$(SDK)" -fobjc-arc -fuse-ld=lld -Wl,-dead_strip -Wall -Wextra -O2
UI_FRAMEWORKS := -framework UIKit -framework Foundation -framework CoreGraphics
SWIFT_LIBS := $(SDK)/usr/lib/swift
SWIFT_IOS_RESOURCES := $(CURDIR)/$(BUILD)/ios-swift-resources
SWIFT_APINOTES_URL := https://raw.githubusercontent.com/swiftlang/swift/swift-5.8.1-RELEASE/apinotes
SWIFT_APINOTES := $(SWIFT_IOS_RESOURCES)/apinotes/Dispatch.apinotes $(SWIFT_IOS_RESOURCES)/apinotes/os.apinotes
APP := $(ROOTLESS)/Applications/iOs20sS.app

.PHONY: all package ipa clean
all: package
package: $(PACKAGE)
ipa: $(IPA)

$(BUILD):
	mkdir -p "$@"

$(BUILD)/iOs20sS.dylib: src/iOs20sS.m src/Extras.m src/DuoIcon.m src/Extras.h src/DuoIcon.h src/Settings.h | $(BUILD)
	$(CLANG) $(CFLAGS) -dynamiclib -install_name /var/jb/usr/lib/TweakInject/iOs20sS.dylib $(filter %.m,$^) $(UI_FRAMEWORKS) -framework QuartzCore -o "$@"
	"$(LDID)" -S "$@"

$(BUILD)/iOs20sSFonts.dylib: src/Fonts.m | $(BUILD)
	$(CLANG) $(CFLAGS) -dynamiclib -install_name /var/jb/usr/lib/TweakInject/iOs20sSFonts.dylib $< $(UI_FRAMEWORKS) -framework CoreText -o "$@"
	"$(LDID)" -S "$@"

$(BUILD)/iOs20sSAlarm.dylib: src/AlarmBoost.m | $(BUILD)
	$(CLANG) $(CFLAGS) -dynamiclib -install_name /var/jb/usr/lib/TweakInject/iOs20sSAlarm.dylib $< -framework Foundation -framework AVFoundation -framework CoreMedia -framework MediaToolbox -framework AudioToolbox -o "$@"
	"$(LDID)" -S "$@"

$(BUILD)/iOs20sSAdBlock.dylib: src/AdBlock.m | $(BUILD)
	$(CLANG) $(CFLAGS) -dynamiclib -install_name /var/jb/usr/lib/TweakInject/iOs20sSAdBlock.dylib $< -framework Foundation -o "$@"
	"$(LDID)" -S "$@"

$(SWIFT_IOS_RESOURCES)/apinotes/%.apinotes: | $(BUILD)
	mkdir -p "$(@D)"
	curl -fsSL "$(SWIFT_APINOTES_URL)/$(@F)" -o "$@.tmp"
	mv "$@.tmp" "$@"

$(BUILD)/iOs20sSApp.o: src/App.swift src/AppTheme.swift src/L10n.swift src/UpdateChecker.swift src/SettingsHeader.swift src/FontSettings.swift src/AppSettings.swift src/InfoViewController.swift Makefile $(SWIFT_APINOTES) | $(BUILD)
	mkdir -p "$(SWIFT_IOS_RESOURCES)"
	ln -sfn "$(SWIFT_CLANG_RESOURCES)" "$(SWIFT_IOS_RESOURCES)/clang"
	"$(SWIFT_FRONTEND)" -emit-object -parse-as-library -enable-objc-interop -O -module-name iOs20sS \
	    -target arm64-apple-ios16.4 -sdk "$(SDK)" -I "$(SWIFT_LIBS)" \
	    -resource-dir "$(SWIFT_IOS_RESOURCES)" -module-cache-path "$(CURDIR)/$(BUILD)/swift-module-cache-darwin-notes" $(filter %.swift,$^) -o "$@"

$(BUILD)/iOs20sSApp: $(BUILD)/iOs20sSApp.o Makefile
	$(CLANG) $(CFLAGS) -target arm64-apple-ios16.4 $< $(UI_FRAMEWORKS) -framework CoreFoundation -framework CoreText -framework UniformTypeIdentifiers \
	    -L"$(SWIFT_LIBS)" -lswiftCore -Wl,-rpath,/usr/lib/swift -o "$@"
	"$(LDID)" -S "$@"

$(PACKAGE): $(BUILD)/iOs20sS.dylib $(BUILD)/iOs20sSFonts.dylib $(BUILD)/iOs20sSAlarm.dylib $(BUILD)/iOs20sSAdBlock.dylib $(BUILD)/iOs20sSApp packaging/control packaging/plists.py packaging/postinst packaging/prerm $(wildcard assets/*.png) $(wildcard assets/*.lproj/Localizable.strings) assets/Quicksand.ttf assets/Quicksand-OFL.txt assets/Nunito.ttf assets/Nunito-OFL.txt assets/adblock-hosts.txt assets/ADBLOCK-SOURCES.txt Makefile
	rm -rf "$(STAGE)"
	python3 packaging/plists.py "$(ROOTLESS)" "$(SDK)"
	install -d -m 755 "$(ROOTLESS)/Library/iOs20sSFonts"
	install -m 644 assets/Quicksand.ttf assets/Quicksand-OFL.txt assets/Nunito.ttf assets/Nunito-OFL.txt "$(ROOTLESS)/Library/iOs20sSFonts/"
	install -m 755 "$(BUILD)/iOs20sS.dylib" "$(ROOTLESS)/usr/lib/TweakInject/iOs20sS.dylib"
	install -m 755 "$(BUILD)/iOs20sSFonts.dylib" "$(ROOTLESS)/usr/lib/TweakInject/iOs20sSFonts.dylib"
	install -m 755 "$(BUILD)/iOs20sSAlarm.dylib" "$(ROOTLESS)/usr/lib/TweakInject/iOs20sSAlarm.dylib"
	install -m 755 "$(BUILD)/iOs20sSAdBlock.dylib" "$(ROOTLESS)/usr/lib/TweakInject/iOs20sSAdBlock.dylib"
	install -d -m 755 "$(ROOTLESS)/Library/iOs20sSAdBlock"
	install -m 644 assets/adblock-hosts.txt "$(ROOTLESS)/Library/iOs20sSAdBlock/hosts.txt"
	install -m 644 assets/ADBLOCK-SOURCES.txt "$(ROOTLESS)/Library/iOs20sSAdBlock/SOURCES.txt"
	install -m 755 "$(BUILD)/iOs20sSApp" "$(APP)/iOs20sS"
	install -m 644 assets/*.png "$(APP)/"
	for lang in en ru uk pl de fr; do \
		install -d -m 755 "$(APP)/$$lang.lproj"; \
		install -m 644 "assets/$$lang.lproj/Localizable.strings" "$(APP)/$$lang.lproj/Localizable.strings"; \
	done
	mkdir -p packages
	printf '2.0\n' > "$(BUILD)/debian-binary"
	tar --numeric-owner --owner=0 --group=0 -cJf "$(BUILD)/control.tar.xz" -C packaging ./control ./postinst ./prerm
	tar --numeric-owner --owner=0 --group=0 -cJf "$(BUILD)/data.tar.xz" -C "$(STAGE)" .
	rm -f "$@"
	ar cr "$@" "$(BUILD)/debian-binary" "$(BUILD)/control.tar.xz" "$(BUILD)/data.tar.xz"

$(IPA): $(PACKAGE)
	rm -rf "$(BUILD)/ipa"
	mkdir -p "$(BUILD)/ipa/Payload"
	cp -R "$(abspath $(APP))" "$(BUILD)/ipa/Payload/iOs20sS.app"
	cd "$(BUILD)/ipa" && rm -f "$(abspath $@)" && zip -qry "$(abspath $@)" Payload

clean:
	rm -rf "$(STAGE)" "$(BUILD)/iOs20sS.dylib" "$(BUILD)/iOs20sSFonts.dylib" "$(BUILD)/iOs20sSAlarm.dylib" "$(BUILD)/iOs20sSAdBlock.dylib" "$(BUILD)/iOs20sSApp" "$(BUILD)/iOs20sSApp.o" "$(PACKAGE)" "$(IPA)" "$(BUILD)/ipa"
