# Slate Desktop Build & Run Makefile
# Usage:
#   make run       - Run in debug mode (supports 'r' hot reload / 'R' hot restart)
#   make macOS     - Build Apple Silicon (M-series) .app and .dmg into dist/
#   make windows   - Build Windows x86_64 release bundle & portable .zip into dist/
#   make analyze   - Run flutter analyze
#   make test      - Run flutter test
#   make clean     - Clean Flutter build cache and dist/

ifeq ($(OS),Windows_NT)
SHELL := C:/Program Files/Git/bin/sh.exe
endif

APP_NAME    := Slate
BINARY_NAME := slate
VERSION     := $(shell sed -n 's/^version:[[:space:]]*\([^+[:space:]]*\).*/\1/p' pubspec.yaml)
DIST_DIR    := dist

WIN_REMOTE_HOST ?= seahi@win10pve.tailnet.internal
WIN_REMOTE_DIR  ?= C:/Workspace/Slate
WIN_REMOTE_BASH ?= C:/Program Files/Git/bin/bash.exe

UNAME_S     := $(shell uname -s 2>/dev/null || echo Windows)
UNAME_M     := $(shell uname -m 2>/dev/null || echo x86_64)

MACOS_APP_SRC := build/macos/Build/Products/Release/$(BINARY_NAME).app
MACOS_APP_OUT := $(DIST_DIR)/$(APP_NAME).app
MACOS_DMG_OUT := $(DIST_DIR)/$(APP_NAME)-$(VERSION)-macos-arm64.dmg
DMG_STAGING   := $(DIST_DIR)/.dmg_staging

WIN_BUILD_DIR := build/windows/x64/runner/Release
WIN_STAGE_DIR := $(DIST_DIR)/$(APP_NAME)-$(VERSION)-windows-x86_64
WIN_ZIP_OUT   := $(DIST_DIR)/$(APP_NAME)-$(VERSION)-windows-x86_64-portable.zip

.PHONY: help run macOS macos windows analyze test clean

help:
	@echo "Slate $(VERSION) Makefile targets:"
	@echo "  make run       - Debug mode with hot reload (r) / hot restart (R)"
	@echo "  make macOS     - Build Apple Silicon (arm64) .app and .dmg -> $(DIST_DIR)/"
	@echo "  make windows   - Build Windows x86_64 portable bundle (.zip) -> $(DIST_DIR)/"
	@echo "  make analyze   - Run flutter analyze"
	@echo "  make test      - Run flutter test"
	@echo "  make clean     - Clean build/ and $(DIST_DIR)/"

# -----------------------------------------------------------------------------
# 3. Debug Run (interactive terminal: press 'r' to hot reload, 'R' to hot restart)
# -----------------------------------------------------------------------------
run:
	@flutter pub get
ifeq ($(UNAME_S),Darwin)
	@flutter run -d macos --debug
else ifneq (,$(findstring MINGW,$(UNAME_S))$(findstring MSYS,$(UNAME_S))$(findstring CYGWIN,$(UNAME_S))$(findstring Windows,$(UNAME_S)))
	@flutter run -d windows --debug
else
	@flutter run -d linux --debug
endif

# -----------------------------------------------------------------------------
# 2. macOS Apple Silicon (M-series / arm64) .app & .dmg
# -----------------------------------------------------------------------------
macos: macOS

macOS:
ifneq ($(UNAME_S),Darwin)
	@echo "Error: 'make macOS' must be executed on macOS."
	@exit 1
endif
	@if [ "$(UNAME_M)" != "arm64" ]; then \
		echo "Warning: current host arch is '$(UNAME_M)', not Apple Silicon (arm64)."; \
	fi
	@echo "==> [1/3] Fetching dependencies & building macOS release (arm64)..."
	@flutter pub get
	@flutter build macos --release
	@echo "==> [2/3] Copying .app bundle to $(MACOS_APP_OUT)..."
	@mkdir -p "$(DIST_DIR)"
	@rm -rf "$(MACOS_APP_OUT)" "$(DMG_STAGING)" "$(MACOS_DMG_OUT)"
	@cp -R "$(MACOS_APP_SRC)" "$(MACOS_APP_OUT)"
	@echo "==> [3/3] Packaging $(MACOS_DMG_OUT)..."
	@mkdir -p "$(DMG_STAGING)"
	@cp -R "$(MACOS_APP_OUT)" "$(DMG_STAGING)/$(APP_NAME).app"
	@ln -s /Applications "$(DMG_STAGING)/Applications"
	@hdiutil create \
		-volname "$(APP_NAME)" \
		-srcfolder "$(DMG_STAGING)" \
		-ov \
		-format UDZO \
		"$(MACOS_DMG_OUT)"
	@rm -rf "$(DMG_STAGING)"
	@echo "Done:"
	@echo "  APP: $(MACOS_APP_OUT)"
	@echo "  DMG: $(MACOS_DMG_OUT)"

