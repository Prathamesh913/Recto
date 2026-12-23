# Recto — developer entry points.
#
# The app target is cross-compiled for iOS with xtool (SwiftUI, UIKit and
# Readium cannot build on the Linux host). All platform-agnostic logic lives
# in Packages/RectoCore and Packages/RectoData and is covered by host tests.

APP_NAME      := Recto
UDID          ?=

.PHONY: help test build ipa publish-ipa run install clean

help:
	@echo "make test     run RectoCore and RectoData unit tests on the host"
	@echo "make build    build the iOS app bundle with xtool"
	@echo "make ipa      build unsigned release IPA for FlareStore/AltStore"
	@echo "make publish-ipa  build release IPA and publish to GitHub + FlareStore source"
	@echo "make run      build, install and launch on the connected iPhone"
	@echo "make install  sign and install the built bundle"
	@echo "make clean    remove local build products"

test:
	swift test --package-path Packages/RectoCore
	swift test --package-path Packages/RectoData

build:
	xtool dev build

ipa:
	xtool dev build -c release --ipa

publish-ipa:
	node tools/publish-ipa.mjs

run:
	xtool dev run --usb $(if $(UDID),--udid $(UDID),)

install:
	xtool dev build --sign
	xtool install --usb $(if $(UDID),--udid $(UDID),) xtool/$(APP_NAME).app

clean:
	rm -rf .build xtool
	rm -rf Packages/RectoCore/.build Packages/RectoData/.build
