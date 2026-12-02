# Slate 分阶段开发路线图（ROADMAP）

本路线图围绕“先跑通双核编辑、再夯实本地文件与迁移生态、最后打磨课堂演示体验”的节奏推进，确保每个阶段都可独立编译运行与验证。

---

## Phase 1：双核 MVP 跑通

**目标**：搭建干净的纯 Flutter 桌面端壳层，打通白板与思维导图双核心编辑闭环及基础本地文件读写。

### 核心任务
- [x] **工程与平台脚手架**：已完成 macOS 与 Windows 10+ 原生平台目录生成及 `flutter pub get` 依赖解析。
- [x] **M3E 科技蓝基础主题**：搭建 `SlateTheme`（Seed `#2563EB`）与 `SlateDesignTokens`，统一浅色/深色 Surface Container 色阶与基础圆角规范。
- [x] **扁平应用壳层**：实现极简顶部栏与模式切换框架，支持新建空白白板或新建空白思维导图。
- [x] **白板模块接入**：集成 `MarkdrawEditor` 与 `MarkdrawController`，跑通基础绘图、手绘样式、撤销重做与缩放平移。
- [x] **导图模块接入**：集成 `MindMapWidget` 与 `MindMapController`，跑通节点增删改、拖拽重组、折叠展开与撤销重做。
- [x] **基础文件 I/O**：实现单文件的本地打开与保存（白板 `.excalidraw`、导图 `.slate.mm.json`）。

### 阶段验收标准（DoD）
- 在 macOS 与 Windows 10+ 平台均可顺利启动并流畅绘制白板与编辑思维导图。
- 保存后的 `.excalidraw` 文件可在外部 Excalidraw 工具中正常打开，导图文件重启应用后可无损重新加载。

---

## Phase 2：文件管理与数据迁移适配

**目标**：完善多文档本地工作流，提供可靠的文件保护机制，并落地 `simple-mind-map` 数据迁移能力。

### 核心任务
- [x] **多标签页管理**：实现多文档 Tab 栏（同时打开多个白板与导图）、未保存状态指示、标签页保活与关闭前未保存提醒。
- [x] **本地工作区侧边栏**：支持绑定本地课程文件夹浏览 `.excalidraw` / `.slate.mm.json` 文件，维护最近打开文件列表。
- [x] **原子写入与自动保存**：实现 `.tmp` 原子替换写入机制，支持可配置的自动保存间隔。
- [x] **多格式导出**：打通白板导出 PNG / SVG、导图导出高清 PNG（2x/3x）。
- [x] **数据迁移适配层**：实现 `MindMapFormatAdapter` 接口与 `SimpleMindMapAdapter`，支持 `.smm` / `.json`（含完整配置态与纯树数据态）导入转换、反向导出及转换报告提示，并编写完整单元测试。

### 阶段验收标准（DoD）
- 同时打开 5+ 个白板/导图标签页切换无卡顿，不丢失各自视口位置与撤销历史。
- 可正确导入典型的 `simple-mind-map` 课件文件，节点层级、文本、标签与超链接映射准确，测试覆盖核心边界用例。

---

## Phase 3：课堂教学增强与体验打磨

**目标**：围绕真实授课场景深度优化演示体验、快捷键效率、平板触控与桌面端分发质量。

### 核心任务
- [x] **纯净课堂演示模式**：一键进入/退出全屏演示模式，自动隐藏侧边栏与多余面板，提供极简悬浮工具条（Floating Toolbar）与科技蓝高对比度明暗投影主题。
- [x] **M3E 表现力细节打磨**：完善连通按钮组（Button Groups）、拆分按钮（Split Button）、选中态圆角形变（Shape Morphing）及弹簧物理动效（支持系统减弱动态效果降级）。
- [x] **导图聚焦与只读讲解**：完善导图聚焦模式（Focus Mode）快捷切换、节点平滑居中定位与防误触只读浏览模式。
- [x] **完整快捷键体系**：对齐 `SPEC.md` 落地双平台快捷键分发（macOS `Cmd` / Windows `Ctrl`），提供快捷键速查浮层。
- [x] **白板素材库管理**：集成 `.excalidrawlib` 教学常用图形库导入与复用。
- [ ] **桌面端双平台体验调优**：验证 macOS Retina 与 Windows 10/11 多倍 HiDPI 缩放表现、中文字体渲染一致性及 macOS 沙盒文件读写权限。
- [ ] **性能调优与打包分发**：针对大画布/百节点导图做帧率与内存压测，配置 macOS（`.app`/`.dmg`）与 Windows 10+（`.exe`/`.msix`）本地安装包构建脚本。

### 阶段验收标准（DoD）
- 在 45 分钟连续模拟授课中（频繁切换白板与导图、缩放、聚焦、保存），无明显内存泄漏或掉帧。
- 桌面端全流程可通过纯键盘快捷键高效操作，支持一键打包输出可安装客户端。

---

## Phase 4：Headscale 虚拟内网存储（WebDAV + 本地优先缓存）

**目标**：在不引入公网云服务与重型 SDK 的前提下，直接通过 Headscale 虚拟内网对接群晖 NAS / OpenList 提供的 WebDAV 服务，实现「本地离线可用 + 内网多端同步」的画布存取闭环。

### 核心任务
- [x] **macOS 出站网络权限**：为 `DebugProfile.entitlements` 与 `Release.entitlements` 补充 `com.apple.security.network.client = true`。
- [x] **纯 Dart 轻量 WebDAV 客户端**：基于 `dart:io` `HttpClient` 实现 `PROPFIND`（目录列举）、`GET`（下载）、`PUT`（上传）、`MKCOL`（建目录）与 `HEAD`/`ETag` 检查，支持 Basic Auth、Headscale IP/MagicDNS 地址以及内网自签名 HTTPS 证书开关。
- [x] **本地优先缓存与冲突保护**：所有内网画布打开时落盘至本地缓存目录（原子写入）；保存时先写本地缓存再后台异步 `PUT` 至 NAS，上传前校验远端 `ETag` / `Last-Modified`，发生多端修改冲突时提示用户选择覆盖或另存副本。
- [x] **侧边栏「内网画布库」与连接配置**：在 M3E 侧边栏新增「本地 / 内网 WebDAV」切换视图、内网节点配置弹窗（地址、目录、账号密码、连通性测试）、在线/离线状态指示与手动刷新同步按钮。
- [x] **WebDAV 协议解析与缓存同步单元测试**：覆盖 XML `multistatus` 解析、路径拼接、ETag 冲突检测与离线回退逻辑。

### 阶段验收标准（DoD）
- 可通过 Headscale 内网 IP 或 MagicDNS 连接群晖 NAS / OpenList WebDAV，列出并打开 `.excalidraw`、`.slate.mm.json` 与 `.smm` 文件。
- 授课中途断开 Headscale 网络时仍可正常编辑与保存至本地缓存，恢复网络后一键同步回 NAS 且不丢失数据。
