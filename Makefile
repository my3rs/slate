# ==============================================================================
# Slate - 面向课堂教学的本地优先白板与思维导图工具 (纯 Flutter / Dart)
# 构建、调试、测试、GitHub Actions 远程编译与发布、一键安装 Makefile
# ==============================================================================

export PATH := /opt/homebrew/bin:/usr/local/bin:$(PATH)

ifeq ($(OS),Windows_NT)
SHELL := C:/Program Files/Git/bin/sh.exe
endif

APP_NAME          := Slate
BINARY_NAME       := slate
BUNDLE_ID         := com.example.slate
DIST_DIR          := dist
GH_WORKFLOW       := release.yml
LIMIT             ?= 20

VERSION           ?= $(shell sed -n 's/^version:[[:space:]]*\([^+[:space:]]*\).*/\1/p' pubspec.yaml)
BUILD_NAME         = $(firstword $(subst -, ,$(VERSION)))

MACOS_APP_SRC     := build/macos/Build/Products/Release/$(BINARY_NAME).app
MACOS_APP_OUT     := $(DIST_DIR)/$(APP_NAME).app
MACOS_INSTALL_APP ?= /Applications/$(APP_NAME).app
MACOS_DMG_OUT      = $(DIST_DIR)/$(APP_NAME)-$(VERSION)-macos-arm64.dmg
DMG_STAGING       := $(DIST_DIR)/.dmg_staging

WIN_BUILD_DIR     := build/windows/x64/runner/Release
WIN_STAGE_DIR      = $(DIST_DIR)/$(APP_NAME)-$(VERSION)-windows-x86_64
WIN_ZIP_OUT        = $(DIST_DIR)/$(APP_NAME)-$(VERSION)-windows-x86_64-portable.zip

# 平台与架构自动检测
UNAME_S := $(shell uname -s 2>/dev/null || echo unknown)
UNAME_M := $(shell uname -m 2>/dev/null || echo unknown)
NCPU    := $(shell sysctl -n hw.ncpu 2>/dev/null || nproc 2>/dev/null || echo 4)

ifeq ($(OS),Windows_NT)
  DETECTED_OS := windows
  ifeq ($(PROCESSOR_ARCHITECTURE),ARM64)
    DETECTED_ARCH := arm64
  else
    DETECTED_ARCH := x64
  endif
else ifeq ($(UNAME_S),Darwin)
  DETECTED_OS := macos
  DETECTED_ARCH := $(UNAME_M)
else ifeq ($(UNAME_S),Linux)
  DETECTED_OS := linux
  ifeq ($(UNAME_M),x86_64)
    DETECTED_ARCH := x64
  else ifeq ($(UNAME_M),aarch64)
    DETECTED_ARCH := arm64
  else
    DETECTED_ARCH := $(UNAME_M)
  endif
else ifneq (,$(findstring MINGW,$(UNAME_S))$(findstring MSYS,$(UNAME_S))$(findstring CYGWIN,$(UNAME_S)))
  DETECTED_OS := windows
  DETECTED_ARCH := x64
else
  DETECTED_OS := unknown
  DETECTED_ARCH := $(UNAME_M)
endif

PLATFORM ?= $(DETECTED_OS)

