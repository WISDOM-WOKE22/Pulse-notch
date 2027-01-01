# PulseNotch build commands. Uses the full Xcode even if xcode-select points at the Command Line Tools.
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
KIT := Packages/PulseNotchKit
BUILD := build
APP := $(BUILD)/Build/Products/Debug/PulseNotch.app

.PHONY: help project build test run stop tools diagnose clean lint

help:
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
	@command -v swift-format >/dev/null && swift-format lint --recursive App $(KIT)/Sources $(KIT)/Tests || echo "swift-format not found (ships with Xcode 16+: xcrun swift-format)"

clean:
	rm -rf $(BUILD) $(KIT)/.build PulseNotch.xcodeproj
