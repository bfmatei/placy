APP := dist/Placy.app
INSTALLED := /Applications/Placy.app
SIGN_IDENTITY ?= -
SWIFT_FLAGS ?=
# For pipefail, so a failed build still stops make.
SHELL := /bin/bash
# Without Xcode, SwiftPM warns about folders that only Xcode has. Nothing is missing.
HIDE_XCODE_PATHS := 2>&1 | awk '!/ld: warning: search path .*CommandLineTools\/Developer\/.* not found/ { print; fflush() }'
TEST_PLUGINS := $(shell xcode-select -p)/usr/lib/swift/host/plugins/testing
ifneq ($(wildcard $(TEST_PLUGINS)/libTestingMacros.dylib),)
TEST_FLAGS := -Xswiftc -plugin-path -Xswiftc "$(TEST_PLUGINS)"
endif

.PHONY: app test run install artwork

app:
	set -o pipefail; swift build $(SWIFT_FLAGS) -c release -debug-info-format none $(HIDE_XCODE_PATHS)
	plutil -lint Resources/Info.plist
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp Resources/Info.plist "$(APP)/Contents/"
	cp Resources/Placy.icns "$(APP)/Contents/Resources/"
	install -m 755 .build/release/Placy "$(APP)/Contents/MacOS/Placy"
	codesign --force --sign "$(SIGN_IDENTITY)" "$(APP)"
	codesign --verify --strict --verbose "$(APP)"
	# A new bundle date makes macOS reload the icon instead of using its cache.
	touch "$(APP)"

test:
	set -o pipefail; swift test $(SWIFT_FLAGS) $(TEST_FLAGS) $(HIDE_XCODE_PATHS)

run: app
	open "$(APP)"

# Replaces the installed copy, and restarts Placy if it was running.
install: app
	set -e; \
	if pkill -x Placy; then \
		running=1; \
		while pgrep -x Placy >/dev/null; do sleep 0.1; done; \
	fi; \
	rm -rf "$(INSTALLED)"; \
	ditto "$(APP)" "$(INSTALLED)"; \
	if [ -n "$$running" ]; then open "$(INSTALLED)"; fi

artwork:
	mkdir -p .build
	swiftc -parse-as-library Sources/PlacyCore/*.swift Tools/Artwork.swift -o .build/Artwork
	.build/Artwork
	iconutil -c icns .build/Placy.iconset -o Resources/Placy.icns
