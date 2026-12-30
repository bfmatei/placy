APP := dist/Placy.app
INSTALLED := /Applications/Placy.app
SIGN_IDENTITY ?= -
SIGN_FLAGS :=
SWIFT_FLAGS ?=
# For pipefail, so a failed build still stops make.
SHELL := /bin/bash
# Without Xcode, SwiftPM warns about folders that only Xcode has. Nothing is missing.
HIDE_XCODE_PATHS := 2>&1 | awk '!/ld: warning: search path .*CommandLineTools\/Developer\/.* not found/ { print; fflush() }'
TEST_PLUGINS := $(shell xcode-select -p)/usr/lib/swift/host/plugins/testing
ifneq ($(wildcard $(TEST_PLUGINS)/libTestingMacros.dylib),)
TEST_FLAGS := -Xswiftc -plugin-path -Xswiftc "$(TEST_PLUGINS)"
endif

.PHONY: app test run install release publish artwork

app:
	set -o pipefail; swift build $(SWIFT_FLAGS) -c release -debug-info-format none $(HIDE_XCODE_PATHS)
	plutil -lint Resources/Info.plist
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp Resources/Info.plist "$(APP)/Contents/"
	cp Resources/Placy.icns "$(APP)/Contents/Resources/"
	install -m 755 .build/release/Placy "$(APP)/Contents/MacOS/Placy"
	# The hardened runtime keeps other software from adding code to Placy and using its access.
	codesign --force --options runtime $(SIGN_FLAGS) --sign "$(SIGN_IDENTITY)" "$(APP)"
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

# Signs Placy for other Macs, has Apple check it, and packs it. The README explains the setup.
release: SIGN_IDENTITY = Developer ID Application
release: SIGN_FLAGS = --timestamp
release: app
	rm -f dist/Placy.zip
	ditto -c -k --keepParent "$(APP)" .build/Placy.zip
	xcrun notarytool submit .build/Placy.zip --keychain-profile notary --wait
	# Fails if Apple didn't accept the app, so nothing gets packed.
	xcrun stapler staple "$(APP)"
	syspolicy_check distribution "$(APP)"
	# File attributes would become ._ files here. Some unzip tools leave those in the app, which breaks
	# its signature.
	ditto -c -k --norsrc --keepParent "$(APP)" dist/Placy.zip

# Publishes the version in Info.plist: first the GitHub release, then the Homebrew cask.
publish: VERSION = $(shell plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
publish: TAP = .build/homebrew-tap
publish:
	@git fetch --quiet origin main
	@test -z "$$(git status --porcelain)" && test "$$(git rev-parse HEAD)" = "$$(git rev-parse FETCH_HEAD)" || \
		{ echo "Commit and push to main first, so the release matches the code on GitHub."; exit 1; }
	@! gh release view "v$(VERSION)" >/dev/null 2>&1 || \
		{ echo "$(VERSION) is already out. Raise both version numbers in Resources/Info.plist first."; exit 1; }
	# Comes first, so a problem with the tap shows up before anything is public.
	rm -rf "$(TAP)"
	gh repo clone bfmatei/homebrew-tap "$(TAP)" -- --quiet --depth 1
	$(MAKE) release
	gh release create "v$(VERSION)" dist/Placy.zip --target "$$(git rev-parse HEAD)" \
		--title "Placy $(VERSION)" --generate-notes --notes "$$NOTES"
	sed -E -i.old -e 's/^(  version ).*/\1"$(VERSION)"/' \
		-e "s/^(  sha256 ).*/\1\"$$(shasum -a 256 dist/Placy.zip | cut -d ' ' -f 1)\"/" "$(TAP)/Casks/placy.rb"
	git -C "$(TAP)" commit --quiet --all --message "Update Placy to $(VERSION)"
	git -C "$(TAP)" push --quiet

artwork:
	mkdir -p .build
	swiftc -parse-as-library Sources/PlacyCore/*.swift Tools/Artwork.swift -o .build/Artwork
	.build/Artwork
	iconutil -c icns .build/Placy.iconset -o Resources/Placy.icns
