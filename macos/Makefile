# PulseNotch build commands. Uses the full Xcode even if xcode-select points at the Command Line Tools.
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
KIT := Packages/PulseNotchKit
BUILD := build
APP := $(BUILD)/Build/Products/Debug/PulseNotch.app

.PHONY: help project build test run stop tools diagnose clean lint signing

help:
	@echo "make signing   one-time: a stable signing identity so macOS keeps permissions across builds"
	@echo "make project   generate PulseNotch.xcodeproj from project.yml"
	@echo "make build     build the app (Debug)"
	@echo "make test      run all package tests"
	@echo "make run       build and launch the app"
	@echo "make stop      quit the running app"
	@echo "make tools     build pulsenotch-hook, pn, pulsenotch-mcp, pn-diagnose"
	@echo "make diagnose  run the hardware trial runs (S05/S06)"
	@echo "make lint      swift-format lint, if installed"
	@echo "make clean     remove build output and the generated project"

project:
	xcodegen generate --quiet

build: project
	xcodebuild -project PulseNotch.xcodeproj -scheme PulseNotch -configuration Debug \
	  -derivedDataPath $(BUILD) -destination 'platform=macOS' build -quiet
	@codesign -d -r- $(APP) 2>&1 | grep -q 'certificate' && echo "Signed with a stable identity: permissions are kept across builds." \
	  || echo "Note: ad-hoc signed, so macOS asks for permissions again after each rebuild. Run 'make signing' once to fix that."

signing:
	@scripts/setup-signing.sh

test:
	swift test --package-path $(KIT)

run: build stop
	open $(APP)

stop:
	-@pkill -x PulseNotch || true

tools:
	swift build --package-path $(KIT) -c release --product pulsenotch-hook
	swift build --package-path $(KIT) -c release --product pn
	swift build --package-path $(KIT) -c release --product pulsenotch-mcp
	swift build --package-path $(KIT) --product pn-diagnose

diagnose:
	swift build --package-path $(KIT) --product pn-diagnose
	$(KIT)/.build/debug/pn-diagnose

lint:
	@xcrun --find swift-format >/dev/null 2>&1 && xcrun swift-format lint --recursive App $(KIT)/Sources $(KIT)/Tests || echo "swift-format not found (it ships with Xcode 16 and later)"

clean:
	rm -rf $(BUILD) $(KIT)/.build PulseNotch.xcodeproj
