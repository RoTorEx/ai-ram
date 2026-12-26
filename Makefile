.PHONY: build test check app install-local reinstall clean

SCRATCH_DIR ?= $(CURDIR)/.build
VERSION ?= 0.5.0
INSTALL_DIR ?= /Applications

build:
	swift build --scratch-path "$(SCRATCH_DIR)"

test:
	swift test --scratch-path "$(SCRATCH_DIR)"

check: build test

app:
	chmod +x scripts/bundle-app.sh
	BUILD_DIR="$(SCRATCH_DIR)" VERSION="$(VERSION)" ./scripts/bundle-app.sh

install-local: app
	mkdir -p "$(INSTALL_DIR)" "$$HOME/.local/bin"
	rm -rf "$(INSTALL_DIR)/AI RAM.app"
	ditto "dist.noindex/AI RAM.app" "$(INSTALL_DIR)/AI RAM.app"
	codesign --verify --deep --strict "$(INSTALL_DIR)/AI RAM.app"
	ln -sf "$(INSTALL_DIR)/AI RAM.app/Contents/MacOS/ai-ram" "$$HOME/.local/bin/ai-ram"
	@echo "Installed $(INSTALL_DIR)/AI RAM.app"
	@echo "Linked CLI: $$HOME/.local/bin/ai-ram -> $(INSTALL_DIR)/AI RAM.app/Contents/MacOS/ai-ram"

reinstall: check install-local

clean:
	rm -rf "$(SCRATCH_DIR)" dist.noindex
