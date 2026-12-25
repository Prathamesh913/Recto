# Recto — developer entry points.
#
# The app target is cross-compiled for iOS with xtool (SwiftUI, UIKit and
# Readium cannot build on the Linux host). All platform-agnostic logic lives
# in Packages/RectoCore and Packages/RectoData and is covered by host tests.
# CBZ size reduction is implemented in Blood (Blood/CbzShrink) and linked into
# the app as a static library built below.

APP_NAME      := Recto
UDID          ?=
BLOOD          ?= $(shell command -v blood 2>/dev/null || echo "$(HOME)/.blood/bin/blood")
BLOOD_SOURCES  := $(wildcard Blood/CbzShrink/*.blood) Blood/CbzShrink/package.blood Blood/CbzShrink/package.lock
BLOOD_IOS_LIB  := Blood/build/ios/libcbz_shrink.a
WEB_WASM        := Web/cbz_shrink.wasm

.PHONY: help test blood-test blood-ios blood-web web-test web-serve build ipa publish-ipa run install clean

help:
	@echo "make test     run Blood, Web, RectoCore and RectoData tests on the host"
	@echo "make blood-test  run the Blood CBZ shrinker tests"
	@echo "make blood-ios    build the iOS arm64 Blood static library"
	@echo "make blood-web    build the WebAssembly Blood module for Web/"
	@echo "make web-test     run the Web helper and WebAssembly tests"
	@echo "make web-serve    serve Web/ on http://localhost:4173"
	@echo "make build    build the iOS app bundle with xtool"
	@echo "make ipa      build unsigned release IPA for FlareStore/AltStore"
	@echo "make publish-ipa  build release IPA and publish to GitHub + FlareStore source"
	@echo "make run      build, install and launch on the connected iPhone"
	@echo "make install  sign and install the built bundle"
	@echo "make clean    remove local build products"

test: blood-test web-test
	swift test --package-path Packages/RectoCore
	swift test --package-path Packages/RectoData

blood-test:
	cd Blood/CbzShrink && "$(BLOOD)" check
	cd Blood/CbzShrink && "$(BLOOD)" test

blood-ios: $(BLOOD_IOS_LIB)

$(BLOOD_IOS_LIB): $(BLOOD_SOURCES) tools/build-blood-ios.sh tools/blood/libtool-shim.sh
	BLOOD="$(BLOOD)" ./tools/build-blood-ios.sh

blood-web: $(WEB_WASM)

web-build: blood-web

$(WEB_WASM): $(BLOOD_SOURCES) tools/build-blood-web.sh
	BLOOD="$(BLOOD)" ./tools/build-blood-web.sh

web-test: web-build
	node --test Web/tests/*.test.mjs

web-serve: web-build
	python3 -m http.server 4173 --directory Web

build: blood-ios
	xtool dev build

ipa: blood-ios
	xtool dev build -c release --ipa

publish-ipa: blood-ios
	node tools/publish-ipa.mjs

run: blood-ios
	xtool dev run --usb $(if $(UDID),--udid $(UDID),)

install: blood-ios
	xtool dev build --sign
	xtool install --usb $(if $(UDID),--udid $(UDID),) xtool/$(APP_NAME).app

clean:
	rm -rf .build xtool Blood/build Web/cbz_shrink.wasm
	rm -rf Packages/RectoCore/.build Packages/RectoData/.build
