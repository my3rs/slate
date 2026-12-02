# Slate 技术架构与目录规划（ARCHITECTURE）

## 1. 架构总览

Slate 采用**纯 Flutter 原生 + 轻量化分层架构**，将应用壳层（多标签、文件 I/O、课堂演示控制）与双核心编辑器（白板、思维导图）解耦。高频画布渲染与手势交互完全下沉至底层引擎控制器，避免应用层状态刷新拖慢绘制帧率。

```text
+-------------------------------------------------------------------+
|                        Presentation / Shell                        |
|   AppShell (TabBar / Sidebar / PresentationOverlay / Shortcuts)   |
+---------------------------------+---------------------------------+
|       Whiteboard Feature        |         MindMap Feature         |
|  WhiteboardPane + Adapter       |   MindMapPane + Adapter         |
|  (wraps markdraw)               |   (wraps mind_map_flutter)      |
+---------------------------------+---------------------------------+
|                     Domain & Format Adapters                       |
|   DocumentTab / DocumentCodec / MindMapFormatAdapter (SMM <-> MM) |
+-------------------------------------------------------------------+
|                       Local Storage & I/O                          |
|   LocalFileRepository (Atomic Write / FilePicker / Recent Files)  |
+-------------------------------------------------------------------+
```

---

## 2. 目录结构规划

```text
lib/
├── main.dart                         # 应用入口与窗口/主题初始化
├── app/
│   ├── slate_app.dart                # MaterialApp 配置、全局主题与快捷键绑定
│   ├── slate_shell.dart              # 主工作区壳层（侧边栏 + 标签页 + 演示覆盖层）
│   └── shortcuts/
│       └── slate_shortcuts.dart      # 跨平台快捷键意图（Intent）与分发
├── core/
│   ├── models/
│   │   ├── document_type.dart        # whiteboard / mindmap 枚举与扩展名映射
│   │   └── tab_document.dart         # 打开中的文档标签模型（id/path/dirty/type）
│   ├── theme/
│   │   ├── slate_theme.dart          # M3E 科技蓝 ThemeData 与明暗配色构建
│   │   ├── slate_tokens.dart         # 自定义 ThemeExtension（画布/投影/圆角 Token）
│   │   └── slate_motion.dart         # M3E 弹簧物理参数（Spatial / Effects）
│   └── utils/
│       └── platform_utils.dart       # macOS / Windows 平台判断与修饰键映射
├── features/
│   ├── workspace/
│   │   ├── workspace_controller.dart # 多标签生命周期、活跃标签、演示模式状态
│   │   └── widgets/                  # 顶部标签栏、轻量文件侧边栏、空状态页
│   ├── whiteboard/
│   │   ├── whiteboard_controller.dart# 封装 MarkdrawController 与脏状态监听
│   │   └── whiteboard_view.dart      # 封装 MarkdrawEditor 与课堂模式配置
│   └── mindmap/
│       ├── mindmap_controller.dart   # 封装 MindMapController 与聚焦/只读状态
│       └── mindmap_view.dart         # 封装 MindMapWidget 与导图快捷工具条
└── data/
    ├── storage/
    │   ├── local_file_repository.dart# 本地文件读写、原子写入、目录扫描
    │   └── recent_files_store.dart   # 最近文件记录持久化（本地 JSON）
    └── adapters/
        ├── mindmap_format_adapter.dart     # 导图格式转换抽象接口
        └── simple_mind_map_adapter.dart    # simple-mind-map (.smm/.json) 适配器
```

---

## 3. 核心模块划分

### 3.1 Workspace Shell（应用壳层）
- 管理多标签页集合（打开、切换、关闭、未保存标记 `isDirty`）及当前全局 UI 状态（侧边栏展开态、课堂演示模式、主题模式）。
- 通过 `IndexedStack` 或保活机制维持已打开标签页的控制器实例，切换标签页时不丢失撤销栈与视口缩放位置。

