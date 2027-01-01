# PulseNotch monorepo. The Mac app lives in macos/, the website in web/.
# App targets pass through to macos/Makefile, so `make run` works from here.

APP_TARGETS := project build test run stop tools diagnose lint clean

.PHONY: help $(APP_TARGETS) web-install web-dev web-build web-lint

help:
	@echo "Mac app (macos/):"
	@$(MAKE) --no-print-directory -C macos help
	@echo ""
	@echo "Website (web/):"
	@echo "make web-install  install the website's packages (pnpm)"
	@echo "make web-dev      run the website at http://localhost:3000"
	@echo "make web-build    production build of the website"
	@echo "make web-lint     lint the website"

$(APP_TARGETS):
	@$(MAKE) --no-print-directory -C macos $@

web-install:
	cd web && pnpm install --frozen-lockfile

web-dev:
	cd web && pnpm run dev

web-build:
	cd web && pnpm run build

web-lint:
	cd web && pnpm run lint
