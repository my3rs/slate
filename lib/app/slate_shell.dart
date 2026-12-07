import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show AppExitResponse;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/models/document_type.dart';
import '../core/models/tab_document.dart';
import '../core/theme/slate_motion.dart';
import '../core/widgets/slate_toast.dart';
import '../core/widgets/window_chrome.dart';
import '../core/theme/slate_tokens.dart';
import '../core/utils/platform_utils.dart';
import '../core/utils/window_service.dart';
import '../data/remote/webdav_client.dart';
import '../features/mindmap/mindmap_view.dart';
import '../features/whiteboard/whiteboard_view.dart';
import '../features/workspace/widgets/slate_export_dialog.dart';
import '../features/workspace/widgets/slate_save_document_dialog.dart';
import '../features/workspace/widgets/slate_settings_dialog.dart';
import '../features/workspace/widgets/slate_sidebar.dart';
import '../features/workspace/widgets/slate_top_bar.dart';
import '../features/workspace/workspace_controller.dart';
import 'shortcuts/shortcuts_help_dialog.dart';

enum _CloseDirtyTabDecision { cancel, discard, saveAndClose }

enum _RemoteConflictDecision { cancel, saveAsCopy, overwriteRemote }

class _PreparedSaveTarget {
  const _PreparedSaveTarget({
    this.saveAs = false,
    this.suggestedFileName,
    this.initialDirectory,
  });

  final bool saveAs;
  final String? suggestedFileName;
  final String? initialDirectory;
}

/// Main desktop workspace shell coordinating shortcuts, sidebar, multi-tab
/// preservation, unsaved-change protection, WebDAV conflict resolution,
/// export/library actions, and auto-fading classroom presentation mode.
class SlateShell extends StatefulWidget {
  const SlateShell({
    super.key,
    required this.workspace,
  });

  final WorkspaceController workspace;

  @override
  State<SlateShell> createState() => _SlateShellState();
}

class _SlateShellState extends State<SlateShell> {
  Timer? _presentationFadeTimer;
  bool _presentationControlsDimmed = false;
  bool _didCheckFirstRun = false;
  bool _isSaving = false;
  bool _isHandlingExitRequest = false;
  bool _isResizingSidebar = false;
  double _sidebarDragStartX = 0;
  double _sidebarDragStartWidth = WorkspaceController.defaultSidebarWidth;
  late final AppLifecycleListener _lifecycleListener;

  WorkspaceController get workspace => widget.workspace;

