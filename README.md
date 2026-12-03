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
# 使用 Makefile 自动识别当前平台并以 Debug 模式启动，支持热重载
make run

# 或直接指定平台
flutter run -d macos
flutter run -d windows
```

### 4. 代码检查、测试与打包

```bash
make analyze   # flutter analyze
make test      # flutter test
make macOS     # 构建 Apple Silicon arm64 .app 与 .dmg -> dist/
make windows   # 构建 Windows x86_64 便携版目录与 .zip -> dist/
```
