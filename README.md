<p align="center">
  <img src="assets/logo/slate_logo.png" alt="Slate Logo" width="96" height="96" />
</p>

<h1 align="center">Slate</h1>

面向课堂教学的本地优先绘图与板书工具，基于纯 Flutter 原生构建，集成了**手绘风格无限白板**与**思维导图**双核心功能。

- **目标平台**：macOS 与 Windows 10 及以上
- **设计规范**：遵循 [Material 3 Expressive](https://m3.material.io/get-started) 设计规范，采用 `#2563EB` **科技蓝**主配色，兼顾扁平轻量与课堂投影高辨识度
- **核心依赖**：
  - 白板模块：[markdraw](https://pub.dev/packages/markdraw)，提供手绘风格无限画布，原生兼容 `.excalidraw` 与 `.excalidrawlib`
  - 思维导图模块：[mind_map_flutter](https://pub.dev/packages/mind_map_flutter)，本地 `packages/mind_map_flutter` 基于 `1.1.1` 定制并扩展矢量节点图标，支持拖拽重组、聚焦模式、撤销重做与 JSON/PNG 导出
  - 凭据加密：[cryptography](https://pub.dev/packages/cryptography)，采用 PBKDF2-HMAC-SHA256 与 AES-256-GCM 保护 WebDAV 加密凭据保险库

---

## 文档导航

- [产品规格说明书](docs/SPEC.md)
- [技术架构与目录说明](docs/ARCHITECTURE.md)

---

## 本地运行方式

### 1. 环境要求
- Flutter SDK 3.24 及以上、Dart `^3.5.0`
- 桌面端编译工具链：macOS 需安装 Xcode，Windows 10 及以上需安装 Visual Studio 及 C++ 桌面开发组件

### 2. 拉取依赖

```bash
flutter pub get
```

### 3. 启动应用

```bash
# 使用 Makefile 自动识别当前平台并以 Debug 模式启动，支持热重载 ('r') / 热重启 ('R')
make dev

# 或直接指定平台
make dev-macos
make dev-windows
```

### 4. 代码检查、测试、远程编译发布与安装

```bash
# 质量检查与测试
make analyze          # 运行 Flutter/Dart 静态分析
make test             # 并行运行静态分析与多核单元测试

# GitHub Actions 远程编译、发布与安装 (依赖 gh CLI，无需本地编译)
make release          # 默认 patch 自动递增，打标推送并由 GitHub Actions 编译发布 (支持 patch/minor/major、VERSION=x.y.z、DRY_RUN=1)
make release list     # 列出 GitHub 远程 Release 列表
make ci-build         # 触发 GitHub Actions 远程编译 macOS DMG 与 Windows ZIP (不发布 Release)
make ci-status        # 查看最近的 GitHub Actions 构建任务状态
make ci-download      # 下载 GitHub Actions 构建产物到 dist/
make install-release  # 从 GitHub Release 下载 macOS DMG、校验 SHA256 并安装到 /Applications/Slate.app

# 本地构建与安装 (CI 复用或离线本地使用)
make build            # 自动检测当前平台本地编译 Release
make dmg              # 本地构建 Apple Silicon arm64 .app 与 .dmg -> dist/ (别名: make macOS)
make windows          # 本地构建 Windows x86_64 便携版目录与 .zip -> dist/
make install          # 本地编译 macOS Release 并安装到 /Applications/Slate.app
make run              # 本地编译并启动 macOS Release 客户端
make clean            # 清理构建产物与历史缓存
```