  @override
  void initState() {
    super.initState();
    WindowService.instance.ensureInitialized();
    workspace.addListener(_onWorkspaceChanged);
    _lifecycleListener = AppLifecycleListener(
      onExitRequested: _handleExitRequested,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeShowFirstRunModeDialog();
    });
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    workspace.removeListener(_onWorkspaceChanged);
    _presentationFadeTimer?.cancel();
    super.dispose();
  }

  void _onWorkspaceChanged() {
    if (_isResizingSidebar &&
        (!workspace.isSidebarOpen || workspace.isPresentationMode)) {
      setState(() => _isResizingSidebar = false);
    }
    if (workspace.isPresentationMode) {
      _wakePresentationControls();
    } else {
      _presentationFadeTimer?.cancel();
      if (_presentationControlsDimmed) {
        setState(() => _presentationControlsDimmed = false);
      }
    }
  }

  void _finishSidebarResize() {
    if (!_isResizingSidebar) return;
    setState(() => _isResizingSidebar = false);
    workspace.setSidebarWidth(workspace.sidebarWidth, persist: true);
  }

  Future<void> _maybeShowFirstRunModeDialog() async {
    if (_didCheckFirstRun || !mounted) return;
    _didCheckFirstRun = true;
    if (!workspace.needsFirstRunModeChoice) return;

    final colorScheme = Theme.of(context).colorScheme;
    final choosePortable = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('选择数据存放位置'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _FirstRunOptionCard(
                  icon: Icons.usb_rounded,
                  title: '便携模式',
                  subtitle: '存放在程序同级 slate_data 目录，适合 U 盘或教室电脑',
                  accent: colorScheme.primary,
                  onTap: () => Navigator.of(dialogContext).pop(true),
                ),
                const SizedBox(height: 10),
                _FirstRunOptionCard(
                  icon: Icons.computer_rounded,
                  title: '本机模式',
                  subtitle: '存放在本机用户目录，适合个人电脑日常使用',
                  accent: colorScheme.onSurfaceVariant,
                  onTap: () => Navigator.of(dialogContext).pop(false),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted) return;
    if (choosePortable == true) {
      try {
        final msg = await workspace.initializePortableMode();
        if (mounted) _showFeedback(context, msg);
      } catch (e) {
        await workspace.confirmStandardMode();
        if (mounted) {
          _showFeedback(context, '便携目录不可写，已切换为本机模式：$e', isError: true);
        }
      }
    } else {
      await workspace.confirmStandardMode();
    }
  }

  void _wakePresentationControls() {
    _presentationFadeTimer?.cancel();
    if (_presentationControlsDimmed) {
      setState(() => _presentationControlsDimmed = false);
    }
    _presentationFadeTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && workspace.isPresentationMode) {
        setState(() => _presentationControlsDimmed = true);
      }
    });
  }

  Future<void> _handleOpen(BuildContext context) async {
    try {
      final msg = await workspace.openFromDisk();
      if (msg != null && context.mounted) {
        _showFeedback(context, msg);
      }
    } catch (e) {
      if (context.mounted) {
        _showFeedback(context, '打开文件失败：$e', isError: true);
      }
    }
  }

  Future<void> _handleOpenFilePath(BuildContext context, String path) async {
    try {
      final msg = await workspace.openFileAtPath(path);
      if (msg != null && context.mounted) {
        _showFeedback(context, msg);
      }
    } catch (e) {
      if (context.mounted) {
        _showFeedback(context, '无法打开文件：$e', isError: true);
      }
    }
  }

  Future<void> _handleOpenRemoteEntry(
    BuildContext context,
    WebDavRemoteEntry entry,
  ) async {
    try {
      final msg = await workspace.openRemoteFile(entry);
      if (context.mounted) {
        _showFeedback(context, msg);
      }
    } catch (e) {
      if (context.mounted) {
        _showFeedback(context, '打开内网文件失败：$e', isError: true);
      }
    }
  }

  Future<void> _handleSyncPendingRemote(BuildContext context) async {
    try {
      final msg = await workspace.syncPendingRemoteTabs();
      if (context.mounted) {
        _showFeedback(context, msg);
      }
    } catch (e) {
      if (context.mounted) {
        _showFeedback(context, '同步内网缓存失败：$e', isError: true);
      }
    }
  }

  /// Prompts for a filename and target folder on first save when the active
  /// storage mode has a workspace directory (local folder or WebDAV profile).
  Future<_PreparedSaveTarget?> _ensureSaveTarget(
    BuildContext context,
    TabDocument tab, {
    required bool saveAs,
  }) async {
    if (saveAs) return const _PreparedSaveTarget(saveAs: true);
    final hasTarget = tab.isRemote || (tab.filePath?.isNotEmpty ?? false);
    if (hasTarget) return const _PreparedSaveTarget();

    final targetLabel = workspace.currentSaveTargetLabel;
    if (targetLabel == null) return const _PreparedSaveTarget();

    final selection = await SlateSaveDocumentDialog.show(
      context,
      workspace: workspace,
      document: tab,
    );
    if (selection == null) return null;

    if (selection.kind == SlateSaveTargetKind.systemPicker) {
      return _PreparedSaveTarget(
        saveAs: true,
        suggestedFileName: '${selection.fileName}${tab.type.defaultExtension}',
        initialDirectory: selection.initialDirectory,
      );
    }

    final bound = workspace.storageSourceMode == StorageSourceMode.webdav
        ? workspace.bindTabToRemoteFolder(
            tab.id,
            selection.fileName,
            remoteSubPath: selection.folderPath,
          )
        : workspace.bindTabToLocalFolder(
            tab.id,
            selection.fileName,
            folderPath: selection.folderPath,
          );
    return bound ? const _PreparedSaveTarget() : null;
  }

  Future<void> _handleSave(BuildContext context, {bool saveAs = false}) async {
    if (_isSaving) return;
    final activeTab = workspace.activeTab;
    if (activeTab == null) return;
    _isSaving = true;
    try {
      final prepared =
          await _ensureSaveTarget(context, activeTab, saveAs: saveAs);
      if (prepared == null || !context.mounted) return;
      final msg = await workspace.saveActiveTab(
        saveAs: prepared.saveAs,
        suggestedFileName: prepared.suggestedFileName,
        initialDirectory: prepared.initialDirectory,
      );
      if (msg != null && context.mounted) {
        _showFeedback(context, msg);
      }
    } on WebDavConflictException catch (conflict) {
      if (!context.mounted) return;
      await _resolveRemoteConflict(context, activeTab.id, conflict);
    } catch (e) {
      if (context.mounted) {
        _showFeedback(context, '保存文件失败：$e', isError: true);
      }
    } finally {
      _isSaving = false;
    }
  }

  Future<void> _resolveRemoteConflict(
    BuildContext context,
    String tabId,
    WebDavConflictException conflict,
  ) async {
    final decision = await showDialog<_RemoteConflictDecision>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('检测到内网文件冲突'),
          content: Text(
            '「${conflict.remotePath}」在你打开后已被其他设备修改。你的改动已安全保存在本地缓存，请选择同步方式：',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext)
                  .pop(_RemoteConflictDecision.cancel),
              child: const Text('取消'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(dialogContext)
                  .pop(_RemoteConflictDecision.saveAsCopy),
              child: const Text('另存为新副本'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext)
                  .pop(_RemoteConflictDecision.overwriteRemote),
              child: const Text('覆盖远端版本'),
            ),
          ],
        );
      },
    );

    if (decision == null || decision == _RemoteConflictDecision.cancel) return;
    try {
      final msg = decision == _RemoteConflictDecision.overwriteRemote
          ? await workspace.saveTabById(tabId, forceRemoteOverwrite: true)
          : await workspace.saveRemoteTabAsCopy(tabId);
      if (msg != null && context.mounted) {
        _showFeedback(context, msg);
      }
    } catch (e) {
      if (context.mounted) {
        _showFeedback(context, '冲突处理失败：$e', isError: true);
      }
    }
  }

  Future<void> _handleExportDocument(
    BuildContext context, {
    SlateExportFormat initialFormat = SlateExportFormat.png,
  }) async {
    final tab = workspace.activeTab;
    if (tab == null) return;

    final request = await SlateExportDialog.show(
      context,
      documentType: tab.type,
      documentTitle: tab.title,
      initialFormat: initialFormat,
    );
    if (request == null || !context.mounted) return;

    try {
      final String? msg = switch (request.format) {
        SlateExportFormat.png => await workspace.exportActiveAsPng(
            pixelRatio: request.quality.pixelRatio,
          ),
        SlateExportFormat.svg => await workspace.exportActiveAsSvg(),
        SlateExportFormat.simpleMindMap =>
          await workspace.exportActiveAsSimpleMindMap(),
      };
      if (msg != null && context.mounted) {
        _showFeedback(context, msg);
      }
    } catch (e) {
      if (context.mounted) {
        _showFeedback(context, '导出失败：$e', isError: true);
      }
    }
  }

  Future<void> _handleExportAction(
    BuildContext context,
    SlateExportAction action,
  ) async {
    if (action == SlateExportAction.exportDocument) {
      await _handleExportDocument(context);
      return;
    }
    if (action == SlateExportAction.toggleLibrary) {
      workspace.toggleWhiteboardLibrary();
      return;
    }
    try {
      final String? msg = switch (action) {
        SlateExportAction.exportDocument => null,
        SlateExportAction.toggleLibrary => null,
        SlateExportAction.importLibrary =>
          await workspace.importWhiteboardLibrary(),
        SlateExportAction.exportLibrary =>
          await workspace.exportWhiteboardLibrary(),
      };
      if (msg != null && context.mounted) {
        _showFeedback(context, msg);
      }
    } catch (e) {
      if (context.mounted) {
        _showFeedback(context, '操作失败：$e', isError: true);
      }
    }
  }

  Future<void> _handleExportLibraryItems(
    BuildContext context,
    Set<String> itemIds, {
    String? suggestedName,
  }) async {
    try {
      final msg = await workspace.exportWhiteboardLibrary(
        itemIds: itemIds,
        suggestedName: suggestedName,
      );
      if (msg != null && context.mounted) {
        _showFeedback(context, msg);
      }
    } catch (e) {
      if (context.mounted) {
        _showFeedback(context, '导出素材失败：$e', isError: true);
      }
    }
  }

  Future<AppExitResponse> _handleExitRequested() async {
    if (!mounted) return AppExitResponse.exit;
    if (_isHandlingExitRequest) return AppExitResponse.cancel;

    final unsavedTabs = workspace.tabs
        .where((t) => t.isDirty || (t.isRemote && t.pendingRemoteSync))
        .toList(growable: false);
    if (unsavedTabs.isEmpty) {
      return AppExitResponse.exit;
    }

    _isHandlingExitRequest = true;
    try {
      final contentText = unsavedTabs.length == 1
          ? '「${unsavedTabs.first.title}」尚未保存，退出前是否先保存？'
          : '以下 ${unsavedTabs.length} 个文档尚未保存，退出前是否先保存？\n${unsavedTabs.map((t) => '• ${t.title}').join('\n')}';

      final decision = await showDialog<_CloseDirtyTabDecision>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text('有未保存的改动'),
            content: Text(contentText),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext)
                    .pop(_CloseDirtyTabDecision.cancel),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext)
                    .pop(_CloseDirtyTabDecision.discard),
                child: const Text('不保存'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext)
                    .pop(_CloseDirtyTabDecision.saveAndClose),
                child: const Text('保存并退出'),
              ),
            ],
          );
        },
      );

      if (decision == null || decision == _CloseDirtyTabDecision.cancel) {
        return AppExitResponse.cancel;
      }
      if (decision == _CloseDirtyTabDecision.discard) {
        return AppExitResponse.exit;
      }

      for (final tab in unsavedTabs) {
        if (!mounted) return AppExitResponse.cancel;
        final prepared = await _ensureSaveTarget(context, tab, saveAs: false);
        if (prepared == null || !mounted) return AppExitResponse.cancel;
        try {
          final savedMsg = await workspace.saveTabById(
            tab.id,
            saveAs: prepared.saveAs,
            suggestedFileName: prepared.suggestedFileName,
            initialDirectory: prepared.initialDirectory,
          );
          if (savedMsg == null) {
            return AppExitResponse.cancel;
          }
        } on WebDavConflictException catch (conflict) {
          if (mounted) {
            await _resolveRemoteConflict(context, tab.id, conflict);
          }
          final updated = workspace.tabs
              .where((t) => t.id == tab.id)
              .firstOrNull;
          if (updated != null &&
              (updated.isDirty ||
                  (updated.isRemote && updated.pendingRemoteSync))) {
            return AppExitResponse.cancel;
          }
        } catch (e) {
          if (mounted) {
            _showFeedback(context, '保存失败，已取消退出：$e', isError: true);
          }
          return AppExitResponse.cancel;
        }
      }

      return AppExitResponse.exit;
    } finally {
      _isHandlingExitRequest = false;
    }
  }

  Future<void> _handleRequestCloseTab(BuildContext context, int index) async {
    if (index < 0 || index >= workspace.tabs.length) return;
    final tab = workspace.tabs[index];
    if (!tab.isDirty) {
      workspace.closeTab(index);
      return;
    }

    final decision = await showDialog<_CloseDirtyTabDecision>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('有未保存的改动'),
          content: Text('「${tab.title}」尚未保存，关闭前是否先保存？'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext)
                  .pop(_CloseDirtyTabDecision.cancel),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext)
                  .pop(_CloseDirtyTabDecision.discard),
              child: const Text('不保存'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext)
                  .pop(_CloseDirtyTabDecision.saveAndClose),
              child: const Text('保存并关闭'),
            ),
          ],
        );
      },
    );

    if (decision == null || decision == _CloseDirtyTabDecision.cancel) return;
    if (decision == _CloseDirtyTabDecision.discard) {
      workspace.closeTab(index);
      return;
    }

    if (!context.mounted) return;
    final prepared = await _ensureSaveTarget(context, tab, saveAs: false);
    if (prepared == null || !context.mounted) return;
    try {
      final savedMsg = await workspace.saveTabById(
        tab.id,
        saveAs: prepared.saveAs,
        suggestedFileName: prepared.suggestedFileName,
        initialDirectory: prepared.initialDirectory,
      );
      if (savedMsg != null) {
        final currentIdx = workspace.tabs.indexWhere((t) => t.id == tab.id);
        if (currentIdx != -1) {
          workspace.closeTab(currentIdx);
        }
        if (context.mounted) {
          _showFeedback(context, savedMsg);
        }
      }
    } on WebDavConflictException catch (conflict) {
      if (context.mounted) {
        await _resolveRemoteConflict(context, tab.id, conflict);
      }
    } catch (e) {
      if (context.mounted) {
        _showFeedback(context, '保存失败，已取消关闭：$e', isError: true);
      }
    }
  }

  void _showFeedback(
    BuildContext context,
    String message, {
    bool isError = false,
  }) {
    SlateToast.show(context, message, isError: isError);
  }

  Map<ShortcutActivator, VoidCallback> _buildShortcuts(BuildContext context) {
    final isMac = PlatformUtils.isMacOS;
    SingleActivator mod(LogicalKeyboardKey key, {bool shift = false}) {
      return SingleActivator(
        key,
        meta: isMac,
        control: !isMac,
        shift: shift,
      );
    }

    return <ShortcutActivator, VoidCallback>{
      mod(LogicalKeyboardKey.keyN): () =>
          workspace.createTab(DocumentType.whiteboard),
      mod(LogicalKeyboardKey.keyN, shift: true): () =>
          workspace.createTab(DocumentType.mindmap),
      mod(LogicalKeyboardKey.keyO): () => _handleOpen(context),
      mod(LogicalKeyboardKey.keyS): () => _handleSave(context),
      mod(LogicalKeyboardKey.keyS, shift: true): () =>
          _handleSave(context, saveAs: true),
      mod(LogicalKeyboardKey.keyW): () =>
          _handleRequestCloseTab(context, workspace.activeIndex),
      mod(LogicalKeyboardKey.backslash): workspace.toggleSidebar,
      mod(LogicalKeyboardKey.tab): workspace.selectNextTab,
      mod(LogicalKeyboardKey.tab, shift: true): workspace.selectPreviousTab,
      mod(LogicalKeyboardKey.keyF, shift: true):
          workspace.triggerActiveFocusMode,
      mod(LogicalKeyboardKey.digit0): workspace.triggerActiveResetZoom,
      mod(LogicalKeyboardKey.digit1, shift: true):
          workspace.triggerActiveZoomToFit,
      mod(LogicalKeyboardKey.slash): () => ShortcutsHelpDialog.show(context),
      mod(LogicalKeyboardKey.comma): () =>
          SlateSettingsDialog.show(context, workspace: workspace),
      const SingleActivator(LogicalKeyboardKey.escape):
          workspace.exitPresentationMode,
      for (int i = 0; i < 9; i++)
        mod(LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i)): () {
          if (i < workspace.tabs.length) {
            workspace.selectTab(i);
          }
        },
    };
  }

  @override
  Widget build(BuildContext context) {
    final windowService = WindowService.instance;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[workspace, windowService]),
      builder: (context, _) {
        final tokens = context.slateTokens;
        final colorScheme = Theme.of(context).colorScheme;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final isPresentation = workspace.isPresentationMode;
        final showSidebar = workspace.isSidebarOpen && !isPresentation;
        final hasMacTrafficLights =
            PlatformUtils.isMacOS && !windowService.isFullScreen;
        final showWindowsCaptions = PlatformUtils.isWindows;

        return CallbackShortcuts(
          bindings: _buildShortcuts(context),
          child: Focus(
            autofocus: true,
            child: Scaffold(
              body: LayoutBuilder(
                builder: (context, constraints) {
                  final maxSidebarWidth = math.min(
                    WorkspaceController.maxSidebarWidth,
                    math.max(
                      WorkspaceController.minSidebarWidth,
                      constraints.maxWidth - 360.0,
                    ),
                  );
                  final effectiveSidebarWidth = workspace.sidebarWidth
                      .clamp(
                        WorkspaceController.minSidebarWidth,
                        maxSidebarWidth,
                      )
                      .toDouble();

                  final toggleLeft =
                      hasMacTrafficLights ? kMacOSTrafficLightInset : 12.0;
                  final topBarLeadingInset =
                      showSidebar ? 12.0 : toggleLeft + 34.0 + 10.0;

                  return Stack(
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                      // Full-height left sidebar sliding strictly left-to-right
                      AnimatedContainer(
                        width: showSidebar ? effectiveSidebarWidth : 0,
                        duration: _isResizingSidebar
                            ? Duration.zero
                            : SlateMotion.resolveDuration(
                                context,
                                duration: SlateMotion.panelDuration,
                              ),
                        curve: SlateMotion.spatialDefaultCurve,
                        child: ClipRect(
                          child: OverflowBox(
                            minWidth: effectiveSidebarWidth,
                            maxWidth: effectiveSidebarWidth,
                            alignment: Alignment.centerRight,
                            child: Stack(
                              children: <Widget>[
                                Positioned.fill(
                                  child: RepaintBoundary(
                                    child: SlateSidebar(
                                      workspace: workspace,
                                      showTrafficLightHeader:
                                          hasMacTrafficLights,
                                      onOpenFilePath: (path) =>
                                          _handleOpenFilePath(context, path),
                                      onOpenRemoteEntry: (entry) =>
                                          _handleOpenRemoteEntry(
                                        context,
                                        entry,
                                      ),
                                      onSyncPendingRemote: () =>
                                          _handleSyncPendingRemote(context),
                                      onOpenSettings: () =>
                                          SlateSettingsDialog.show(
                                        context,
                                        workspace: workspace,
                                        initialSection: SettingsSection.storage,
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: 0,
                                  right: 0,
                                  bottom: 0,
                                  width: 6,
                                  child: _SidebarResizeHandle(
                                    key: const ValueKey<String>(
                                      'sidebar_resize_handle',
                                    ),
                                    isDragging: _isResizingSidebar,
                                    onDragStart: (details) {
                                      setState(() {
                                        _isResizingSidebar = true;
                                        _sidebarDragStartX =
                                            details.globalPosition.dx;
                                        _sidebarDragStartWidth =
                                            effectiveSidebarWidth;
                                      });
                                    },
                                    onDragUpdate: (details) {
                                      final delta = details.globalPosition.dx -
                                          _sidebarDragStartX;
                                      final nextWidth =
                                          (_sidebarDragStartWidth + delta)
                                              .clamp(
                                                WorkspaceController
                                                    .minSidebarWidth,
                                                maxSidebarWidth,
                                              )
                                              .toDouble();
                                      workspace.setSidebarWidth(nextWidth);
                                    },
                                    onDragEnd: (_) => _finishSidebarResize(),
                                    onDragCancel: _finishSidebarResize,
                                    onDoubleTap: workspace.resetSidebarWidth,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                  // Right main column: full-height Canvas with floating TopBar overlay
                  Expanded(
                    child: ClipRect(
                      child: Stack(
                        children: <Widget>[
                          Positioned.fill(
                            child: RepaintBoundary(
                              child: workspace.tabs.isEmpty
                                  ? _EmptyWorkspaceView(
                                      onCreateWhiteboard: () =>
                                          workspace.createTab(
                                        DocumentType.whiteboard,
                                      ),
                                      onCreateMindMap: () =>
                                          workspace.createTab(
                                        DocumentType.mindmap,
                                      ),
                                    )
                                  : IndexedStack(
                                      index: workspace.activeIndex,
                                      children: workspace.tabs.map((tab) {
                                        return RepaintBoundary(
                                          key: ValueKey<String>(tab.id),
                                          child: switch (tab.type) {
                                            DocumentType.whiteboard =>
                                              WhiteboardView(
                                                document: tab,
                                                workspace: workspace,
                                                onOpen: () =>
                                                    _handleOpen(context),
                                                onSave: () =>
                                                    _handleSave(context),
                                                onSaveAs: () => _handleSave(
                                                  context,
                                                  saveAs: true,
                                                ),
                                                onExportPng: () =>
                                                    _handleExportDocument(
                                                  context,
                                                  initialFormat:
                                                      SlateExportFormat.png,
                                                ),
                                                onExportSvg: () =>
                                                    _handleExportDocument(
                                                  context,
                                                  initialFormat:
                                                      SlateExportFormat.svg,
                                                ),
                                                onImportLibrary: () =>
                                                    _handleExportAction(
                                                  context,
                                                  SlateExportAction
                                                      .importLibrary,
                                                ),
                                                onExportLibrary: () =>
                                                    _handleExportAction(
                                                  context,
                                                  SlateExportAction
                                                      .exportLibrary,
                                                ),
                                                onExportLibraryItems: (
                                                  itemIds, {
                                                  suggestedName,
                                                }) =>
                                                    _handleExportLibraryItems(
                                                  context,
                                                  itemIds,
                                                  suggestedName: suggestedName,
                                                ),
                                              ),
                                            DocumentType.mindmap => MindMapView(
                                                document: tab,
                                                workspace: workspace,
                                              ),
                                          },
                                        );
                                      }).toList(growable: false),
                                    ),
                            ),
                          ),

                          // Floating top bar (tabs + Save/More + window chrome)
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: RepaintBoundary(
                              child: AnimatedSlide(
                                offset: isPresentation
                                    ? const Offset(0, -1)
                                    : Offset.zero,
                                duration: SlateMotion.resolveDuration(
                                  context,
                                  duration: SlateMotion.panelDuration,
                                ),
                                curve: SlateMotion.spatialDefaultCurve,
                                child: IgnorePointer(
                                  ignoring: isPresentation,
                                  child: SlateTopBar(
                                    workspace: workspace,
                                    leadingInset: topBarLeadingInset,
                                    showWindowsCaptionButtons:
                                        showWindowsCaptions,
                                    isWindowMaximized:
                                        windowService.isMaximized,
                                    onOpen: () => _handleOpen(context),
                                    onSave: () => _handleSave(context),
                                    onSaveAs: () =>
                                        _handleSave(context, saveAs: true),
                                    onRequestCloseTab: (index) =>
                                        _handleRequestCloseTab(context, index),
                                    onExportAction: (action) =>
                                        _handleExportAction(context, action),
                                    onShowShortcutsHelp: () =>
                                        ShortcutsHelpDialog.show(context),
                                    onOpenSettings: () =>
                                        SlateSettingsDialog.show(
                                      context,
                                      workspace: workspace,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Auto-fading M3E classroom presentation control pill
                          Positioned(
                            top: 14,
                            right: 16,
                                child: AnimatedSwitcher(
                                  duration: SlateMotion.resolveDuration(
                                    context,
                                    duration: SlateMotion.standardDuration,
                                  ),
                                  reverseDuration: SlateMotion.resolveDuration(
                                    context,
                                    duration: SlateMotion.fastDuration,
                                  ),
                                  transitionBuilder: (child, anim) {
                                    return FadeTransition(
                                      opacity: CurvedAnimation(
                                        parent: anim,
                                        curve: SlateMotion.effectsCurve,
                                      ),
                                      child: ScaleTransition(
                                        alignment: Alignment.topRight,
                                        scale: Tween<double>(
                                          begin: 0.92,
                                          end: 1.0,
                                        ).animate(
                                          CurvedAnimation(
                                            parent: anim,
                                            curve: SlateMotion.spatialCurve,
                                          ),
                                        ),
                                        child: child,
                                      ),
                                    );
                                  },
                                  child: isPresentation
                                      ? MouseRegion(
                                          key: const ValueKey<String>(
                                            'presentation_pill',
                                          ),
                                          onEnter: (_) =>
                                              _wakePresentationControls(),
                                          onHover: (_) =>
                                              _wakePresentationControls(),
                                          child: AnimatedOpacity(
                                            opacity:
                                                _presentationControlsDimmed
                                                    ? 0.22
                                                    : 1.0,
                                            duration:
                                                SlateMotion.resolveDuration(
                                              context,
                                              duration:
                                                  SlateMotion.standardDuration,
                                            ),
                                            curve: SlateMotion.effectsCurve,
                                            child: Material(
                                              color: tokens.floatingSurface,
                                              elevation: 3,
                                              shadowColor: colorScheme.shadow
                                                  .withValues(
                                                alpha: isDark ? 0.36 : 0.12,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(
                                                tokens.pillRadius,
                                              ),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 4,
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: <Widget>[
                                                    IconButton(
                                                      icon: Icon(
                                                        isDark
                                                            ? Icons
                                                                .light_mode_rounded
                                                            : Icons
                                                                .dark_mode_rounded,
                                                        size: 18,
                                                      ),
                                                      tooltip: isDark
                                                          ? '浅色模式'
                                                          : '深色模式',
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                      onPressed: () => workspace
                                                          .toggleThemeMode(
                                                        Theme.of(context)
                                                            .brightness,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 4),
                                                    FilledButton.tonalIcon(
                                                      onPressed: workspace
                                                          .exitPresentationMode,
                                                      icon: const Icon(
                                                        Icons
                                                            .fullscreen_exit_rounded,
                                                        size: 16,
                                                      ),
                                                      label: const Text('退出演示'),
                                                      style: FilledButton
                                                          .styleFrom(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        backgroundColor:
                                                            colorScheme
                                                                .primaryContainer,
                                                        foregroundColor:
                                                            colorScheme
                                                                .onPrimaryContainer,
                                                        shape:
                                                            RoundedRectangleBorder(
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(
                                                            tokens.pillRadius,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                      // Fixed-position sidebar toggle button: stays anchored at the exact
                      // same coordinates whether the sidebar is expanded, collapsed, or resized.
                      Positioned(
                        left: toggleLeft,
                        top: (kSlateTopBarHeight - 34.0) / 2,
                        child: AnimatedSlide(
                          offset: isPresentation
                              ? const Offset(0, -1.6)
                              : Offset.zero,
                          duration: SlateMotion.resolveDuration(
                            context,
                            duration: SlateMotion.panelDuration,
                          ),
                          curve: SlateMotion.spatialDefaultCurve,
                          child: IgnorePointer(
                            ignoring: isPresentation,
                            child: RepaintBoundary(
                              child: _SidebarToggleButton(
                                key: const ValueKey<String>(
                                  'sidebar_toggle_button',
                                ),
                                isOpen: showSidebar,
                                onPressed: workspace.toggleSidebar,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SidebarToggleButton extends StatefulWidget {
  const _SidebarToggleButton({
    super.key,
    required this.isOpen,
    required this.onPressed,
  });

  final bool isOpen;
  final VoidCallback onPressed;

  @override
  State<_SidebarToggleButton> createState() => _SidebarToggleButtonState();
}

class _SidebarToggleButtonState extends State<_SidebarToggleButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final floating = !widget.isOpen;
    final radius = floating
        ? (_isHovered ? tokens.selectedMorphRadius : tokens.pillRadius)
        : 10.0;

    return Tooltip(
      message: widget.isOpen
          ? '收起侧边栏 (${PlatformUtils.shortcutHint(r'\')})'
          : '展开侧边栏 (${PlatformUtils.shortcutHint(r'\')})',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: AnimatedContainer(
          duration: SlateMotion.resolveDuration(
            context,
            duration: SlateMotion.fastDuration,
          ),
          curve: SlateMotion.effectsCurve,
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: floating
                ? (_isHovered
                    ? colorScheme.surfaceContainerHigh
                    : colorScheme.surfaceContainer)
                : (_isHovered
                    ? colorScheme.surfaceContainerHigh
                    : colorScheme.surfaceContainerHigh.withValues(alpha: 0)),
            borderRadius: BorderRadius.circular(radius),
            boxShadow: floating
                ? <BoxShadow>[
                    BoxShadow(
                      color: colorScheme.shadow.withValues(
                        alpha: isDark ? 0.28 : 0.08,
                      ),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : const <BoxShadow>[],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onPressed,
              borderRadius: BorderRadius.circular(radius),
              splashFactory: NoSplash.splashFactory,
              splashColor: Colors.transparent,
              hoverColor: Colors.transparent,
              highlightColor: Colors.transparent,
              focusColor: Colors.transparent,
              child: Center(
                child: Transform.flip(
                  flipX: true,
                  child: Icon(
                    widget.isOpen
                        ? Icons.view_sidebar_rounded
                        : Icons.view_sidebar_outlined,
                    size: 18,
                    color: _isHovered
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarResizeHandle extends StatefulWidget {
  const _SidebarResizeHandle({
    super.key,
    required this.isDragging,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onDragCancel,
    required this.onDoubleTap,
  });

  final bool isDragging;
  final GestureDragStartCallback onDragStart;
  final GestureDragUpdateCallback onDragUpdate;
  final GestureDragEndCallback onDragEnd;
  final VoidCallback onDragCancel;
  final VoidCallback onDoubleTap;

  @override
  State<_SidebarResizeHandle> createState() => _SidebarResizeHandleState();
}

class _SidebarResizeHandleState extends State<_SidebarResizeHandle> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final active = widget.isDragging || _isHovered;

    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: widget.onDragStart,
        onHorizontalDragUpdate: widget.onDragUpdate,
        onHorizontalDragEnd: widget.onDragEnd,
        onHorizontalDragCancel: widget.onDragCancel,
        onDoubleTap: widget.onDoubleTap,
        child: Align(
          alignment: Alignment.centerRight,
          child: AnimatedContainer(
            duration: SlateMotion.resolveDuration(
              context,
              duration: SlateMotion.fastDuration,
            ),
            curve: SlateMotion.effectsCurve,
            width: widget.isDragging ? 2.5 : (active ? 2.0 : 1.0),
            color: widget.isDragging
                ? colorScheme.primary
                : (_isHovered
                    ? colorScheme.primary.withValues(alpha: 0.55)
                    : colorScheme.primary.withValues(alpha: 0)),
          ),
        ),
      ),
    );
  }
}

class _EmptyWorkspaceView extends StatelessWidget {
  const _EmptyWorkspaceView({
    required this.onCreateWhiteboard,
    required this.onCreateMindMap,
  });

  final VoidCallback onCreateWhiteboard;
  final VoidCallback onCreateMindMap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.slateTokens;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ColoredBox(
      color: tokens.canvasBackground,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.center,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/logo/slate_logo.png',
                      width: 36,
                      height: 36,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => Icon(
                        Icons.draw_rounded,
                        size: 26,
                        color: colorScheme.primary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '暂无打开的画布',
                  style: textTheme.titleSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: <Widget>[
                    Tooltip(
                      message: PlatformUtils.shortcutHint('N'),
                      child: FilledButton.tonalIcon(
                        onPressed: onCreateWhiteboard,
                        icon: Icon(DocumentType.whiteboard.icon, size: 17),
                        label: const Text('新建白板'),
                      ),
                    ),
                    Tooltip(
                      message: PlatformUtils.shortcutHint('Shift+N'),
                      child: FilledButton.tonalIcon(
                        onPressed: onCreateMindMap,
                        icon: Icon(DocumentType.mindmap.icon, size: 17),
                        label: const Text('新建导图'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FirstRunOptionCard extends StatelessWidget {
  const _FirstRunOptionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Material(
      color: colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 22, color: accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