# -----------------------------------------------------------------------------
# 1. Windows x86_64 Release Bundle & Portable ZIP
#    Note: Flutter Windows builds emit slate.exe + DLLs + data/ (not a single .exe).
#    Packaging as a portable .zip works out of the box with Slate Portable Mode.
# -----------------------------------------------------------------------------
windows:
ifneq (,$(filter $(UNAME_S),Darwin Linux))
	@echo "==> [1/4] Packing source & syncing to $(WIN_REMOTE_HOST):$(WIN_REMOTE_DIR)..."
	@mkdir -p "$(DIST_DIR)"
	@rm -f "$(DIST_DIR)/.src_sync.tar.gz" "$(WIN_ZIP_OUT)"
	@COPYFILE_DISABLE=1 tar --no-xattrs --exclude='./build' --exclude='./.dart_tool' --exclude='./dist' --exclude='./.git' --exclude='./macos/Pods' --exclude='./macos/Flutter/ephemeral' --exclude='./windows/flutter/ephemeral' --exclude='./linux/flutter/ephemeral' --exclude='*/.DS_Store' -czf "$(DIST_DIR)/.src_sync.tar.gz" .
	@scp -q "$(DIST_DIR)/.src_sync.tar.gz" "$(WIN_REMOTE_HOST):C:/Temp/slate_src.tar.gz"
	@rm -f "$(DIST_DIR)/.src_sync.tar.gz"
	@echo "==> [2/4] Extracting source on Windows (keeping build cache)..."
	@ssh "$(WIN_REMOTE_HOST)" "\"$(WIN_REMOTE_BASH)\" -lc \"mkdir -p '$(WIN_REMOTE_DIR)' && cd '$(WIN_REMOTE_DIR)' && rm -rf lib test windows packages && tar -xzf /c/Temp/slate_src.tar.gz && rm -f /c/Temp/slate_src.tar.gz\""
	@echo "==> [3/4] Running 'make windows' on $(WIN_REMOTE_HOST)..."
	@ssh "$(WIN_REMOTE_HOST)" "\"$(WIN_REMOTE_BASH)\" -lc \"cd '$(WIN_REMOTE_DIR)' && make windows VERSION=$(VERSION)\""
	@echo "==> [4/4] Copying $(WIN_ZIP_OUT) back to local $(DIST_DIR)/..."
	@scp -q "$(WIN_REMOTE_HOST):$(WIN_REMOTE_DIR)/$(WIN_ZIP_OUT)" "$(WIN_ZIP_OUT)"
	@echo "Done:"
	@echo "  ZIP: $(WIN_ZIP_OUT)"
else
	@echo "==> [1/3] Fetching dependencies & building Windows x86_64 release..."
	@flutter pub get
	@flutter build windows --release
	@echo "==> [2/3] Staging portable bundle at $(WIN_STAGE_DIR)..."
	@mkdir -p "$(DIST_DIR)"
	@rm -rf "$(WIN_STAGE_DIR)" "$(WIN_ZIP_OUT)"
	@mkdir -p "$(WIN_STAGE_DIR)"
	@cp -R "$(WIN_BUILD_DIR)/." "$(WIN_STAGE_DIR)/"
	@echo "==> [3/3] Compressing portable package to $(WIN_ZIP_OUT)..."
	@powershell -NoProfile -Command "Compress-Archive -Path '$(WIN_STAGE_DIR)/*' -DestinationPath '$(WIN_ZIP_OUT)' -Force"
	@echo "Done:"
	@echo "  DIR: $(WIN_STAGE_DIR)"
	@echo "  ZIP: $(WIN_ZIP_OUT)"
endif

analyze:
	@flutter analyze

test:
	@flutter test

clean:
	@flutter clean
	@rm -rf "$(DIST_DIR)"
