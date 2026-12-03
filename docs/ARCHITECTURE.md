# Slate 技术架构与目录说明

## 1. 架构总览

Slate 采用**纯 Flutter 原生与轻量化分层架构**，将无边框窗口、多标签、文件 I/O 与课堂演示控制等应用壳层逻辑，与白板、思维导图双核心编辑器解耦。高频画布渲染与手势交互完全下沉至底层引擎控制器，避免应用层状态刷新拖慢绘制帧率。

```text
+-------------------------------------------------------------------+
|                        Presentation / Shell                        |
|   SlateShell: TopBar / Sidebar / PresentationMode / Shortcuts /   |
|               WindowService / Unified Export & Settings Dialogs   |
+---------------------------------+---------------------------------+
|       Whiteboard Feature        |         MindMap Feature         |
|  WhiteboardView +               |   MindMapView +                 |
|  SlateMarkdrawController        |   MindMapController             |
|  Engine: markdraw               |   Engine: packages/mind_map_*   |
|  + Toolbar / Property / Library |   + Toolbar / Style / Icons     |
|  + Minimap / Laser Overlay      |   + Minimap / Laser Overlay     |
+---------------------------------+---------------------------------+
|                     Domain & Format Adapters                       |
|   TabDocument / DocumentType / MindMapFormatAdapter: SMM <-> MM   |
+---------------------------------+---------------------------------+
|      Local & Portable I/O       |     Remote Sync & Security      |
|  SlateDataPaths: Standard /     |  WebDavClient / RemoteCacheStore|
|  Portable / LocalFileRepository |  CredentialVault: AES-256-GCM   |
|  RecentFilesStore / LibraryStore|  TrustedDeviceStore             |
+---------------------------------+---------------------------------+
```

---

## 2. 目录结构

```text
lib/
├── main.dart                                 # 应用入口与窗口/数据路径初始化
├── app/
│   ├── slate_app.dart                        # MaterialApp 配置与全局主题绑定
│   ├── slate_shell.dart                      # 主工作区壳层：无边框顶栏、侧边栏、多标签、演示模式与全局快捷键
│   └── shortcuts/
│       └── shortcuts_help_dialog.dart        # 跨平台快捷键速查弹窗
├── core/
│   ├── models/
│   │   ├── document_type.dart                # whiteboard / mindmap 枚举与扩展名映射
│   │   └── tab_document.dart                 # 打开中的文档标签模型
│   ├── theme/
│   │   ├── slate_theme.dart                  # M3E 科技蓝手工校准冷灰蓝 ColorScheme 与明暗 ThemeData
│   │   ├── slate_tokens.dart                 # 自定义 ThemeExtension，集中管理画布、悬浮面与圆角 Token
│   │   └── slate_motion.dart                 # M3E 弹簧曲线 SlateSpringCurve 与动效常量
│   ├── utils/
│   │   ├── platform_utils.dart               # macOS / Windows 平台判断与修饰键映射
│   │   └── window_service.dart               # 原生无边框窗口控制通道：全屏、最大化、最小化、关闭与拖拽
│   └── widgets/                              # 通用 M3E 与画布组件
│       ├── canvas_floating_bar.dart          # 悬浮工具条容器
│       ├── canvas_laser_overlay.dart         # 白板与导图共用的课堂激光笔覆盖层
│       ├── canvas_minimap.dart               # 通用小地图组件
│       ├── m3e_connected_button_group.dart   # M3E 连通按钮组
│       ├── m3e_split_button.dart             # M3E 拆分按钮
│       ├── slate_menu.dart                   # 统一桌面端弹出菜单样式
│       ├── slate_text_prompt_dialog.dart     # 文本输入弹窗
│       ├── slate_toast.dart                  # 轻量底部提示条
│       └── window_chrome.dart                # 窗口顶栏拖拽区与 Windows 原生风格控制按钮
├── features/
│   ├── workspace/
│   │   ├── workspace_controller.dart         # 多标签生命周期、自动保存、本地/WebDAV 文件树、演示模式与设置状态
│   │   └── widgets/
│   │       ├── slate_top_bar.dart            # 无边框顶部标签栏与文档操作入口
│   │       ├── slate_sidebar.dart            # 可调节宽度侧边栏，含本地/WebDAV 可展开目录树与最近文件
│   │       ├── slate_export_dialog.dart      # 统一 M3E 导出对话框，支持 PNG 1x/2x/3x、SVG 与 .smm
│   │       ├── slate_settings_dialog.dart    # 分类设置弹窗：常规、存储、安全与关于
│   │       └── webdav_config_dialog.dart     # 内网 WebDAV 节点配置与连通性测试弹窗
│   ├── whiteboard/
│   │   ├── slate_markdraw_controller.dart    # 扩展 MarkdrawController，负责增强交互、素材库与脏状态上报
│   │   ├── whiteboard_view.dart              # 白板视图容器，集成 MarkdrawEditor、激光笔与小地图
│   │   └── widgets/
│   │       ├── whiteboard_floating_toolbar.dart  # 白板悬浮工具栏
│   │       ├── whiteboard_property_panel.dart    # 图元属性面板
│   │       ├── whiteboard_library_panel.dart     # 素材库管理与复用面板
│   │       ├── whiteboard_minimap.dart           # 白板小地图适配
│   │       └── whiteboard_group_icons.dart       # 自定义分组与图层矢量工具图标
│   └── mindmap/
│       ├── mindmap_view.dart                 # 导图视图容器，封装 MindMapWidget、聚焦、只读、激光笔与小地图
│       └── widgets/
│           ├── mindmap_floating_toolbar.dart     # 导图悬浮工具栏
│           ├── mindmap_canvas_style_panel.dart   # 导图画布背景与主题样式面板
│           ├── mindmap_icon_picker_dialog.dart   # 矢量节点图标选择器
│           └── mindmap_minimap.dart              # 导图小地图适配
└── data/
    ├── storage/
    │   ├── slate_data_paths.dart             # 标准模式 ~/.slate 与便携模式 <app_dir>/slate_data 统一路径解析
    │   ├── local_file_repository.dart        # 本地文件读写、原子写入、目录扫描与二进制导出
    │   ├── recent_files_store.dart           # 工作区状态、最近文件与偏好设置持久化至 workspace_state.json
    │   └── whiteboard_library_store.dart     # 白板素材库持久化与 .excalidrawlib / .markdrawlib 读写
    ├── remote/
    │   ├── webdav_client.dart                # 纯 dart:io 轻量 WebDAV 客户端，支持 PROPFIND/GET/PUT/MKCOL/MOVE/HEAD
    │   ├── webdav_config.dart                # WebDAV 节点配置模型与 remote_endpoints.json 持久化
    │   ├── remote_cache_store.dart           # 内网文件本地优先缓存与 ETag/Last-Modified 元数据
    │   ├── credential_vault.dart             # PBKDF2-HMAC-SHA256 + AES-256-GCM 加密凭据保险库 vault.enc
    │   └── trusted_device_store.dart         # 本机可信设备密钥存储 trusted_device.enc 与 .device_key
    └── adapters/
        ├── mindmap_format_adapter.dart       # 导图格式转换抽象接口
        └── simple_mind_map_adapter.dart      # simple-mind-map .smm/.json 双向适配器

packages/
└── mind_map_flutter/                         # 基于 1.1.1 的本地覆写包，扩展矢量节点图标与独立测试集
```

