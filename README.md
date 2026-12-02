<p align="center">
  <img src="assets/logo/slate_logo.png" alt="Slate Logo" width="96" height="96" />
</p>

<h1 align="center">Slate</h1>

面向课堂教学的本地优先（Local-first）绘图与板书工具，基于纯 Flutter 原生构建，集成了**手绘风格无限白板**与**思维导图**双核心功能。

- **目标平台**：macOS 与 Windows 10 及以上
- **设计规范**：遵循 [Material 3 Expressive（M3E）](https://m3.material.io/get-started) 设计规范，采用**科技蓝（`#2563EB`）**主配色，兼顾扁平轻量与课堂投影高辨识度
- **核心依赖**：
  - 白板模块：[markdraw](https://pub.dev/packages/markdraw)（手绘风格无限画布，原生兼容 `.excalidraw` / `.excalidrawlib`）
  - 思维导图模块：[mind_map_flutter](https://pub.dev/packages/mind_map_flutter/versions/1.1.0)（支持拖拽重组、聚焦模式、撤销重做、JSON/PNG 导出）

---

## 目录结构

```text
Slate/
├── docs/
│   ├── SPEC.md             # 产品规格说明书（功能边界、课堂演示、快捷键、导入导出）
│   ├── ARCHITECTURE.md     # 技术架构、状态管理、本地存储规范与 simple-mind-map 适配层
│   └── ROADMAP.md          # Phase 1 ~ Phase 3 分阶段开发路线图
├── lib/
│   └── main.dart           # 应用入口
├── macos/                  # macOS 桌面端 Runner
├── windows/                # Windows 10+ 桌面端 Runner
├── test/
│   └── widget_test.dart    # 基础组件测试
├── pubspec.yaml            # Flutter 项目配置与依赖声明
├── analysis_options.yaml   # Dart/Flutter 静态分析规则
└── README.md               # 项目说明文档
```

---

## 文档导航

- [产品规格说明书 (`docs/SPEC.md`)](docs/SPEC.md)
- [技术架构与目录规划 (`docs/ARCHITECTURE.md`)](docs/ARCHITECTURE.md)
- [分阶段开发路线图 (`docs/ROADMAP.md`)](docs/ROADMAP.md)

---

## 本地运行方式

### 1. 环境要求
- Flutter SDK（建议 3.24+ / Dart `^3.5.0`）
- 对应桌面端编译工具链：macOS 需 Xcode，Windows 10+ 需 Visual Studio（含 C++ 桌面开发组件）

### 2. 拉取依赖

```bash
flutter pub get
```

> 如需重新生成平台 Runner，可运行 `flutter create --platforms=macos,windows .`。

### 3. 启动应用

```bash
# macOS
flutter run -d macos

# Windows 10+
flutter run -d windows
```

### 4. 代码检查与测试

```bash
flutter analyze
flutter test
```