### 3.2 Whiteboard 模块（基于 `markdraw`）
- 封装 [markdraw](https://pub.dev/packages/markdraw) 提供的 `MarkdrawController` 与 `MarkdrawEditor`。
- 通过 `MarkdrawEditorConfig` 动态控制工具栏、属性面板与缩放控件的显隐，从而无缝支持课堂演示模式。
- 监听 `onSceneChanged` 或控制器变更通知，仅向 `WorkspaceController` 上报 `isDirty = true`，不触发整页重建。

### 3.3 MindMap 模块（基于 `mind_map_flutter`）
- 封装 [mind_map_flutter](https://pub.dev/packages/mind_map_flutter/versions/1.1.0) 提供的 `MindMapController` 与 `MindMapWidget`。
- 订阅 `controller.eventStream`（如 `FinishEditEvent` 及节点结构变更事件）同步脏状态，并封装聚焦模式、居中节点、只读演示开关与 PNG/JSON 导出调用。

---

## 4. 状态管理方案

遵循“轻量、低开销、零多余框架依赖”的原则，**不引入 Riverpod / BLoC / Redux 等重型状态管理库**，采用两级原生机制：

1. **应用壳层状态（低频）**：使用 Flutter 原生 `ChangeNotifier`（`WorkspaceController`）+ `ValueNotifier` 配合 `ListenableBuilder` / `ValueListenableBuilder` 驱动标签栏、侧边栏与演示模式切换。
2. **编辑器画布状态（高频）**：由 `MarkdrawController` 与 `MindMapController` 各自内部自治管理图元树、选中态、缩放矩阵与撤销重做历史栈，彻底隔离高频手势重绘与壳层 UI。

---

## 5. 本地文件存储规范

### 5.1 文件扩展名与格式约定

| 文档类型 | 默认扩展名 | 底层格式 | 说明 |
| :--- | :--- | :--- | :--- |
| **白板文档** | `.excalidraw` | Excalidraw JSON | 通过 `markdraw` 的 `DocumentFormat.excalidraw` 原生读写，可直接与 Excalidraw 生态互通 |
| **白板素材库** | `.excalidrawlib` | Excalidraw Library JSON | 复用手绘元件库，通过 `importLibraryFromContent` / `exportLibraryContent` 读写 |
| **白板文本格式（可选）** | `.markdraw` | Markdown + `sketch` 代码块 | 人类可读、适合 Git Diff 的备选格式 |
| **思维导图文档** | `.slate.mm.json` | Slate 封装 JSON | 外层记录格式版本与元数据，内层承载 `mind_map_flutter` 导出的标准 JSON |
| **外部导入导图** | `.smm` / `.json` | SimpleMindMap JSON | 通过适配层转换后导入为 Slate 导图，或从 Slate 导图反向导出 |

### 5.2 导图本地封装格式示例（`.slate.mm.json`）

```json
{
  "format": "slate-mindmap",
  "schemaVersion": 1,
  "updatedAt": "2026-11-29T12:00:00Z",
  "engine": "mind_map_flutter",
  "payload": {
    "nodeData": { "id": "root", "topic": "课程主题", "children": [] },
    "theme": "light"
  }
}
```

### 5.3 本地目录组织与安全写入
- **单文件优先**：用户可在任意本地目录（如 `~/Documents/Courses/CS101/`）自由混放 `.excalidraw` 与 `.slate.mm.json` 文件，无需专有数据库或索引文件。
- **原子写入（Atomic Write）**：保存文件时先写入同目录临时文件 `<filename>.tmp`，校验写入完成后再原子重命名替换目标文件，防止授课中途断电或崩溃导致板书损坏。

---

## 6. `simple-mind-map` 数据转换适配层设计

为支持从 [SimpleMindMap（思绪思维导图）](https://wanglin2.github.io/mind-map-docs/course/course17.html) 迁移历史课件，在 `lib/data/adapters/` 中预留标准化格式转换接口。

### 6.1 抽象接口定义

```dart
/// 转换诊断信息（记录降级或忽略的非兼容字段）
class ConversionReport {
  final List<String> warnings;
  const ConversionReport({this.warnings = const []});
}

/// 导图转换结果
class MindMapConversionResult<T> {
  final T data;
  final ConversionReport report;
  const MindMapConversionResult({
    required this.data,
    this.report = const ConversionReport(),
  });
}

/// 外部思维导图格式适配层抽象接口
abstract interface class MindMapFormatAdapter {
  /// 适配器标识，如 'simple-mind-map'
  String get formatId;

  /// 支持的文件扩展名列表，如 ['.smm', '.json']
  List<String> get supportedExtensions;

  /// 探测给定 JSON 对象是否符合该外部格式特征
  bool canParse(Map<String, dynamic> rawJson);

  /// 外部格式 JSON -> mind_map_flutter 原生 JSON 结构
  MindMapConversionResult<Map<String, dynamic>> importToNative(
    Map<String, dynamic> externalJson,
  );

  /// mind_map_flutter 原生 JSON 结构 -> 外部格式 JSON
  MindMapConversionResult<Map<String, dynamic>> exportFromNative(
    Map<String, dynamic> nativeJson,
  );
}
```

### 6.2 `SimpleMindMapAdapter` 映射与兼容规范

根据 [SimpleMindMap 导入导出文档](https://wanglin2.github.io/mind-map-docs/course/course17.html)，`.smm` 与 `.json` 存在两种顶层形态：
1. **完整配置态**：包含顶层 `root` 字段（`{ "root": { "data": {...}, "children": [...] }, "layout": "...", "theme": {...}, "view": {...} }`）。
2. **纯树数据态**：直接以节点对象作为根（`{ "data": { "text": "...", ... }, "children": [...] }`）。

适配层处理规则：
- **入口归一化**：若 `rawJson.containsKey('root')` 则取 `rawJson['root']` 作为根节点，否则直接将 `rawJson` 视为根节点。
- **核心字段映射**：
  - `node.data.uid` -> `NodeData.id`（缺失时自动生成 UUID）
  - `node.data.text` -> `NodeData.topic`（若 `richText: true` 含 HTML 标签，先做纯文本提取并在 `ConversionReport.warnings` 中记录提示）
  - `node.data.hyperlink` -> 节点超链接
  - `node.data.tag` -> 节点标签列表
  - `node.data.image` -> 节点图片
  - `node.data.expand` -> 节点展开/折叠状态
  - `node.children` -> 递归映射为 `NodeData.children`
- **无损降级策略**：对于 `mind_map_flutter` 暂不直接渲染的扩展属性（如 `simple-mind-map` 特有的数学公式、外框或主题细节），转换时记录警告，必要时可透传保留在元信息字段中避免静默丢失。

---

## 7. M3E 主题与设计 Token 架构

为在保持“纯 Flutter 原生、零冗余 UI 依赖”的前提下落地 [Material 3 Expressive（M3E）](https://m3.material.io/get-started) 规范，采用**原生 `ThemeData(useMaterial3: true)` + `ThemeExtension` + 轻量弹簧组件封装**方案，不引入重型第三方 UI 组件库：

### 7.1 科技蓝 ColorScheme 与扩展 Token
- **核心生成方式**：通过 `ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB), brightness: ...)` 生成浅色与深色两套完整 M3 语义色板，并微调 `surfaceContainer*` 层级以确保桌面端扁平观感。
- **`SlateDesignTokens`（`ThemeExtension`）**：集中管理框架未内置的课堂与 M3E 扩展变量：
  - 画布与投影配色：`canvasBackground`、`canvasGridColor`、`projectionAccent`
  - 形态圆角：`pillRadius`（全圆角）、`selectedMorphRadius`（`12.0`，用于选中态形变）、`floatingBarRadius`（`28.0`）
  - 边框与微分隔：`subtleOutline`（低饱和度细线，避免重阴影）
- **双核编辑器主题桥接**：将 `ThemeMode` 与 `SlateDesignTokens` 统一透传至 `MarkdrawEditor`（`currentThemeMode` / `MarkdrawEditorConfig.initialBackground`）与 `MindMapWidget`（`MindMapTheme` 浅色/深色映射），保证壳层与画布视觉一致。

### 7.2 弹簧动效封装（`slate_motion.dart`）
- 基于 Flutter 原生 `SpringDescription` / `SpringSimulation` 封装统一动效常量：
  - `SlateMotion.spatialFast` / `SlateMotion.spatialDefault`：用于悬浮工具条、侧边栏与指示器位移。
  - `SlateMotion.effectsFast`：临界阻尼弹簧，用于颜色、透明度与圆角形变，无回弹过冲。
- 所有动效封装统一读取 `MediaQuery.disableAnimationsOf(context)`，在系统开启减弱动态效果时自动跳过物理模拟。

---

## 8. 桌面端平台适配要点（macOS & Windows 10+）

- **快捷键与菜单映射**：通过 `platform_utils.dart` 统一抽象主修饰键（macOS 为 `Cmd`、Windows 为 `Ctrl`），适配系统原生文本编辑与窗口关闭快捷键习惯。
- **本地文件权限与对话框**：使用原生文件选择器打开/保存本地课件；在 macOS 启用沙盒时，需在 `macos/Runner/*.entitlements` 中配置用户选定文件读写权限（`com.apple.security.files.user-selected.read-write`），并在接入 Headscale 内网 WebDAV 时开启出站网络权限（`com.apple.security.network.client`）。
- **高分屏与字体渲染**：兼容 macOS Retina 与 Windows 10/11 多缩放倍率（125%/150%/200%）下的矢量绘制清晰度，确保中文板书与导图节点在双平台字体渲染一致。

---

## 9. Headscale 虚拟内网存储架构（WebDAV + Local-First）

面向已在 Headscale 虚拟内网中部署群晖 NAS（WebDAV）或 OpenList 的场景，Slate 通过纯 `dart:io` `HttpClient` 实现轻量 WebDAV 存取层（零新增第三方网络/XML 依赖）：

- **连接配置**：保存内网节点 URL（支持 `100.64.x.x` 或 MagicDNS 域名）、基础路径、Basic Auth 凭据与「允许内网自签名证书」选项。
- **本地优先缓存（Local-First Cache）**：远端文件拉取后写入本地缓存目录并记录对应 `ETag` 与 `Last-Modified`；保存操作优先原子写入本地缓存，再异步通过 `PUT` 推送至内网 WebDAV，确保教室弱网/断网时授课不中断。
- **冲突检测**：上传前先校验远端 `ETag` 是否与上次拉取一致；若检测到其他设备已更新，弹窗提示用户选择「覆盖远端」或「另存为新副本」。