---

## 3. 核心模块划分

### 3.1 Workspace Shell 应用壳层
- `SlateShell` 与 `WorkspaceController` 管理多标签页打开、切换、关闭与未保存标记 `isDirty`，维护本地与 WebDAV 可展开目录树、自动保存定时器，以及侧边栏展开态与宽度、课堂演示模式、主题模式等全局 UI 状态。
- 通过 `IndexedStack` 维持已打开标签页的视图与控制器实例，切换标签页时不丢失撤销栈与视口缩放位置。
- `WindowService` 通过 MethodChannel 与 macOS / Windows 原生层通信，支持无边框窗口拖拽、交通灯或窗口控制按钮与全屏状态同步。

### 3.2 Whiteboard 白板模块
- 通过 `SlateMarkdrawController` 封装与扩展 [markdraw](https://pub.dev/packages/markdraw) 提供的 `MarkdrawController`，配合 `WhiteboardView` 与自定义 M3E 悬浮工具栏、属性面板、素材库面板、小地图及激光笔覆盖层实现完整白板体验。
- 课堂演示模式下动态收起壳层与属性面板，仅保留极简悬浮控制。
- 仅在场景变更时向 `WorkspaceController` 上报 `isDirty = true`，不触发整页重建。

### 3.3 MindMap 思维导图模块
- 在 `pubspec.yaml` 中通过 `dependency_overrides` 指向本地 `packages/mind_map_flutter`，在 `1.1.1` 基础上扩展了矢量节点图标。
- `MindMapView` 直接持有 `MindMapController` 与 `MindMapWidget`，监听 `controller.eventStream` 同步脏状态，并集成悬浮工具栏、画布样式面板、图标选择器、聚焦模式、只读演示开关、小地图、激光笔与 PNG/SMM 导出。

---

## 4. 状态管理方案

遵循“轻量、低开销、零多余框架依赖”的原则，**不引入 Riverpod / BLoC / Redux 等重型状态管理库**，采用两级原生机制：

1. **低频应用壳层状态**：使用 Flutter 原生 `ChangeNotifier` 实现 `WorkspaceController`，配合 `ValueNotifier` 与 `ListenableBuilder` / `ValueListenableBuilder` 驱动标签栏、侧边栏与演示模式切换。
2. **高频编辑器画布状态**：由 `MarkdrawController` 与 `MindMapController` 各自内部自治管理图元树、选中态、缩放矩阵与撤销重做历史栈，彻底隔离高频手势重绘与壳层 UI。

---

## 5. 本地文件存储规范

### 5.1 文件扩展名与格式约定

| 文档类型 | 默认扩展名 | 底层格式 | 说明 |
| :--- | :--- | :--- | :--- |
| **白板文档** | `.excalidraw` | Excalidraw JSON | 通过 `markdraw` 的 `DocumentFormat.excalidraw` 原生读写，可直接与 Excalidraw 生态互通 |
| **白板素材库** | `.excalidrawlib` / `.markdrawlib` | Excalidraw / Markdraw Library JSON | 通过 `WhiteboardLibraryStore` 持久化至 `whiteboard_library.excalidrawlib`，支持导入 `.excalidrawlib` / `.markdrawlib` 与导出 `.excalidrawlib` |
| **白板文本格式** | `.markdraw` | Markdown + `sketch` 代码块 | 可选的人类可读格式，适合 Git Diff 版本管理 |
| **思维导图文档** | `.slate.mm.json` | Slate 封装 JSON | 外层记录格式版本与元数据，内层承载 `mind_map_flutter` 导出的标准 JSON |
| **外部导入导图** | `.smm` / `.json` | SimpleMindMap JSON | 通过适配层转换后导入为 Slate 导图，或从 Slate 导图反向导出 |

### 5.2 `.slate.mm.json` 导图封装格式示例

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

### 5.3 本地目录组织、便携模式与安全写入
- **单文件优先**：用户可在任意本地目录如 `~/Documents/Courses/CS101/` 自由混放 `.excalidraw` 与 `.slate.mm.json` 文件，无需专有数据库或索引文件。
- **双模式应用数据目录**：由 `SlateDataPaths` 统一解析：
  - **便携模式**：当程序目录旁存在可写 `slate_data/` 目录时自动启用，`workspace_state.json`、`remote_endpoints.json`、`vault.enc`、`whiteboard_library.excalidrawlib` 与 `remote_cache/` 随目录迁移，适合 U 盘与教室还原机。
  - **标准模式**：macOS 默认落盘至 `~/.slate/`，Windows 默认落盘至 `%APPDATA%\.slate`。本机可信设备密钥 `trusted_device.enc` 与 `.device_key` 始终仅存于本机用户目录，不随便携目录携带。
- **原子写入**：保存文件时先写入同目录临时文件 `<filename>.tmp`，校验写入完成后再原子重命名替换目标文件，防止授课中途断电或崩溃导致板书损坏。

---

## 6. `simple-mind-map` 数据转换适配层设计

为支持从 [SimpleMindMap](https://wanglin2.github.io/mind-map-docs/course/course17.html) 迁移历史课件，在 `lib/data/adapters/` 中实现了标准化格式转换接口与双向适配器。

### 6.1 抽象接口定义

```dart
/// 转换诊断信息，记录降级或忽略的非兼容字段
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
1. **完整配置态**：包含顶层 `root` 字段，结构为 `{ "root": { "data": {...}, "children": [...] }, "layout": "...", "theme": {...}, "view": {...} }`。
2. **纯树数据态**：直接以节点对象作为根，结构为 `{ "data": { "text": "...", ... }, "children": [...] }`。

适配层处理规则：
- **入口归一化**：若 `rawJson.containsKey('root')` 则取 `rawJson['root']` 作为根节点，否则直接将 `rawJson` 视为根节点。
- **核心字段映射**：
  - `node.data.uid` -> `NodeData.id`，缺失时自动生成 UUID
  - `node.data.text` -> `NodeData.topic`，当 `richText: true` 含 HTML 标签时先提取纯文本并在 `ConversionReport.warnings` 中记录提示
  - `node.data.hyperlink` -> 节点超链接
  - `node.data.tag` -> 节点标签列表
  - `node.data.image` -> 节点图片
  - `node.data.expand` -> 节点展开/折叠状态
  - `node.children` -> 递归映射为 `NodeData.children`
- **无损降级策略**：对于 `mind_map_flutter` 暂不直接渲染的数学公式、外框或主题细节等扩展属性，转换时记录警告，必要时可透传保留在元信息字段中避免静默丢失。

---

## 7. M3E 主题与设计 Token 架构

为在保持轻量、克制、零重型 UI 框架的前提下落地 [Material 3 Expressive](https://m3.material.io/get-started) 规范，采用 `material_ui` + `ThemeData(useMaterial3: true)` + `ThemeExtension` + 轻量弹簧组件封装方案：

### 7.1 科技蓝 ColorScheme 与扩展 Token
- **手工校准冷灰蓝色板**：未采用默认 `ColorScheme.fromSeed`，避免 `tonalSpot` 生成偏紫或偏红底色；在 `SlateTheme` 中以科技蓝 `#2563EB` 为锚点手工校准浅色与深色两套冷灰蓝 `ColorScheme` 与 5 级 `surfaceContainer*` 色阶，使壳层、侧边栏、悬浮条与画布色调统一。
- **`SlateDesignTokens` 扩展**：继承 `ThemeExtension`，集中管理框架未内置的画布与 M3E 扩展变量：
  - 画布与悬浮面：`canvasBackground`、`canvasBackgroundHex`、`canvasGridColor`、`floatingSurface`
  - 形态圆角：全圆角 `pillRadius = 999.0`、选中态形变圆角 `selectedMorphRadius = 12.0`、悬浮条圆角 `floatingBarRadius = 28.0`
  - 边框与微分隔：低饱和度细线 `subtleOutline`，避免重阴影
- **双核编辑器主题桥接**：将 `ThemeMode` 与 `SlateDesignTokens` 统一透传至 `MarkdrawEditor` 与 `MindMapWidget` 的 `MindMapTheme` 浅色/深色映射，保证壳层与画布视觉一致。

### 7.2 弹簧动效封装
- `slate_motion.dart` 基于 Flutter 原生 `SpringDescription` 与 `SpringSimulation` 实现 `SlateSpringCurve` 及统一动效预设：
  - `SlateMotion.spatialFast`、`SlateMotion.spatialDefault` 与 `SlateMotion.spatialCurve`：用于悬浮工具条、缩放与徽章位移动效。
  - `SlateMotion.spatialDefaultCurve`、`SlateMotion.effectsFast` 与 `SlateMotion.effectsCurve`：用于侧边栏与目录树展开，以及颜色、透明度与圆角形变，平滑减速无回弹过冲。
- 通过 `SlateMotion.resolveDuration(context)` 统一读取 `MediaQuery.disableAnimationsOf(context)`，在系统开启减弱动态效果时自动降级为 `Duration.zero`。

---

## 8. 桌面端平台适配要点

- **无边框窗口与原生控制**：通过 `WindowService` 对接 macOS 的 `MainFlutterWindow.swift` 与 Windows 的 `flutter_window.cpp` 原生窗口通道，实现无边框标题栏、窗口拖拽、全屏状态感知及双平台窗口控制按钮适配。
- **快捷键与菜单映射**：通过 `platform_utils.dart` 统一抽象主修饰键，在 macOS 映射为 `Cmd`、在 Windows 映射为 `Ctrl`，适配系统原生文本编辑与窗口关闭习惯。
- **本地文件权限与沙盒**：使用原生文件选择器打开/保存本地课件；`macos/Runner/DebugProfile.entitlements` 与 `Release.entitlements` 已配置 App Sandbox、`com.apple.security.files.user-selected.read-write` 用户选定文件读写权限与 `com.apple.security.network.client` 出站网络权限。
- **高分屏与字体渲染**：兼容 macOS Retina 与 Windows 10/11 的 125% / 150% / 200% 多缩放倍率矢量绘制清晰度，确保中文板书与导图节点在双平台字体渲染一致。

---

## 9. Headscale 虚拟内网存储架构

面向已在 Headscale 虚拟内网中部署群晖 NAS WebDAV 或 OpenList 的场景，Slate 通过纯 `dart:io` `HttpClient` 实现零第三方网络/XML 依赖的轻量 WebDAV 存取层：

- **连接配置与协议支持**：`WebDavConfig` 保存 `100.64.x.x` 或 MagicDNS 域名形式的内网节点 URL、基础路径与「允许内网自签名证书」选项；`WebDavClient` 支持 `PROPFIND`、`GET`、`PUT`、`MKCOL`、`MOVE` 重命名与 `HEAD`/`ETag` 校验。
- **加密凭据保险库与可信设备**：WebDAV 密码不以明文落盘，由 `CredentialVault` 通过 PBKDF2-HMAC-SHA256 + AES-256-GCM 加密写入 `vault.enc`；在个人设备上可通过 `TrustedDeviceStore` 将解锁密钥安全保存在本机用户目录的 `trusted_device.enc` 与 `.device_key` 中，实现启动自动解锁而不随便携目录外泄。
- **本地优先缓存**：远端文件拉取后由 `RemoteCacheStore` 原子写入本地缓存目录并记录对应 `ETag` 与 `Last-Modified`；保存操作优先原子写入本地缓存，再异步通过 `PUT` 推送至内网 WebDAV，确保教室弱网或断网时授课不中断。
- **冲突检测**：上传前先校验远端 `ETag` 是否与上次拉取一致；若检测到其他设备已更新，弹窗提示用户选择「覆盖远端」或「另存为新副本」。