# 终端输出颜色
COLOR_RESET := \033[0m
COLOR_INFO  := \033[36m
COLOR_OK    := \033[32m
COLOR_WARN  := \033[33m
COLOR_ERR   := \033[31m

.PHONY: help all dev dev-macos dev-windows run analyze test \
        build build-macos build-windows dmg macOS macos windows \
        install install-release release ci-build ci-status ci-download clean

## help: 显示所有可用的 make 目标和说明
help:
	@echo "$(COLOR_INFO)$(APP_NAME) 构建与发布系统 (纯 Flutter / Dart, 当前检测: $(PLATFORM) / $(DETECTED_ARCH))$(COLOR_RESET)"
	@echo ""
	@echo "用法:"
	@echo "  make <目标> [参数=值]"
	@echo ""
	@echo "开发与测试:"
	@echo "  $(COLOR_OK)make dev$(COLOR_RESET)              启动当前平台极速 JIT 调试模式 (支持按 'r' 热重载 / 'R' 热重启)"
	@echo "  $(COLOR_OK)make dev-macos$(COLOR_RESET)        启动 macOS JIT 调试模式"
	@echo "  $(COLOR_OK)make dev-windows$(COLOR_RESET)      启动 Windows JIT 调试模式"
	@echo "  $(COLOR_OK)make analyze$(COLOR_RESET)          运行 Flutter/Dart 静态代码分析"
	@echo "  $(COLOR_OK)make test$(COLOR_RESET)             并行运行静态分析与多核单元测试 (并发核数: $(NCPU))"
	@echo ""
	@echo "GitHub Actions 远程编译与发布 (基于 gh CLI，无需本地编译):"
	@echo "  $(COLOR_OK)make release$(COLOR_RESET)          打标并推送触发 Actions 编译发布 (默认 patch 递增，支持 patch|minor|major 或 VERSION=x.y.z)"
	@echo "                        可选: DRY_RUN=1 (演练) / SKIP_TEST=1 (跳过测试) / NO_WATCH=1 (不等待 Actions)"
	@echo "  $(COLOR_OK)make release list$(COLOR_RESET)     列出 GitHub 远程 Release 列表 (可选: LIMIT=20)"
	@echo "  $(COLOR_OK)make ci-build$(COLOR_RESET)         通过 GitHub Actions 远程编译 macOS DMG 与 Windows ZIP (不发布 Release，可选 VERSION=x.y.z / NO_WATCH=1)"
	@echo "  $(COLOR_OK)make ci-status$(COLOR_RESET)        查看最近的 GitHub Actions 构建任务状态 (可选: LIMIT=20)"
	@echo "  $(COLOR_OK)make ci-download$(COLOR_RESET)      下载 GitHub Actions 构建产物到 $(DIST_DIR)/ (可选: RUN_ID=<id>)"
	@echo "  $(COLOR_OK)make install-release$(COLOR_RESET)  从 GitHub Release 下载 macOS DMG、校验 SHA256 并安装到 $(MACOS_INSTALL_APP)"
	@echo "                        可选: VERSION=x.y.z / DRY_RUN=1 / SKIP_VERIFY=1 / NO_OPEN=1"
	@echo ""
	@echo "本地构建与安装 (CI 内部复用或离线本地使用):"
	@echo "  $(COLOR_OK)make build$(COLOR_RESET)            自动检测当前平台并本地编译 Release 应用"
	@echo "  $(COLOR_OK)make build-macos$(COLOR_RESET)      本地编译 macOS arm64 Release .app"
	@echo "  $(COLOR_OK)make dmg$(COLOR_RESET)              本地编译并打包 macOS arm64 安装镜像 (.dmg) -> $(DIST_DIR)/ (别名: make macOS)"
	@echo "  $(COLOR_OK)make build-windows$(COLOR_RESET)    本地编译 Windows x64 Release 应用"
	@echo "  $(COLOR_OK)make windows$(COLOR_RESET)          本地编译并打包 Windows x64 便携版 (.zip) -> $(DIST_DIR)/"
	@echo "  $(COLOR_OK)make install$(COLOR_RESET)          本地编译 macOS Release 并安装到 $(MACOS_INSTALL_APP)"
	@echo "  $(COLOR_OK)make run$(COLOR_RESET)              本地编译并启动 macOS Release 客户端"
	@echo "  $(COLOR_OK)make clean$(COLOR_RESET)            清理构建产物与历史缓存 ($(DIST_DIR)/、build/、.dart_tool/flutter_build)"
	@echo ""

all: build

# ==============================================================================
# 开发与测试
# ==============================================================================

## dev: 自动检测当前平台并启动 Flutter 调试模式
dev:
ifeq ($(PLATFORM),macos)
	@$(MAKE) --no-print-directory dev-macos
else ifeq ($(PLATFORM),windows)
	@$(MAKE) --no-print-directory dev-windows
else
	@echo "$(COLOR_ERR)✗ 不支持的开发平台: $(PLATFORM) (uname: $(UNAME_S))$(COLOR_RESET)" >&2
	@exit 1
endif

## dev-macos: 启动 Flutter macOS 调试模式 (极速 JIT, 支持按 'r' 热重载, 按 'R' 热重启)
dev-macos:
	@echo "$(COLOR_INFO)启动 Flutter macOS 调试模式...$(COLOR_RESET)"
	@echo "$(COLOR_WARN)💡 调试贴士: 在终端按 'r' 键热重载, 按 'R' 键热重启, 按 'q' 退出$(COLOR_RESET)"
	@[ -f .dart_tool/package_config.json ] || flutter pub get
	@flutter run -d macos --dart-define=APP_VERSION="$(VERSION)-dev"

## dev-windows: 启动 Flutter Windows 调试模式
dev-windows:
	@echo "$(COLOR_INFO)启动 Flutter Windows 调试模式...$(COLOR_RESET)"
	@echo "$(COLOR_WARN)💡 调试贴士: 在终端按 'r' 键热重载, 按 'R' 键热重启, 按 'q' 退出$(COLOR_RESET)"
	@[ -f .dart_tool/package_config.json ] || flutter pub get
	@flutter run -d windows --dart-define=APP_VERSION="$(VERSION)-dev"

## analyze: 运行 Flutter/Dart 静态代码分析
analyze:
	@echo "$(COLOR_INFO)运行静态代码分析...$(COLOR_RESET)"
	@[ -f .dart_tool/package_config.json ] || flutter pub get
	@if command -v dart >/dev/null 2>&1; then dart analyze; else flutter analyze --no-pub; fi

## test: 并行运行静态分析与多核单元测试
test:
	@echo "$(COLOR_INFO)并行运行 Flutter 静态分析与多核单元测试 (并发核数: $(NCPU))...$(COLOR_RESET)"
	@set -e; \
		[ -f .dart_tool/package_config.json ] || flutter pub get; \
		ANALYZE_LOG=$$(mktemp); \
		((if command -v dart >/dev/null 2>&1; then dart analyze; else flutter analyze --no-pub; fi) >"$$ANALYZE_LOG" 2>&1; echo $$? >"$$ANALYZE_LOG.code") & \
		ANALYZE_PID=$$!; \
		TEST_CODE=0; \
		flutter test --no-pub --concurrency=$(NCPU) || TEST_CODE=$$?; \
		wait $$ANALYZE_PID || true; \
		ANALYZE_CODE=$$(cat "$$ANALYZE_LOG.code" 2>/dev/null || echo 1); \
		cat "$$ANALYZE_LOG"; \
		rm -f "$$ANALYZE_LOG" "$$ANALYZE_LOG.code"; \
		if [ "$$ANALYZE_CODE" -ne 0 ] || [ "$$TEST_CODE" -ne 0 ]; then \
			exit 1; \
		fi; \
		echo "$(COLOR_OK)✓ 静态分析与单元测试全部通过$(COLOR_RESET)"

# ==============================================================================
# GitHub Actions 远程编译、发布与安装 (使用 gh CLI)
# ==============================================================================

ifeq (release,$(firstword $(MAKECMDGOALS)))
  RELEASE_SUBCMD := $(word 2,$(MAKECMDGOALS))
  ifneq (,$(filter $(RELEASE_SUBCMD),list patch minor major))
    RELEASE_CMD := $(RELEASE_SUBCMD)
    .PHONY: $(RELEASE_SUBCMD)
    $(RELEASE_SUBCMD):
	@:
  endif
endif

## release: 通过 GitHub Actions 一键发布新版本或列出远程 Release (make release [patch|minor|major|list] [VERSION=x.y.z])
release:
ifeq ($(RELEASE_CMD),list)
	@command -v gh >/dev/null 2>&1 || { echo "$(COLOR_ERR)✗ 未找到 gh 命令，请先安装 GitHub CLI$(COLOR_RESET)" >&2; exit 1; }
	@gh release list --limit $(LIMIT)
else
	@set -euo pipefail; \
		command -v gh >/dev/null 2>&1 || { echo "$(COLOR_ERR)✗ 未找到 gh 命令，请先安装 GitHub CLI$(COLOR_RESET)" >&2; exit 1; }; \
		if [ "$(DRY_RUN)" != "1" ] && [ -n "$$(git status --porcelain)" ]; then \
			echo "$(COLOR_ERR)✗ 工作区存在未提交的更改，请先提交或暂存后再发版$(COLOR_RESET)" >&2; \
			git status -sb >&2; \
			exit 1; \
		fi; \
		git fetch --tags --quiet 2>/dev/null || true; \
		BUMP="$(if $(RELEASE_CMD),$(RELEASE_CMD),patch)"; \
		EXPLICIT_VER="$(if $(filter command line environment,$(origin VERSION)),$(VERSION),)"; \
		eval "$$(python3 -c 'import re, subprocess, sys; \
			text = open("pubspec.yaml", encoding="utf-8").read(); \
			m = re.search(r"^version:\s*(\d+)\.(\d+)\.(\d+)(?:\+(\d+))?", text, re.M); \
			pub_ver = (int(m.group(1)), int(m.group(2)), int(m.group(3))) if m else (0, 0, 0); \
			pub_build = int(m.group(4)) if (m and m.group(4)) else 0; \
			tags = subprocess.check_output(["git", "tag", "-l", "v*"], text=True).splitlines(); \
			tag_vers = [tuple(map(int, tm.groups())) for t in tags for tm in [re.fullmatch(r"v(\d+)\.(\d+)\.(\d+)", t.strip())] if tm]; \
			base = max([pub_ver] + tag_vers); \
			explicit = sys.argv[1].strip().lstrip("v"); \
			bump = sys.argv[2]; \
			explicit and not re.fullmatch(r"(\d+)\.(\d+)\.(\d+)(?:-[0-9A-Za-z.-]+)?", explicit) and sys.exit("非法版本号: " + explicit); \
			next_ver = explicit if explicit else (f"{base[0]+1}.0.0" if bump == "major" else (f"{base[0]}.{base[1]+1}.0" if bump == "minor" else f"{base[0]}.{base[1]}.{base[2]+1}")); \
			print(f"BASE_VER={base[0]}.{base[1]}.{base[2]}"); \
			print(f"NEXT_VER={next_ver}"); \
			print(f"NEXT_BUILD={pub_build + 1}") \
		' "$$EXPLICIT_VER" "$$BUMP")"; \
		TAG="v$$NEXT_VER"; \
		echo "$(COLOR_INFO)当前基准版本: v$$BASE_VER -> 目标发布版本: $$TAG (build +$$NEXT_BUILD)$(COLOR_RESET)"; \
		if git rev-parse -q --verify "refs/tags/$$TAG" >/dev/null 2>&1; then \
			echo "$(COLOR_ERR)✗ 本地已存在 Tag: $$TAG$(COLOR_RESET)" >&2; \
			exit 1; \
		fi; \
		if gh release view "$$TAG" >/dev/null 2>&1; then \
			echo "$(COLOR_ERR)✗ GitHub 远程已存在 Release: $$TAG$(COLOR_RESET)" >&2; \
			exit 1; \
		fi; \
		if [ "$(DRY_RUN)" = "1" ]; then \
			echo "$(COLOR_WARN)[DRY-RUN] 将执行以下步骤 (未实际修改):$(COLOR_RESET)"; \
			echo "  1. 运行静态分析与单元测试 (SKIP_TEST=$(SKIP_TEST))"; \
			echo "  2. 更新 pubspec.yaml version -> $$NEXT_VER+$$NEXT_BUILD"; \
			echo "  3. 提交 chore(release): $$TAG 并创建注释标签 $$TAG"; \
			echo "  4. 推送分支与标签到 origin，由 GitHub Actions ($(GH_WORKFLOW)) 编译 macOS DMG 与 Windows ZIP 并发布 Release"; \
			exit 0; \
		fi; \
		if [ "$(SKIP_TEST)" != "1" ]; then \
			$(MAKE) --no-print-directory test; \
		else \
			echo "$(COLOR_WARN)⚠️ 已跳过本地测试 (SKIP_TEST=1)$(COLOR_RESET)"; \
		fi; \
		python3 -c 'import re, sys; \
			p = "pubspec.yaml"; \
			s = open(p, encoding="utf-8").read(); \
			ns, n = re.subn(r"^version:.*$$", f"version: {sys.argv[1]}+{sys.argv[2]}", s, count=1, flags=re.M); \
			assert n == 1, "未能在 pubspec.yaml 中定位 version 字段"; \
			open(p, "w", encoding="utf-8").write(ns); \
		' "$$NEXT_VER" "$$NEXT_BUILD"; \
		git add pubspec.yaml; \
		git commit -m "chore(release): $$TAG"; \
		git tag -a "$$TAG" -m "Release $$TAG"; \
		echo "$(COLOR_INFO)正在推送提交与标签 $$TAG 到 GitHub，触发 Actions 编译发布...$(COLOR_RESET)"; \
		git push origin HEAD; \
		git push origin "$$TAG"; \
		echo "$(COLOR_OK)✓ 已推送 $$TAG，GitHub Actions ($(GH_WORKFLOW)) 已触发$(COLOR_RESET)"; \
		if [ "$(NO_WATCH)" != "1" ]; then \
			echo "$(COLOR_INFO)正在等待 GitHub Actions 任务启动 (按 Ctrl+C 可随时退出观察，不影响云端构建)...$(COLOR_RESET)"; \
			RUN_ID=""; \
			for i in 1 2 3 4 5 6; do \
				sleep 3; \
				RUN_ID=$$(gh run list --workflow=$(GH_WORKFLOW) --branch "$$TAG" --limit 1 --json databaseId --jq '.[0].databaseId // empty' 2>/dev/null || true); \
				[ -n "$$RUN_ID" ] && break; \
			done; \
			if [ -n "$$RUN_ID" ]; then \
				gh run watch "$$RUN_ID" --exit-status; \
				echo "$(COLOR_OK)✓ GitHub Release $$TAG 发布完成! 可运行 'make install-release VERSION=$$NEXT_VER' 安装$(COLOR_RESET)"; \
			else \
				echo "$(COLOR_WARN)⚠️ 暂未获取到 Run ID，请稍后运行 'make ci-status' 查看进度$(COLOR_RESET)"; \
			fi; \
		fi
endif

## ci-build: 通过 GitHub Actions 远程编译 macOS DMG 与 Windows ZIP (不发布 Release)
ci-build:
	@set -euo pipefail; \
		command -v gh >/dev/null 2>&1 || { echo "$(COLOR_ERR)✗ 未找到 gh 命令，请先安装 GitHub CLI$(COLOR_RESET)" >&2; exit 1; }; \
		BRANCH="$$(git rev-parse --abbrev-ref HEAD)"; \
		EXPLICIT_VER="$(if $(filter command line environment,$(origin VERSION)),$(VERSION),)"; \
		echo "$(COLOR_INFO)正在通过 GitHub Actions ($(GH_WORKFLOW)) 在分支 $$BRANCH 上触发远程编译...$(COLOR_RESET)"; \
		if [ -n "$$EXPLICIT_VER" ]; then \
			gh workflow run $(GH_WORKFLOW) --ref "$$BRANCH" -f version="$$EXPLICIT_VER"; \
		else \
			gh workflow run $(GH_WORKFLOW) --ref "$$BRANCH"; \
		fi; \
		echo "$(COLOR_OK)✓ 已触发远程编译任务$(COLOR_RESET)"; \
		if [ "$(NO_WATCH)" != "1" ]; then \
			echo "$(COLOR_INFO)正在等待任务启动...$(COLOR_RESET)"; \
			RUN_ID=""; \
			for i in 1 2 3 4 5 6; do \
				sleep 3; \
				RUN_ID=$$(gh run list --workflow=$(GH_WORKFLOW) --branch "$$BRANCH" --event workflow_dispatch --limit 1 --json databaseId --jq '.[0].databaseId // empty' 2>/dev/null || true); \
				[ -n "$$RUN_ID" ] && break; \
			done; \
			if [ -n "$$RUN_ID" ]; then \
				gh run watch "$$RUN_ID" --exit-status; \
				echo "$(COLOR_OK)✓ 远程编译完成! 可运行 'make ci-download RUN_ID=$$RUN_ID' 下载构建产物$(COLOR_RESET)"; \
			else \
				echo "$(COLOR_WARN)⚠️ 暂未获取到 Run ID，请运行 'make ci-status' 查看进度$(COLOR_RESET)"; \
			fi; \
		fi

## ci-status: 查看最近的 GitHub Actions 构建任务状态
ci-status:
	@command -v gh >/dev/null 2>&1 || { echo "$(COLOR_ERR)✗ 未找到 gh 命令，请先安装 GitHub CLI$(COLOR_RESET)" >&2; exit 1; }
	@gh run list --workflow=$(GH_WORKFLOW) --limit $(LIMIT)

## ci-download: 下载 GitHub Actions 构建产物到 dist/ (可选 RUN_ID=<id>)
ci-download:
	@set -euo pipefail; \
		command -v gh >/dev/null 2>&1 || { echo "$(COLOR_ERR)✗ 未找到 gh 命令，请先安装 GitHub CLI$(COLOR_RESET)" >&2; exit 1; }; \
		TARGET_RUN="$(RUN_ID)"; \
		if [ -z "$$TARGET_RUN" ]; then \
			TARGET_RUN=$$(gh run list --workflow=$(GH_WORKFLOW) --status success --limit 1 --json databaseId --jq '.[0].databaseId // empty'); \
		fi; \
		if [ -z "$$TARGET_RUN" ]; then \
			echo "$(COLOR_ERR)✗ 未找到成功完成的 GitHub Actions 构建记录$(COLOR_RESET)" >&2; \
			exit 1; \
		fi; \
		mkdir -p "$(DIST_DIR)/ci-$$TARGET_RUN"; \
		echo "$(COLOR_INFO)正在下载 Run #$$TARGET_RUN 的构建产物到 $(DIST_DIR)/ci-$$TARGET_RUN ...$(COLOR_RESET)"; \
		gh run download "$$TARGET_RUN" -D "$(DIST_DIR)/ci-$$TARGET_RUN"; \
		echo "$(COLOR_OK)✓ 下载完成: $(DIST_DIR)/ci-$$TARGET_RUN$(COLOR_RESET)"

## install-release: 从 GitHub Release 下载 macOS DMG、校验 SHA256 并安装到 /Applications/Slate.app
install-release:
ifeq ($(PLATFORM),macos)
	@set -euo pipefail; \
		command -v gh >/dev/null 2>&1 || { echo "$(COLOR_ERR)✗ 未找到 gh 命令，请先安装 GitHub CLI$(COLOR_RESET)" >&2; exit 1; }; \
		EXPLICIT_VER="$(if $(filter command line environment,$(origin VERSION)),$(VERSION),)"; \
		TAG_ARG=""; \
		if [ -n "$$EXPLICIT_VER" ]; then \
			TAG_ARG="v$${EXPLICIT_VER#v}"; \
		fi; \
		RESOLVED_TAG=$$(gh release view $$TAG_ARG --json tagName --jq '.tagName'); \
		echo "$(COLOR_INFO)目标 GitHub Release: $$RESOLVED_TAG -> 安装路径: $(MACOS_INSTALL_APP)$(COLOR_RESET)"; \
		if [ "$(DRY_RUN)" = "1" ]; then \
			gh release view "$$RESOLVED_TAG" --json tagName,name,publishedAt,assets --jq '{tag: .tagName, name: .name, publishedAt: .publishedAt, assets: [.assets[].name]}'; \
			exit 0; \
		fi; \
		TMP_DIR=$$(mktemp -d); \
		MOUNT_POINT=""; \
		cleanup() { \
			if [ -n "$$MOUNT_POINT" ] && [ -d "$$MOUNT_POINT" ]; then \
				hdiutil detach "$$MOUNT_POINT" -quiet 2>/dev/null || hdiutil detach "$$MOUNT_POINT" -force -quiet 2>/dev/null || true; \
			fi; \
			rm -rf "$$TMP_DIR"; \
		}; \
		trap cleanup EXIT; \
		echo "$(COLOR_INFO)正在从 GitHub Release $$RESOLVED_TAG 下载 macOS DMG...$(COLOR_RESET)"; \
		gh release download "$$RESOLVED_TAG" -p "*-macos-arm64.dmg" -p "SHA256SUMS.txt" -D "$$TMP_DIR"; \
		DMG_PATH=$$(find "$$TMP_DIR" -maxdepth 1 -name "*-macos-arm64.dmg" | head -n 1); \
		if [ -z "$$DMG_PATH" ]; then \
			echo "$(COLOR_ERR)✗ Release $$RESOLVED_TAG 中未找到 macOS arm64 DMG 附件$(COLOR_RESET)" >&2; \
			exit 1; \
		fi; \
		DMG_NAME=$$(basename "$$DMG_PATH"); \
		if [ "$(SKIP_VERIFY)" != "1" ] && [ -f "$$TMP_DIR/SHA256SUMS.txt" ]; then \
			echo "$(COLOR_INFO)正在校验 SHA256: $$DMG_NAME ...$(COLOR_RESET)"; \
			(cd "$$TMP_DIR" && grep -F "  $$DMG_NAME" SHA256SUMS.txt | shasum -a 256 -c -); \
			echo "$(COLOR_OK)✓ SHA256 校验通过$(COLOR_RESET)"; \
		elif [ "$(SKIP_VERIFY)" = "1" ]; then \
			echo "$(COLOR_WARN)⚠️ 已跳过 SHA256 校验 (SKIP_VERIFY=1)$(COLOR_RESET)"; \
		fi; \
		echo "$(COLOR_INFO)正在挂载 $$DMG_NAME ...$(COLOR_RESET)"; \
		MOUNT_POINT=$$(hdiutil attach -nobrowse -readonly "$$DMG_PATH" | awk -F'\t' '/\/Volumes\// {print $$NF; exit}'); \
		APP_IN_DMG=$$(find "$$MOUNT_POINT" -maxdepth 1 -name "*.app" | head -n 1); \
		if [ -z "$$APP_IN_DMG" ]; then \
			echo "$(COLOR_ERR)✗ DMG 镜像中未找到 .app 应用包$(COLOR_RESET)" >&2; \
			exit 1; \
		fi; \
		if pgrep -x "$(BINARY_NAME)" >/dev/null 2>&1 || pgrep -f "$(MACOS_INSTALL_APP)/Contents/MacOS/" >/dev/null 2>&1; then \
			echo "$(COLOR_WARN)检测到正在运行的 $(APP_NAME) 实例，正在关闭...$(COLOR_RESET)"; \
			osascript -e 'tell application id "$(BUNDLE_ID)" to quit' >/dev/null 2>&1 || true; \
			pkill -TERM -x "$(BINARY_NAME)" 2>/dev/null || true; \
			waited=0; \
			while pgrep -x "$(BINARY_NAME)" >/dev/null 2>&1 || pgrep -f "$(MACOS_INSTALL_APP)/Contents/MacOS/" >/dev/null 2>&1; do \
				if [ $$waited -ge 10 ]; then \
					pkill -KILL -x "$(BINARY_NAME)" 2>/dev/null || true; \
					sleep 0.5; \
					break; \
				fi; \
				sleep 0.5; \
				waited=$$((waited + 1)); \
			done; \
			echo "$(COLOR_OK)✓ 已关闭运行中的 $(APP_NAME) 实例$(COLOR_RESET)"; \
		fi; \
		echo "$(COLOR_INFO)正在安装到 $(MACOS_INSTALL_APP)...$(COLOR_RESET)"; \
		rm -rf "$(MACOS_INSTALL_APP)"; \
		cp -R "$$APP_IN_DMG" "$(MACOS_INSTALL_APP)"; \
		xattr -dr com.apple.quarantine "$(MACOS_INSTALL_APP)" 2>/dev/null || true; \
		echo "$(COLOR_OK)✓ 已安装 $(APP_NAME) $$RESOLVED_TAG 到 $(MACOS_INSTALL_APP)$(COLOR_RESET)"; \
		if [ "$(NO_OPEN)" != "1" ]; then \
			echo "$(COLOR_INFO)正在启动 $(MACOS_INSTALL_APP)...$(COLOR_RESET)"; \
			open -a "$(MACOS_INSTALL_APP)"; \
		fi
else
	@echo "$(COLOR_ERR)✗ make install-release 仅支持 macOS 平台 (当前检测: $(PLATFORM))$(COLOR_RESET)" >&2
	@exit 1
endif

# ==============================================================================
# 本地构建、打包与安装 (供 GitHub Actions CI 或离线本地使用)
# ==============================================================================

## build: 自动检测当前平台并本地编译 Release 应用
build:
ifeq ($(PLATFORM),macos)
	@echo "$(COLOR_INFO)检测到当前平台: macOS ($(DETECTED_ARCH))，开始编译...$(COLOR_RESET)"
	@$(MAKE) --no-print-directory build-macos
else ifeq ($(PLATFORM),windows)
	@echo "$(COLOR_INFO)检测到当前平台: Windows ($(DETECTED_ARCH))，开始编译...$(COLOR_RESET)"
	@$(MAKE) --no-print-directory build-windows
else
	@echo "$(COLOR_ERR)✗ 不支持的构建平台: $(PLATFORM) (uname: $(UNAME_S))$(COLOR_RESET)" >&2
	@echo "请显式指定支持的构建目标，例如: make build-macos / make build-windows" >&2
	@exit 1
endif

## build-macos: 编译 Flutter macOS arm64 Release .app
build-macos:
ifneq ($(PLATFORM),macos)
	@echo "$(COLOR_ERR)✗ 'make build-macos' 必须在 macOS 上执行 (当前检测: $(PLATFORM))$(COLOR_RESET)" >&2
	@exit 1
endif
	@if [ "$(UNAME_M)" != "arm64" ]; then \
		echo "$(COLOR_WARN)⚠️ 当前宿主机架构为 '$(UNAME_M)'，非 Apple Silicon (arm64)$(COLOR_RESET)"; \
	fi
	@echo "$(COLOR_INFO)编译 Flutter macOS Release 应用 (arm64, v$(VERSION))...$(COLOR_RESET)"
	@[ -f .dart_tool/package_config.json ] || flutter pub get
	@flutter build macos --release --no-pub --split-debug-info=build/symbols/macos --build-name="$(BUILD_NAME)" --dart-define=APP_VERSION="$(VERSION)"
	@mkdir -p "$(DIST_DIR)"
	@rm -rf "$(MACOS_APP_OUT)"
	@cp -cR "$(MACOS_APP_SRC)" "$(MACOS_APP_OUT)" 2>/dev/null || cp -R "$(MACOS_APP_SRC)" "$(MACOS_APP_OUT)"
	@xattr -cr "$(MACOS_APP_OUT)"
	@codesign --force --deep --sign - "$(MACOS_APP_OUT)"
	@echo "$(COLOR_OK)✓ Flutter macOS 应用打包完成: $(MACOS_APP_OUT)$(COLOR_RESET)"

## dmg: 打包 macOS arm64 DMG 安装镜像 (APFS 零拷贝 + LZFSE ULFO 压缩)
dmg: build-macos
	@echo "$(COLOR_INFO)正在制作 macOS arm64 DMG 安装包 ($(MACOS_DMG_OUT))...$(COLOR_RESET)"
	@mkdir -p "$(DIST_DIR)"
	@rm -rf "$(DMG_STAGING)" "$(MACOS_DMG_OUT)"
	@mkdir -p "$(DMG_STAGING)"
	@cp -cR "$(MACOS_APP_OUT)" "$(DMG_STAGING)/$(APP_NAME).app" 2>/dev/null || cp -R "$(MACOS_APP_OUT)" "$(DMG_STAGING)/$(APP_NAME).app"
	@ln -s /Applications "$(DMG_STAGING)/Applications"
	@hdiutil create -volname "$(APP_NAME)" -srcfolder "$(DMG_STAGING)" -ov -format ULFO "$(MACOS_DMG_OUT)"
	@rm -rf "$(DMG_STAGING)"
	@echo "$(COLOR_OK)✓ DMG 镜像打包完成: $(MACOS_DMG_OUT)$(COLOR_RESET)"

# 兼容旧目标名及 GitHub Actions (release.yml 调用 make macOS VERSION=...)
macOS: dmg
macos: dmg

## build-windows: 编译 Flutter Windows x64 Release 应用
build-windows:
ifneq ($(PLATFORM),windows)
	@echo "$(COLOR_ERR)✗ 'make build-windows' 必须在 Windows 上执行 (当前检测: $(PLATFORM))$(COLOR_RESET)" >&2
	@exit 1
endif
	@echo "$(COLOR_INFO)编译 Flutter Windows x64 Release 应用 (v$(VERSION))...$(COLOR_RESET)"
	@[ -f .dart_tool/package_config.json ] || flutter pub get
	@flutter build windows --release --no-pub --split-debug-info=build/symbols/windows --build-name="$(BUILD_NAME)" --dart-define=APP_VERSION="$(VERSION)"
	@echo "$(COLOR_OK)✓ Flutter Windows 应用编译完成: $(WIN_BUILD_DIR)$(COLOR_RESET)"

## windows: 编译并打包 Windows x64 便携版目录与 .zip
windows: build-windows
	@echo "$(COLOR_INFO)正在打包 Windows x64 便携版 ($(WIN_ZIP_OUT))...$(COLOR_RESET)"
	@mkdir -p "$(DIST_DIR)"
	@rm -rf "$(WIN_STAGE_DIR)" "$(WIN_ZIP_OUT)"
	@mkdir -p "$(WIN_STAGE_DIR)"
	@cp -R "$(WIN_BUILD_DIR)/." "$(WIN_STAGE_DIR)/"
	@powershell -NoProfile -Command "Compress-Archive -Path '$(WIN_STAGE_DIR)' -DestinationPath '$(WIN_ZIP_OUT)' -Force"
	@echo "$(COLOR_OK)✓ Windows 便携版打包完成: $(WIN_ZIP_OUT)$(COLOR_RESET)"

## install: 本地编译 macOS Release 并安装到 /Applications/Slate.app
install:
ifeq ($(PLATFORM),macos)
	@$(MAKE) --no-print-directory build-macos
	@if pgrep -x "$(BINARY_NAME)" >/dev/null 2>&1 || pgrep -f "$(MACOS_INSTALL_APP)/Contents/MacOS/" >/dev/null 2>&1; then \
		echo "$(COLOR_WARN)检测到正在运行的 $(APP_NAME) 实例，正在关闭...$(COLOR_RESET)"; \
		osascript -e 'tell application id "$(BUNDLE_ID)" to quit' >/dev/null 2>&1 || true; \
		pkill -TERM -x "$(BINARY_NAME)" 2>/dev/null || true; \
		waited=0; \
		while pgrep -x "$(BINARY_NAME)" >/dev/null 2>&1 || pgrep -f "$(MACOS_INSTALL_APP)/Contents/MacOS/" >/dev/null 2>&1; do \
			if [ $$waited -ge 10 ]; then \
				pkill -KILL -x "$(BINARY_NAME)" 2>/dev/null || true; \
				sleep 0.5; \
				break; \
			fi; \
			sleep 0.5; \
			waited=$$((waited + 1)); \
		done; \
		echo "$(COLOR_OK)✓ 已关闭运行中的 $(APP_NAME) 实例$(COLOR_RESET)"; \
	fi
	@echo "$(COLOR_INFO)正在安装到 $(MACOS_INSTALL_APP)...$(COLOR_RESET)"
	@rm -rf "$(MACOS_INSTALL_APP)"
	@cp -cR "$(MACOS_APP_OUT)" "$(MACOS_INSTALL_APP)" 2>/dev/null || cp -R "$(MACOS_APP_OUT)" "$(MACOS_INSTALL_APP)"
	@echo "$(COLOR_OK)✓ 已安装到 $(MACOS_INSTALL_APP)$(COLOR_RESET)"
	@echo "$(COLOR_INFO)正在启动 $(MACOS_INSTALL_APP)...$(COLOR_RESET)"
	@open -a "$(MACOS_INSTALL_APP)"
else
	@echo "$(COLOR_ERR)✗ make install 仅支持 macOS 平台 (当前检测: $(PLATFORM))$(COLOR_RESET)" >&2
	@exit 1
endif

## run: 本地编译并启动 macOS Release 客户端
run: build-macos
	@echo "$(COLOR_INFO)启动 $(APP_NAME) (Release)...$(COLOR_RESET)"
	@open "$(MACOS_APP_OUT)"

## clean: 清除构建缓存与产物 (含 .dart_tool/flutter_build 历史构建缓存)
clean:
	@echo "$(COLOR_INFO)清理编译产物与历史构建缓存...$(COLOR_RESET)"
	@rm -rf "$(DIST_DIR)" build .dart_tool/flutter_build
	@echo "$(COLOR_OK)✓ 清理完成$(COLOR_RESET)"
