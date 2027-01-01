# PulseNotch. The Mac app lives in macos/ (the website is its own repository, Pulse-notch-site).
# Targets pass through to macos/Makefile, so `make run` works from here.

APP_TARGETS := project build test run stop tools diagnose lint clean signing

.PHONY: help $(APP_TARGETS)

help:
	@$(MAKE) --no-print-directory -C macos help

$(APP_TARGETS):
	@$(MAKE) --no-print-directory -C macos $@
