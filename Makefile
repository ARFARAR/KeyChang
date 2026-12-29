# KeyChang build entry points.

.PHONY: app run dist log signing-cert

# The app comes first in this file and is what a bare `make` builds.
.DEFAULT_GOAL := app

# Bundle facts live in Bundle/Info.plist only.
INFO_PLIST := Bundle/Info.plist
APP_NAME := $(shell /usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" $(INFO_PLIST))
BUNDLE_ID := $(shell /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" $(INFO_PLIST))
APP := build/$(APP_NAME).app
# architecture D8: the one identity TCC grants are bound to.
SIGNING_IDENTITY := KeyChang Local Signing
# How far back `make log` reads the app's log.
LOG_WINDOW := 2m
# `make run` polls up to STOP_POLLS times, STOP_POLL_SECONDS apart, for the previous instance to exit.
STOP_POLLS := 50
STOP_POLL_SECONDS := 0.1

# The app icon is derived from its one source, Bundle/AppIcon.svg (a 1024 px square canvas), laid on
# a black plate. The source itself stays transparent: the menu bar draws it as a template image, where
# a plate would be a solid square (architecture D7, D8).
ICON_SVG := Bundle/AppIcon.svg
# Apple's icon grid, 824 px of 1024 with corners of 185.4 px, in the source's viewBox units
# (-12.5 -20 125 125).
ICON_PLATE := <rect x="-0.293" y="-7.793" width="100.586" height="100.586" rx="22.632" fill="\#000"/>
ICON_NAME := $(shell /usr/libexec/PlistBuddy -c "Print :CFBundleIconFile" $(INFO_PLIST))
ICON_PLATED_SVG := build/$(ICON_NAME)-plated.svg
ICON_MASTER := build/$(ICON_NAME)-1024.png
ICONSET := build/$(ICON_NAME).iconset
ICNS := build/$(ICON_NAME).icns
# iconutil's icon set layout: these point sizes, each at 1x and 2x. No 16 and 32: macOS 27 lays images
# of 16 and 32 px on a grey plate of its own, and scales a larger one down as it is (pitfalls K36).
ICON_POINT_SIZES := 128 256 512

# The word data `make app` copies into the bundle (P8): every frequency list of Data/frequency,
# their license, the shipped glossary. The app reads the lists and the glossary at every tap start;
# EngineSetup.listSuffix (Sources/KeyChang/EngineSetup.swift) holds the same suffix and finds the
# lists in Resources by it.
FREQUENCY_DIR := Data/frequency
FREQUENCY_LIST_SUFFIX := _50k.txt
FREQUENCY_LISTS := $(wildcard $(FREQUENCY_DIR)/*$(FREQUENCY_LIST_SUFFIX))
FREQUENCY_LICENSE := $(FREQUENCY_DIR)/LICENSE.md
GLOSSARY := Data/glossary.txt
# D14: Apache 2.0 asks every copy to carry both.
APP_LICENSE := LICENSE NOTICE
# The plate is written in this file, so a change here rebuilds the icon too.
$(ICNS): $(ICON_SVG) Makefile
	rm -rf "$(ICONSET)"
	mkdir -p "$(ICONSET)"
	sed 's|<svg [^>]*>|&$(ICON_PLATE)|' "$(ICON_SVG)" > "$(ICON_PLATED_SVG)"
	@grep -qF '$(ICON_PLATE)' "$(ICON_PLATED_SVG)" || { echo "no <svg> tag in $(ICON_SVG) to lay the plate under" >&2; exit 1; }
	sips -s format png "$(ICON_PLATED_SVG)" --out "$(ICON_MASTER)" > /dev/null
	for s in $(ICON_POINT_SIZES); do \
		sips -z $$s $$s "$(ICON_MASTER)" --out "$(ICONSET)/icon_$${s}x$${s}.png" > /dev/null && \
		sips -z $$((s * 2)) $$((s * 2)) "$(ICON_MASTER)" --out "$(ICONSET)/icon_$${s}x$${s}@2x.png" > /dev/null || exit 1; \
	done
	iconutil -c icns "$(ICONSET)" -o "$(ICNS)"

app: $(ICNS)
	swift build -c release --product $(APP_NAME)
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp "$(INFO_PLIST)" "$(APP)/Contents/Info.plist"
	cp "$(ICNS)" "$(APP)/Contents/Resources/$(ICON_NAME).icns"
	cp "$(ICON_SVG)" "$(APP)/Contents/Resources/$(ICON_NAME)$(suffix $(ICON_SVG))"
	@test -n "$(FREQUENCY_LISTS)" || { echo "no frequency list *$(FREQUENCY_LIST_SUFFIX) in $(FREQUENCY_DIR)" >&2; exit 1; }
	cp $(FREQUENCY_LISTS) "$(FREQUENCY_LICENSE)" "$(GLOSSARY)" $(APP_LICENSE) "$(APP)/Contents/Resources/"
	cp "$$(swift build -c release --show-bin-path)/$(APP_NAME)" "$(APP)/Contents/MacOS/$(APP_NAME)"
	@# The debug map names every object file by its path on this Mac; stripped before the signature.
	strip -S "$(APP)/Contents/MacOS/$(APP_NAME)"
	codesign --force --options runtime --sign "$(SIGNING_IDENTITY)" "$(APP)"
	codesign --verify --strict "$(APP)"

# pkill/pgrep exit 1 when nothing matched: no running instance is fine, any other failure stops.
run: app
	pkill -x "$(APP_NAME)"; test $$? -le 1
	n=0; while pgrep -x "$(APP_NAME)" > /dev/null; do \
		test $$n -lt $(STOP_POLLS) || { echo "$(APP_NAME) is still running; not starting a second one" >&2; exit 1; }; \
		n=$$((n + 1)); sleep $(STOP_POLL_SECONDS); \
	done
	open "$(APP)"

# P13, P22: the beta handed to friends (architecture D8), a disk image to drag the app out of; the
# script checks what it packed.
DIST_VERSION := $(shell /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" $(INFO_PLIST))
DIST_IMAGE := build/$(APP_NAME)-$(DIST_VERSION).dmg

dist: app
	scripts/make-dmg.sh "$(APP)" Bundle/README.txt Bundle/DiskImage.svg "$(DIST_IMAGE)"

log:
	log show --style compact --last $(LOG_WINDOW) --predicate 'subsystem == "$(BUNDLE_ID)"'

signing-cert:
	scripts/make-signing-cert.sh "$(SIGNING_IDENTITY)"

# The author's tests and measurements, not published (D14).
-include dev.mk
