import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/document_type.dart';
import '../../../core/theme/slate_motion.dart';
import '../../../core/theme/slate_tokens.dart';
import '../../../core/widgets/slate_menu.dart';
import '../../../core/widgets/slate_text_prompt_dialog.dart';
import '../../../core/widgets/slate_toast.dart';
import '../../../core/widgets/window_chrome.dart';
import '../../../data/remote/webdav_client.dart';
import '../../../data/storage/local_file_repository.dart';
import '../workspace_controller.dart';
import 'slate_move_target_dialog.dart';

enum _SidebarCreateAction {
  whiteboard,
  mindmap,
  folder,
}

enum _SidebarFileMenuAction {
  moveTo,
  rename,
  delete,
}

enum _SidebarFolderMenuAction {
  createWhiteboard,
  createMindMap,
  createSubfolder,
  moveTo,
  rename,
}

@immutable
class _SidebarDragPayload {
  const _SidebarDragPayload({
    required this.path,
    required this.name,
    required this.icon,
    required this.isDirectory,
    required this.isRemote,
    this.localEntry,
    this.remoteEntry,
  });

  final String path;
  final String name;
  final IconData icon;
  final bool isDirectory;
  final bool isRemote;
  final WorkspaceFileEntry? localEntry;
  final WebDavRemoteEntry? remoteEntry;
}

/// Unified docked M3E navigation side panel extending all the way to the top
/// edge of the frameless window.
class SlateSidebar extends StatefulWidget {
  const SlateSidebar({
    super.key,
    required this.workspace,
    required this.onOpenFilePath,
    required this.onOpenRemoteEntry,
    required this.onSyncPendingRemote,
    required this.onOpenSettings,
    this.showTrafficLightHeader = false,
  });

  final WorkspaceController workspace;
  final ValueChanged<String> onOpenFilePath;
  final ValueChanged<WebDavRemoteEntry> onOpenRemoteEntry;
  final VoidCallback onSyncPendingRemote;
  final VoidCallback onOpenSettings;
  final bool showTrafficLightHeader;

  @override
  State<SlateSidebar> createState() => _SlateSidebarState();
}

class _SlateSidebarState extends State<SlateSidebar>
    with SingleTickerProviderStateMixin {
  static const Duration _listRevealDuration = Duration(milliseconds: 340);

  late final AnimationController _listRevealController;
  bool _isLocalRefreshing = false;
  bool _wasRemoteLoading = false;
  int _revealEpoch = 0;

  WorkspaceController get workspace => widget.workspace;
  ValueChanged<String> get onOpenFilePath => widget.onOpenFilePath;
  ValueChanged<WebDavRemoteEntry> get onOpenRemoteEntry =>
      widget.onOpenRemoteEntry;
  VoidCallback get onSyncPendingRemote => widget.onSyncPendingRemote;
  VoidCallback get onOpenSettings => widget.onOpenSettings;
  bool get showTrafficLightHeader => widget.showTrafficLightHeader;

  @override
  void initState() {
    super.initState();
    _listRevealController = AnimationController(
      vsync: this,
      duration: _listRevealDuration,
      value: 1.0,
    );
    _wasRemoteLoading = widget.workspace.isRemoteLoading;
    widget.workspace.addListener(_handleWorkspaceChanged);
  }

  @override
  void didUpdateWidget(covariant SlateSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspace != widget.workspace) {
      oldWidget.workspace.removeListener(_handleWorkspaceChanged);
      _wasRemoteLoading = widget.workspace.isRemoteLoading;
      widget.workspace.addListener(_handleWorkspaceChanged);
    }
  }

  void _handleWorkspaceChanged() {
    final isRemoteLoading = widget.workspace.isRemoteLoading;
    if (_wasRemoteLoading && !isRemoteLoading) {
      _triggerListReveal();
    }
    _wasRemoteLoading = isRemoteLoading;
  }

  void _triggerListReveal() {
    if (!mounted) return;
    _revealEpoch++;
    if (MediaQuery.disableAnimationsOf(context)) {
      _listRevealController.value = 1.0;
      return;
    }
    _listRevealController.forward(from: 0.0);
  }

  Future<void> _handleRefresh({required bool isWebDav}) async {
    if (isWebDav) {
      final epochBefore = _revealEpoch;
      await workspace.refreshRemoteFiles();
      if (mounted && _revealEpoch == epochBefore) {
        _triggerListReveal();
      }
      return;
    }

    if (_isLocalRefreshing) return;
    setState(() => _isLocalRefreshing = true);
    try {
      await workspace.refreshWorkspaceFiles();
    } finally {
      if (mounted) {
        setState(() => _isLocalRefreshing = false);
        _triggerListReveal();
      }
    }
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_handleWorkspaceChanged);
    _listRevealController.dispose();
    super.dispose();
  }

  Future<void> _handleCreateAction(
    BuildContext context,
    _SidebarCreateAction action, {
    required bool isWebDav,
  }) async {
    switch (action) {
      case _SidebarCreateAction.whiteboard:
        workspace.createTab(DocumentType.whiteboard);
      case _SidebarCreateAction.mindmap:
        workspace.createTab(DocumentType.mindmap);
      case _SidebarCreateAction.folder:
        await _handleCreateFolder(context, isWebDav: isWebDav);
    }
  }

  Future<void> _handleCreateFolder(
    BuildContext context, {
    required bool isWebDav,
    String? parentPath,
  }) async {
    final name = await SlateTextPromptDialog.show(
      context,
      title: parentPath == null ? '新建文件夹' : '新建子文件夹',
      labelText: '文件夹名称',
      confirmLabel: '创建',
    );
    if (name == null || name.trim().isEmpty) return;

    try {
      final msg = isWebDav
          ? await workspace.createRemoteFolder(
              name.trim(),
              parentRelativePath: parentPath,
            )
          : await workspace.createLocalFolder(
              name.trim(),
              parentPath: parentPath,
            );
      if (context.mounted) {
        SlateToast.show(context, msg, duration: const Duration(seconds: 2));
      }
    } catch (e) {
      if (context.mounted) {
        SlateToast.show(context, '创建文件夹失败：$e', isError: true);
      }
    }
  }

  Future<void> _handleCreateDocumentInFolder(
    BuildContext context, {
    required DocumentType type,
    required bool isWebDav,
    required String folderPath,
    required String folderDisplayName,
  }) async {
    final name = await SlateTextPromptDialog.show(
      context,
      title: '新建${type.displayName}',
      subtitle: '位置：$folderDisplayName',
      labelText: '文件名',
      suffixText: type.defaultExtension,
      initialValue: type.defaultUntitledName,
      selectAllOnOpen: true,
      confirmLabel: '创建',
    );
    if (name == null || !context.mounted) return;
    final clean = name.trim();
    if (clean.isEmpty) return;

    try {
      if (isWebDav) {
        workspace.createRemoteTab(type, clean, remoteSubPath: folderPath);
      } else {
        workspace.createLocalTabInFolder(type, clean, folderPath: folderPath);
      }
    } catch (e) {
      if (context.mounted) {
        SlateToast.show(context, '新建${type.displayName}失败：$e', isError: true);
      }
    }
  }

  static String _localParentDir(String path) {
    final trimmed = path.replaceFirst(RegExp(r'[\\/]+$'), '');
    final sepIdx = trimmed.lastIndexOf(RegExp(r'[\\/]'));
    return sepIdx <= 0 ? '' : trimmed.substring(0, sepIdx);
  }

  static String _remoteParentSubPath(String relativePath) {
    var clean = relativePath.trim();
    while (clean.startsWith('/')) {
      clean = clean.substring(1);
    }
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    final slashIdx = clean.lastIndexOf('/');
    return slashIdx == -1 ? '' : clean.substring(0, slashIdx);
  }

  static String _normalizeComparePath(String path, {required bool isRemote}) {
    if (isRemote) {
      var clean = path.trim();
      while (clean.startsWith('/')) {
        clean = clean.substring(1);
      }
      while (clean.endsWith('/')) {
        clean = clean.substring(0, clean.length - 1);
      }
      return clean;
    }
    return path.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '');
  }

  bool _canDropOnTarget(
    _SidebarDragPayload payload, {
    required String targetFolderPath,
    required bool isRemote,
  }) {
    if (payload.isRemote != isRemote) return false;
    final normSource =
        _normalizeComparePath(payload.path, isRemote: isRemote);
    final normTarget =
        _normalizeComparePath(targetFolderPath, isRemote: isRemote);
    if (normSource == normTarget) return false;
    if (payload.isDirectory && normTarget.startsWith('$normSource/')) {
      return false;
    }
    final currentParent = isRemote
        ? _remoteParentSubPath(payload.path)
        : _localParentDir(payload.path);
    final normParent =
        _normalizeComparePath(currentParent, isRemote: isRemote);
    return normParent != normTarget;
  }

  Future<void> _executeMove(
    BuildContext context, {
    required _SidebarDragPayload payload,
    required String targetFolderPath,
  }) async {
    try {
      final String msg;
      if (payload.isRemote) {
        final entry = payload.remoteEntry;
        if (entry == null) return;
        msg = payload.isDirectory
            ? await workspace.moveRemoteFolder(entry, targetFolderPath)
            : await workspace.moveRemoteFile(entry, targetFolderPath);
      } else {
        msg = payload.isDirectory
            ? await workspace.moveLocalFolder(payload.path, targetFolderPath)
            : await workspace.moveLocalFile(payload.path, targetFolderPath);
      }
      if (context.mounted) {
        SlateToast.show(context, msg, duration: const Duration(seconds: 2));
      }
    } catch (e) {
      if (context.mounted) {
        SlateToast.show(context, '移动失败：$e', isError: true);
      }
    }
  }

  Future<void> _handleMoveLocalEntry(
    BuildContext context,
    WorkspaceFileEntry entry,
  ) async {
    final targetDir = await SlateMoveTargetDialog.show(
      context,
      workspace: workspace,
      itemName: entry.name,
      isDirectory: entry.isDirectory,
      currentParentPath: _localParentDir(entry.path),
      excludeSubtreePath: entry.isDirectory ? entry.path : null,
    );
    if (targetDir == null || !context.mounted) return;
    await _executeMove(
      context,
      payload: _SidebarDragPayload(
        path: entry.path,
        name: entry.name,
        icon: entry.isDirectory
            ? Icons.folder_outlined
            : (entry.type ?? DocumentType.whiteboard).icon,
        isDirectory: entry.isDirectory,
        isRemote: false,
        localEntry: entry,
      ),
      targetFolderPath: targetDir,
    );
  }

  Future<void> _handleMoveRemoteEntry(
    BuildContext context,
    WebDavRemoteEntry entry,
  ) async {
    final targetSubPath = await SlateMoveTargetDialog.show(
      context,
      workspace: workspace,
      itemName: entry.name,
      isDirectory: entry.isDirectory,
      currentParentPath: _remoteParentSubPath(entry.relativePath),
      excludeSubtreePath: entry.isDirectory ? entry.relativePath : null,
    );
    if (targetSubPath == null || !context.mounted) return;
    await _executeMove(
      context,
      payload: _SidebarDragPayload(
        path: entry.relativePath,
        name: entry.name,
        icon: entry.isDirectory
            ? Icons.folder_outlined
            : (entry.type ?? DocumentType.whiteboard).icon,
        isDirectory: entry.isDirectory,
        isRemote: true,
        remoteEntry: entry,
      ),
      targetFolderPath: targetSubPath,
    );
  }

  Future<void> _handleRenameLocalFolder(
    BuildContext context,
    WorkspaceFileEntry entry,
  ) async {
    final name = await SlateTextPromptDialog.show(
      context,
      title: '重命名文件夹',
      labelText: '文件夹名称',
      confirmLabel: '重命名',
      initialValue: entry.name,
      selectAllOnOpen: true,
    );
    if (name == null) return;
    final clean = name.trim();
    if (clean.isEmpty || clean == entry.name) return;

    try {
      final msg = await workspace.renameLocalFolder(entry.path, clean);
      if (context.mounted) {
        SlateToast.show(context, msg, duration: const Duration(seconds: 2));
      }
    } catch (e) {
      if (context.mounted) {
        SlateToast.show(context, '重命名文件夹失败：$e', isError: true);
      }
    }
  }

  Future<void> _handleRenameLocalFile(
    BuildContext context,
    WorkspaceFileEntry entry,
  ) async {
    final fileName = entry.path.split(RegExp(r'[\\/]')).last;
    final ext = LocalFileRepository.extractKnownExtension(fileName);
    final name = await SlateTextPromptDialog.show(
      context,
      title: '重命名文件',
      labelText: '文件名称',
      suffixText: ext.isEmpty ? null : ext,
      confirmLabel: '重命名',
      initialValue: entry.name,
      selectAllOnOpen: true,
    );
    if (name == null) return;
    final clean = name.trim();
    if (clean.isEmpty || clean == entry.name) return;

    try {
      final msg = await workspace.renameLocalFile(entry.path, clean);
      if (context.mounted) {
        SlateToast.show(context, msg, duration: const Duration(seconds: 2));
      }
    } catch (e) {
      if (context.mounted) {
        SlateToast.show(context, '重命名文件失败：$e', isError: true);
      }
    }
  }

  Future<void> _handleRenameRemoteFolder(
    BuildContext context,
    WebDavRemoteEntry entry,
  ) async {
    final name = await SlateTextPromptDialog.show(
      context,
      title: '重命名文件夹',
      labelText: '文件夹名称',
      confirmLabel: '重命名',
      initialValue: entry.name,
      selectAllOnOpen: true,
    );
    if (name == null) return;
    final clean = name.trim();
    if (clean.isEmpty || clean == entry.name) return;

    try {
      final msg = await workspace.renameRemoteFolder(entry, clean);
      if (context.mounted) {
        SlateToast.show(context, msg, duration: const Duration(seconds: 2));
      }
    } catch (e) {
      if (context.mounted) {
        SlateToast.show(context, '重命名远端文件夹失败：$e', isError: true);
      }
    }
  }

  Future<void> _handleRenameRemoteFile(
    BuildContext context,
    WebDavRemoteEntry entry,
  ) async {
    final fileName = entry.relativePath.split('/').last;
    final ext = LocalFileRepository.extractKnownExtension(fileName);
    final name = await SlateTextPromptDialog.show(
      context,
      title: '重命名文件',
      labelText: '文件名称',
      suffixText: ext.isEmpty ? null : ext,
      confirmLabel: '重命名',
      initialValue: entry.name,
      selectAllOnOpen: true,
    );
    if (name == null) return;
    final clean = name.trim();
    if (clean.isEmpty || clean == entry.name) return;

    try {
      final msg = await workspace.renameRemoteFile(entry, clean);
      if (context.mounted) {
        SlateToast.show(context, msg, duration: const Duration(seconds: 2));
      }
    } catch (e) {
      if (context.mounted) {
        SlateToast.show(context, '重命名远端文件失败：$e', isError: true);
      }
    }
  }

  Future<void> _handleDeleteLocalFile(
    BuildContext context,
    WorkspaceFileEntry entry,
  ) async {
    final confirmed = await _confirmDeleteDialog(
      context,
      fileName: entry.name,
      isRemote: false,
    );
    if (!confirmed || !context.mounted) return;
    try {
      final msg = await workspace.deleteLocalFile(entry.path);
      if (context.mounted) {
        SlateToast.show(context, msg, duration: const Duration(seconds: 2));
      }
    } catch (e) {
      if (context.mounted) {
        SlateToast.show(context, '删除文件失败：$e', isError: true);
      }
    }
  }

  Future<void> _handleDeleteRemoteEntry(
    BuildContext context,
    WebDavRemoteEntry entry,
  ) async {
    final confirmed = await _confirmDeleteDialog(
      context,
      fileName: entry.name,
      isRemote: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      final msg = await workspace.deleteRemoteFile(entry);
      if (context.mounted) {
        SlateToast.show(context, msg, duration: const Duration(seconds: 2));
      }
    } catch (e) {
      if (context.mounted) {
        SlateToast.show(context, '删除远端文件失败：$e', isError: true);
      }
    }
  }

  Future<bool> _confirmDeleteDialog(
    BuildContext context, {
    required String fileName,
    required bool isRemote,
  }) async {
    final colorScheme = Theme.of(context).colorScheme;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(isRemote ? '删除远端文件' : '删除文件'),
          content: Text(
            isRemote
                ? '确定要从 WebDAV 服务器删除「$fileName」吗？此操作无法撤销。'
                : '确定要从本地磁盘删除「$fileName」吗？此操作无法撤销。',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.error,
                foregroundColor: colorScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    return result == true;
  }

  Future<void> _handleUnlockVault(BuildContext context) async {
    final passphrase = await SlateTextPromptDialog.show(
      context,
      title: '解锁 WebDAV 凭据',
      subtitle: '输入解锁口令以加载已加密保存的 WebDAV 密码',
      labelText: '解锁口令',
      obscureText: true,
      confirmLabel: '解锁',
    );
    if (passphrase == null || passphrase.trim().isEmpty) return;
    try {
      await workspace.unlockVault(passphrase);
      if (context.mounted) {
        SlateToast.show(
          context,
          '已解锁 WebDAV 凭据',
          duration: const Duration(seconds: 2),
        );
      }
    } catch (e) {
      if (context.mounted) {
        SlateToast.show(context, '$e', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final isWebDav = workspace.storageSourceMode == StorageSourceMode.webdav;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border(
          right: BorderSide(color: tokens.subtleOutline, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (showTrafficLightHeader) _buildTrafficLightHeader(context),

          // Folder / WebDAV header
          _buildHeader(
            context,
            isWebDav: isWebDav,
            height: showTrafficLightHeader ? 38 : kSlateTopBarHeight,
            draggable: !showTrafficLightHeader,
            reserveToggleInset: !showTrafficLightHeader,
          ),

          // Unified main file list area
          Expanded(
            child: isWebDav
                ? _buildRemoteBody(context)
                : _buildLocalBody(context),
          ),
        ],
      ),
    );
  }

  Widget _buildTrafficLightHeader(BuildContext context) {
    // Same 52dp height as SlateTopBar so the fixed sidebar toggle button at
    // (kMacOSTrafficLightInset, 9) sits flush with the top bar controls.
    return const WindowDragArea(
      child: SizedBox(height: kSlateTopBarHeight),
    );
  }

  Widget _buildHeader(
    BuildContext context, {
    required bool isWebDav,
    required double height,
    required bool draggable,
    required bool reserveToggleInset,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final folderPath = workspace.workspaceFolderPath;
    final profile = workspace.activeWebdavProfile;

    final IconData leadingIcon;
    final Color leadingColor;
    final String title;
    final bool showCreate;
    final bool canCreateFolder;
    final bool showRefresh;
    final bool isRefreshing;
    final Future<void> Function()? onRefresh;

    if (isWebDav) {
      leadingIcon = Icons.dns_outlined;
      leadingColor = workspace.isRemoteOnline
          ? colorScheme.onSurfaceVariant
          : colorScheme.onSurfaceVariant.withValues(alpha: 0.55);
      title = profile?.name ?? 'WebDAV';
      showCreate = profile != null;
      canCreateFolder = profile != null;
      showRefresh = profile != null;
      isRefreshing = workspace.isRemoteLoading;
      onRefresh = () => _handleRefresh(isWebDav: true);
    } else {
      final folderName = folderPath == null || folderPath.isEmpty
          ? null
          : folderPath.split(RegExp(r'[\\/]')).last;
      leadingIcon = Icons.folder_outlined;
      leadingColor = colorScheme.onSurfaceVariant;
      title = folderName ?? '本地文件夹';
      showCreate = true;
      canCreateFolder = folderPath != null && folderPath.isNotEmpty;
      showRefresh = folderPath != null && folderPath.isNotEmpty;
      isRefreshing = _isLocalRefreshing;
      onRefresh = () => _handleRefresh(isWebDav: false);
    }

    final headerContent = SizedBox(
      height: height,
      child: Padding(
        padding: EdgeInsets.fromLTRB(reserveToggleInset ? 54 : 16, 0, 8, 0),
        child: Row(
          children: <Widget>[
            if (!reserveToggleInset) ...<Widget>[
              Icon(leadingIcon, size: 17, color: leadingColor),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                title,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            if (showCreate)
              PopupMenuButton<_SidebarCreateAction>(
                tooltip: '新建',
                position: PopupMenuPosition.under,
                offset: const Offset(0, 4),
                constraints: kSlateMenuConstraints,
                menuPadding: kSlateMenuPadding,
                icon: const Icon(Icons.add_rounded, size: 18),
                style: IconButton.styleFrom(
                  fixedSize: const Size(32, 32),
                  minimumSize: const Size(32, 32),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onSelected: (action) => _handleCreateAction(
                  context,
                  action,
                  isWebDav: isWebDav,
                ),
                itemBuilder: (context) => <PopupMenuEntry<_SidebarCreateAction>>[
                  slatePopupMenuItem<_SidebarCreateAction>(
                    value: _SidebarCreateAction.whiteboard,
                    icon: Icons.draw_rounded,
                    label: '新建白板',
                  ),
                  slatePopupMenuItem<_SidebarCreateAction>(
                    value: _SidebarCreateAction.mindmap,
                    icon: Icons.account_tree_rounded,
                    label: '新建导图',
                  ),
                  if (canCreateFolder)
                    slatePopupMenuItem<_SidebarCreateAction>(
                      value: _SidebarCreateAction.folder,
                      icon: Icons.create_new_folder_outlined,
                      label: '新建文件夹',
                    ),
                ],
              ),
            if (showRefresh)
              _SidebarRefreshButton(
                isRefreshing: isRefreshing,
                onRefresh: onRefresh,
              ),
          ],
        ),
      ),
    );

    final headerWidget = draggable
        ? SizedBox(
            height: height,
            child: Stack(
              children: <Widget>[
                const Positioned.fill(
                  child: WindowDragArea(child: SizedBox.expand()),
                ),
                headerContent,
              ],
            ),
          )
        : headerContent;

    final rootTargetPath = isWebDav ? '' : (folderPath ?? '');
    final canDropToRoot = isWebDav ? profile != null : rootTargetPath.isNotEmpty;
    if (!canDropToRoot) return headerWidget;

    return DragTarget<_SidebarDragPayload>(
      onWillAcceptWithDetails: (details) => _canDropOnTarget(
        details.data,
        targetFolderPath: rootTargetPath,
        isRemote: isWebDav,
      ),
      onAcceptWithDetails: (details) => _executeMove(
        context,
        payload: details.data,
        targetFolderPath: rootTargetPath,
      ),
      builder: (context, candidateData, rejectedData) {
        final isDropHovered = candidateData.isNotEmpty;
        return AnimatedContainer(
          duration: SlateMotion.resolveDuration(
            context,
            duration: SlateMotion.fastDuration,
          ),
          curve: SlateMotion.effectsCurve,
          decoration: BoxDecoration(
            color: isDropHovered
                ? colorScheme.primaryContainer.withValues(alpha: 0.65)
                : Colors.transparent,
            border: isDropHovered
                ? Border(
                    bottom: BorderSide(color: colorScheme.primary, width: 1.5),
                  )
                : null,
          ),
          child: headerWidget,
        );
      },
    );
  }

  Widget _wrapDraggable(
    BuildContext context, {
    required _SidebarDragPayload payload,
    required Widget child,
  }) {
    return Draggable<_SidebarDragPayload>(
      data: payload,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      maxSimultaneousDrags: 1,
      feedback: _SidebarDragFeedback(
        title: payload.name,
        icon: payload.icon,
      ),
      childWhenDragging: Opacity(opacity: 0.36, child: child),
      child: child,
    );
  }

  Widget _buildLocalTreeEntry(
    BuildContext context,
    WorkspaceFileEntry entry,
    int depth,
    String? activePath,
  ) {
    if (entry.isDirectory) {
      final isExpanded = workspace.isLocalFolderExpanded(entry.path);
      final isLoading = workspace.isLocalFolderLoading(entry.path);
      final payload = _SidebarDragPayload(
        path: entry.path,
        name: entry.name,
        icon: Icons.folder_outlined,
        isDirectory: true,
        isRemote: false,
        localEntry: entry,
      );
      return Column(
        key: ValueKey<String>('local_folder_node:${entry.path}'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          DragTarget<_SidebarDragPayload>(
            onWillAcceptWithDetails: (details) => _canDropOnTarget(
              details.data,
              targetFolderPath: entry.path,
              isRemote: false,
            ),
            onAcceptWithDetails: (details) => _executeMove(
              context,
              payload: details.data,
              targetFolderPath: entry.path,
            ),
            builder: (context, candidateData, rejectedData) {
              return _wrapDraggable(
                context,
                payload: payload,
                child: _SidebarFolderTile(
                  key: ValueKey<String>('local_folder:${entry.path}'),
                  title: entry.name,
                  depth: depth,
                  isExpanded: isExpanded,
                  isLoading: isLoading,
                  isDropTarget: candidateData.isNotEmpty,
                  onTap: () => workspace.toggleLocalFolderExpanded(entry.path),
                  onCreateWhiteboard: () => _handleCreateDocumentInFolder(
                    context,
                    type: DocumentType.whiteboard,
                    isWebDav: false,
                    folderPath: entry.path,
                    folderDisplayName: entry.name,
                  ),
                  onCreateMindMap: () => _handleCreateDocumentInFolder(
                    context,
                    type: DocumentType.mindmap,
                    isWebDav: false,
                    folderPath: entry.path,
                    folderDisplayName: entry.name,
                  ),
                  onCreateSubfolder: () => _handleCreateFolder(
                    context,
                    isWebDav: false,
                    parentPath: entry.path,
                  ),
                  onMoveTo: () => _handleMoveLocalEntry(context, entry),
                  onRename: () => _handleRenameLocalFolder(context, entry),
                ),
              );
            },
          ),
          _SidebarCollapsibleSubtree(
            isExpanded: isExpanded && !isLoading,
            childBuilder: (context) {
              final children = workspace.localFolderChildren(entry.path);
              if (children.isEmpty) {
                return const _SidebarEmptyFolderRow();
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final child in children)
                    _buildLocalTreeEntry(context, child, depth + 1, activePath),
                ],
              );
            },
          ),
        ],
      );
    }

    final fileIcon = (entry.type ?? DocumentType.whiteboard).icon;
    return _wrapDraggable(
      context,
      payload: _SidebarDragPayload(
        path: entry.path,
        name: entry.name,
        icon: fileIcon,
        isDirectory: false,
        isRemote: false,
        localEntry: entry,
      ),
      child: _SidebarFileTile(
        key: ValueKey<String>('local_file:${entry.path}'),
        title: entry.name,
        icon: fileIcon,
        depth: depth,
        alignWithTree: true,
        isSelected: entry.path == activePath,
        onTap: () => onOpenFilePath(entry.path),
        onMoveTo: () => _handleMoveLocalEntry(context, entry),
        onRename: () => _handleRenameLocalFile(context, entry),
        onDelete: () => _handleDeleteLocalFile(context, entry),
      ),
    );
  }

  Widget _buildRemoteTreeEntry(
    BuildContext context,
    WebDavRemoteEntry entry,
    int depth,
    String? activeRemotePath,
  ) {
    if (entry.isDirectory) {
      final isExpanded = workspace.isRemoteFolderExpanded(entry.relativePath);
      final isLoading = workspace.isRemoteFolderLoading(entry.relativePath);
      final payload = _SidebarDragPayload(
        path: entry.relativePath,
        name: entry.name,
        icon: Icons.folder_outlined,
        isDirectory: true,
        isRemote: true,
        remoteEntry: entry,
      );
      return Column(
        key: ValueKey<String>('remote_folder_node:${entry.relativePath}'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          DragTarget<_SidebarDragPayload>(
            onWillAcceptWithDetails: (details) => _canDropOnTarget(
              details.data,
              targetFolderPath: entry.relativePath,
              isRemote: true,
            ),
            onAcceptWithDetails: (details) => _executeMove(
              context,
              payload: details.data,
              targetFolderPath: entry.relativePath,
            ),
            builder: (context, candidateData, rejectedData) {
              return _wrapDraggable(
                context,
                payload: payload,
                child: _SidebarFolderTile(
                  key: ValueKey<String>('remote_folder:${entry.relativePath}'),
                  title: entry.name,
                  depth: depth,
                  isExpanded: isExpanded,
                  isLoading: isLoading,
                  isDropTarget: candidateData.isNotEmpty,
                  onTap: () =>
                      workspace.toggleRemoteFolderExpanded(entry.relativePath),
                  onCreateWhiteboard: () => _handleCreateDocumentInFolder(
                    context,
                    type: DocumentType.whiteboard,
                    isWebDav: true,
                    folderPath: entry.relativePath,
                    folderDisplayName: entry.name,
                  ),
                  onCreateMindMap: () => _handleCreateDocumentInFolder(
                    context,
                    type: DocumentType.mindmap,
                    isWebDav: true,
                    folderPath: entry.relativePath,
                    folderDisplayName: entry.name,
                  ),
                  onCreateSubfolder: () => _handleCreateFolder(
                    context,
                    isWebDav: true,
                    parentPath: entry.relativePath,
                  ),
                  onMoveTo: () => _handleMoveRemoteEntry(context, entry),
                  onRename: () => _handleRenameRemoteFolder(context, entry),
                ),
              );
            },
          ),
          _SidebarCollapsibleSubtree(
            isExpanded: isExpanded && !isLoading,
            childBuilder: (context) {
              final children = workspace.remoteFolderChildren(entry.relativePath);
              if (children.isEmpty) {
                return const _SidebarEmptyFolderRow();
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final child in children)
                    _buildRemoteTreeEntry(
                      context,
                      child,
                      depth + 1,
                      activeRemotePath,
                    ),
                ],
              );
            },
          ),
        ],
      );
    }

    final fileIcon = (entry.type ?? DocumentType.whiteboard).icon;
    return _wrapDraggable(
      context,
      payload: _SidebarDragPayload(
        path: entry.relativePath,
        name: entry.name,
        icon: fileIcon,
        isDirectory: false,
        isRemote: true,
        remoteEntry: entry,
      ),
      child: _SidebarFileTile(
        key: ValueKey<String>('remote_file:${entry.relativePath}'),
        title: entry.name,
        icon: fileIcon,
        depth: depth,
        alignWithTree: true,
        isSelected: entry.relativePath == activeRemotePath,
        onTap: () => onOpenRemoteEntry(entry),
        onMoveTo: () => _handleMoveRemoteEntry(context, entry),
        onRename: () => _handleRenameRemoteFile(context, entry),
        onDelete: () => _handleDeleteRemoteEntry(context, entry),
      ),
    );
  }

  Widget _buildLocalBody(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final activePath = workspace.activeTab?.filePath;
    final folderPath = workspace.workspaceFolderPath;

    if (folderPath == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _SidebarEmptyState(
            message: '未选择文件夹',
            actionIcon: Icons.folder_open_rounded,
            actionLabel: '选择文件夹',
            onPressed: workspace.bindWorkspaceFolder,
          ),
          if (workspace.recentFilePaths.isNotEmpty) ...<Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '最近打开',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.clear_all_rounded, size: 16),
                    tooltip: '清空',
                    visualDensity: VisualDensity.compact,
                    onPressed: workspace.clearRecentFiles,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                itemCount: workspace.recentFilePaths.length,
                itemBuilder: (context, index) {
                  final path = workspace.recentFilePaths[index];
                  final fileName = path.split(RegExp(r'[\\/]')).last;
                  final type =
                      DocumentType.fromPath(path) ?? DocumentType.mindmap;
                  return _SidebarFileTile(
                    title: LocalFileRepository.stripKnownExtension(fileName),
                    icon: type.icon,
                    isSelected: path == activePath,
                    onTap: () => onOpenFilePath(path),
                  );
                },
              ),
            ),
          ],
        ],
      );
    }

    final entries = workspace.workspaceFiles;

    return DragTarget<_SidebarDragPayload>(
      onWillAcceptWithDetails: (details) => _canDropOnTarget(
        details.data,
        targetFolderPath: folderPath,
        isRemote: false,
      ),
      onAcceptWithDetails: (details) => _executeMove(
        context,
        payload: details.data,
        targetFolderPath: folderPath,
      ),
      builder: (context, candidateData, rejectedData) {
        final isRootDropHovered = candidateData.isNotEmpty;
        return AnimatedContainer(
          duration: SlateMotion.resolveDuration(
            context,
            duration: SlateMotion.fastDuration,
          ),
          curve: SlateMotion.effectsCurve,
          decoration: BoxDecoration(
            color: isRootDropHovered
                ? colorScheme.primaryContainer.withValues(alpha: 0.22)
                : Colors.transparent,
          ),
          child: _SidebarRefreshListShell(
            isRefreshing: _isLocalRefreshing,
            child: AnimatedSwitcher(
              duration: SlateMotion.resolveDuration(
                context,
                duration: SlateMotion.fastDuration,
              ),
              switchInCurve: SlateMotion.effectsCurve,
              switchOutCurve: SlateMotion.effectsCurve,
              child: entries.isEmpty
                  ? Align(
                      key: const ValueKey<String>('local_empty'),
                      alignment: Alignment.topLeft,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: Text(
                          '暂无文件',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      key: const ValueKey<String>('local_list'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                      itemCount: entries.length,
                      itemBuilder: (context, index) {
                        return _SidebarRefreshStaggerItem(
                          animation: _listRevealController,
                          index: index,
                          child: _buildLocalTreeEntry(
                            context,
                            entries[index],
                            0,
                            activePath,
                          ),
                        );
                      },
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildRemoteBody(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final profile = workspace.activeWebdavProfile;
    final activeRemotePath = workspace.activeTab?.remotePath;
    final pendingCount = workspace.pendingRemoteSyncCount;

    if (profile == null) {
      return _SidebarEmptyState(
        message: '未配置 WebDAV',
        actionIcon: Icons.settings_outlined,
        actionLabel: '前往设置',
        onPressed: onOpenSettings,
      );
    }

    final entries = workspace.remoteFiles;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (workspace.needsVaultUnlock)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 16,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'WebDAV 凭据已锁定',
                          style: Theme.of(context)
                              .textTheme
                              .labelMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    onPressed: () => _handleUnlockVault(context),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('输入口令解锁'),
                  ),
                ],
              ),
            ),
          ),
        if (pendingCount > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
            child: FilledButton.tonalIcon(
              onPressed: onSyncPendingRemote,
              icon: const Icon(Icons.cloud_upload_outlined, size: 16),
              label: Text('同步 $pendingCount 项'),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
        if (workspace.remoteErrorMessage != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                workspace.remoteErrorMessage!,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colorScheme.onErrorContainer,
                    ),
              ),
            ),
          ),
        Expanded(
          child: DragTarget<_SidebarDragPayload>(
            onWillAcceptWithDetails: (details) => _canDropOnTarget(
              details.data,
              targetFolderPath: '',
              isRemote: true,
            ),
            onAcceptWithDetails: (details) => _executeMove(
              context,
              payload: details.data,
              targetFolderPath: '',
            ),
            builder: (context, candidateData, rejectedData) {
              final isRootDropHovered = candidateData.isNotEmpty;
              return AnimatedContainer(
                duration: SlateMotion.resolveDuration(
                  context,
                  duration: SlateMotion.fastDuration,
                ),
                curve: SlateMotion.effectsCurve,
                decoration: BoxDecoration(
                  color: isRootDropHovered
                      ? colorScheme.primaryContainer.withValues(alpha: 0.22)
                      : Colors.transparent,
                ),
                child: AnimatedSwitcher(
                  duration: SlateMotion.resolveDuration(
                    context,
                    duration: SlateMotion.fastDuration,
                  ),
                  switchInCurve: SlateMotion.effectsCurve,
                  switchOutCurve: SlateMotion.effectsCurve,
                  child: workspace.isRemoteLoading && entries.isEmpty
                      ? const Center(
                          key: ValueKey<String>('remote_initial_loading'),
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : entries.isEmpty
                          ? Align(
                              key: const ValueKey<String>('remote_empty'),
                              alignment: Alignment.topLeft,
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 8, 16, 12),
                                child: Text(
                                  '暂无文件',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                ),
                              ),
                            )
                          : _SidebarRefreshListShell(
                              key: const ValueKey<String>('remote_list'),
                              isRefreshing: workspace.isRemoteLoading,
                              child: ListView.builder(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 2,
                                ),
                                itemCount: entries.length,
                                itemBuilder: (context, index) {
                                  return _SidebarRefreshStaggerItem(
                                    animation: _listRevealController,
                                    index: index,
                                    child: _buildRemoteTreeEntry(
                                      context,
                                      entries[index],
                                      0,
                                      activeRemotePath,
                                    ),
                                  );
                                },
                              ),
                            ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SidebarEmptyState extends StatelessWidget {
  const _SidebarEmptyState({
    required this.message,
    required this.actionIcon,
    required this.actionLabel,
    required this.onPressed,
  });

  final String message;
  final IconData actionIcon;
  final String actionLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            message,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: onPressed,
            icon: Icon(actionIcon, size: 16),
            label: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}

class _SidebarCollapsibleSubtree extends StatefulWidget {
  const _SidebarCollapsibleSubtree({
    required this.isExpanded,
    required this.childBuilder,
  });

  final bool isExpanded;
  final WidgetBuilder childBuilder;

  @override
  State<_SidebarCollapsibleSubtree> createState() =>
      _SidebarCollapsibleSubtreeState();
}

class _SidebarCollapsibleSubtreeState extends State<_SidebarCollapsibleSubtree>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _sizeAnimation;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      value: widget.isExpanded ? 1.0 : 0.0,
      duration: SlateMotion.panelDuration,
      reverseDuration: SlateMotion.fastDuration,
    );
    _sizeAnimation = CurvedAnimation(
      parent: _controller,
      curve: SlateMotion.spatialDefaultCurve,
      reverseCurve: SlateMotion.effectsCurve,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: SlateMotion.effectsCurve,
      reverseCurve: SlateMotion.effectsCurve,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, -0.05),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: SlateMotion.spatialDefaultCurve,
        reverseCurve: SlateMotion.effectsCurve,
      ),
    );
    _controller.addStatusListener(_handleStatusChanged);
  }

  void _handleStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant _SidebarCollapsibleSubtree oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncDurations();
    if (widget.isExpanded != oldWidget.isExpanded) {
      if (widget.isExpanded) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncDurations();
  }

  void _syncDurations() {
    _controller.duration = SlateMotion.resolveDuration(
      context,
      duration: SlateMotion.panelDuration,
    );
    _controller.reverseDuration = SlateMotion.resolveDuration(
      context,
      duration: SlateMotion.fastDuration,
    );
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatusChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isExpanded && _controller.isDismissed) {
      return const SizedBox.shrink();
    }

    return ClipRect(
      child: SizeTransition(
        sizeFactor: _sizeAnimation,
        alignment: Alignment.topCenter,
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: SlideTransition(
            position: _slideAnimation,
            child: widget.childBuilder(context),
          ),
        ),
      ),
    );
  }
}

class _SidebarEmptyFolderRow extends StatelessWidget {
  const _SidebarEmptyFolderRow();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Text(
          '空文件夹',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
              ),
        ),
      ),
    );
  }
}

class _SidebarFolderLeadingIndicator extends StatefulWidget {
  const _SidebarFolderLeadingIndicator({
    required this.isExpanded,
    required this.isLoading,
    required this.color,
  });

  final bool isExpanded;
  final bool isLoading;
  final Color color;

  @override
  State<_SidebarFolderLeadingIndicator> createState() =>
      _SidebarFolderLeadingIndicatorState();
}

class _SidebarFolderLeadingIndicatorState
    extends State<_SidebarFolderLeadingIndicator> {
  static const Duration _loadingIndicatorDelay = Duration(milliseconds: 180);

  Timer? _loadingTimer;
  bool _showLoadingSpinner = false;

  @override
  void initState() {
    super.initState();
    if (widget.isLoading) {
      _scheduleLoadingSpinner();
    }
  }

  @override
  void didUpdateWidget(covariant _SidebarFolderLeadingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isLoading != oldWidget.isLoading) {
      if (widget.isLoading) {
        _scheduleLoadingSpinner();
      } else {
        _loadingTimer?.cancel();
        _loadingTimer = null;
        _showLoadingSpinner = false;
      }
    }
  }

  void _scheduleLoadingSpinner() {
    _loadingTimer?.cancel();
    _loadingTimer = Timer(_loadingIndicatorDelay, () {
      if (!mounted || !widget.isLoading) return;
      setState(() => _showLoadingSpinner = true);
    });
  }

  @override
  void dispose() {
    _loadingTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fadeDuration = SlateMotion.resolveDuration(
      context,
      duration: SlateMotion.fastDuration,
    );

    return SizedBox(
      width: 16,
      height: 16,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          AnimatedOpacity(
            opacity: _showLoadingSpinner ? 0.0 : 1.0,
            duration: fadeDuration,
            curve: SlateMotion.effectsCurve,
            child: AnimatedRotation(
              turns: widget.isExpanded ? 0.25 : 0.0,
              duration: SlateMotion.resolveDuration(
                context,
                duration: SlateMotion.standardDuration,
              ),
              curve: SlateMotion.spatialCurve,
              child: Icon(
                Icons.keyboard_arrow_right_rounded,
                size: 16,
                color: widget.color,
              ),
            ),
          ),
          if (_showLoadingSpinner)
            const SizedBox(
              width: 11,
              height: 11,
              child: CircularProgressIndicator(strokeWidth: 1.6),
            ),
        ],
      ),
    );
  }
}

class _SidebarDragFeedback extends StatelessWidget {
  const _SidebarDragFeedback({
    required this.title,
    required this.icon,
  });

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;

    return Material(
      color: colorScheme.surfaceContainerHigh,
      elevation: 4,
      shadowColor: colorScheme.shadow.withValues(alpha: 0.22),
      borderRadius: BorderRadius.circular(tokens.pillRadius),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 210),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(tokens.pillRadius),
          border: Border.all(
            color: colorScheme.primary.withValues(alpha: 0.45),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 15, color: colorScheme.primary),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarFolderTile extends StatelessWidget {
  const _SidebarFolderTile({
    super.key,
    required this.title,
    required this.depth,
    required this.isExpanded,
    required this.isLoading,
    required this.onTap,
    this.isDropTarget = false,
    this.onCreateWhiteboard,
    this.onCreateMindMap,
    this.onCreateSubfolder,
    this.onMoveTo,
    this.onRename,
  });

  final String title;
  final int depth;
  final bool isExpanded;
  final bool isLoading;
  final VoidCallback onTap;
  final bool isDropTarget;
  final VoidCallback? onCreateWhiteboard;
  final VoidCallback? onCreateMindMap;
  final VoidCallback? onCreateSubfolder;
  final VoidCallback? onMoveTo;
  final VoidCallback? onRename;

  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final createWhiteboardCallback = onCreateWhiteboard;
    final createMindMapCallback = onCreateMindMap;
    final createSubfolderCallback = onCreateSubfolder;
    final moveToCallback = onMoveTo;
    final renameCallback = onRename;
    if (createWhiteboardCallback == null &&
        createMindMapCallback == null &&
        createSubfolderCallback == null &&
        moveToCallback == null &&
        renameCallback == null) {
      return;
    }

    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    final hasCreateSection = createWhiteboardCallback != null ||
        createMindMapCallback != null ||
        createSubfolderCallback != null;
    final hasManageSection = moveToCallback != null || renameCallback != null;

    final action = await showMenu<_SidebarFolderMenuAction>(
      context: context,
      constraints: kSlateMenuConstraints,
      menuPadding: kSlateMenuPadding,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<_SidebarFolderMenuAction>>[
        if (createWhiteboardCallback != null)
          slatePopupMenuItem<_SidebarFolderMenuAction>(
            value: _SidebarFolderMenuAction.createWhiteboard,
            icon: Icons.draw_rounded,
            label: '新建白板',
          ),
        if (createMindMapCallback != null)
          slatePopupMenuItem<_SidebarFolderMenuAction>(
            value: _SidebarFolderMenuAction.createMindMap,
            icon: Icons.account_tree_rounded,
            label: '新建导图',
          ),
        if (createSubfolderCallback != null)
          slatePopupMenuItem<_SidebarFolderMenuAction>(
            value: _SidebarFolderMenuAction.createSubfolder,
            icon: Icons.create_new_folder_outlined,
            label: '新建子文件夹',
          ),
        if (hasCreateSection && hasManageSection) kSlateMenuDivider,
        if (moveToCallback != null)
          slatePopupMenuItem<_SidebarFolderMenuAction>(
            value: _SidebarFolderMenuAction.moveTo,
            icon: Icons.drive_file_move_outlined,
            label: '移动到',
          ),
        if (renameCallback != null)
          slatePopupMenuItem<_SidebarFolderMenuAction>(
            value: _SidebarFolderMenuAction.rename,
            icon: Icons.drive_file_rename_outline_rounded,
            label: '重命名',
          ),
      ],
    );
    if (!context.mounted) return;
    switch (action) {
      case _SidebarFolderMenuAction.createWhiteboard:
        createWhiteboardCallback?.call();
      case _SidebarFolderMenuAction.createMindMap:
        createMindMapCallback?.call();
      case _SidebarFolderMenuAction.createSubfolder:
        createSubfolderCallback?.call();
      case _SidebarFolderMenuAction.moveTo:
        moveToCallback?.call();
      case _SidebarFolderMenuAction.rename:
        renameCallback?.call();
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final leftPadding = 8.0 + depth * 14.0;
    final hasContextMenu = onCreateWhiteboard != null ||
        onCreateMindMap != null ||
        onCreateSubfolder != null ||
        onMoveTo != null ||
        onRename != null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: GestureDetector(
        onSecondaryTapUp: !hasContextMenu
            ? null
            : (details) => _showContextMenu(context, details.globalPosition),
        child: AnimatedContainer(
          duration: SlateMotion.resolveDuration(
            context,
            duration: SlateMotion.fastDuration,
          ),
          curve: SlateMotion.effectsCurve,
          decoration: BoxDecoration(
            color: isDropTarget
                ? colorScheme.primaryContainer.withValues(alpha: 0.78)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(tokens.pillRadius),
            border: isDropTarget
                ? Border.all(color: colorScheme.primary, width: 1.5)
                : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(tokens.pillRadius),
              splashFactory: NoSplash.splashFactory,
              splashColor: Colors.transparent,
              hoverColor: colorScheme.onSurface.withValues(alpha: 0.06),
              highlightColor: Colors.transparent,
              focusColor: Colors.transparent,
              child: Padding(
                padding: EdgeInsets.fromLTRB(leftPadding, 7, 10, 7),
                child: Row(
                  children: <Widget>[
                    _SidebarFolderLeadingIndicator(
                      isExpanded: isExpanded,
                      isLoading: isLoading,
                      color: isDropTarget
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 2),
                    AnimatedSwitcher(
                      duration: SlateMotion.resolveDuration(
                        context,
                        duration: SlateMotion.fastDuration,
                      ),
                      switchInCurve: SlateMotion.effectsCurve,
                      switchOutCurve: SlateMotion.effectsCurve,
                      transitionBuilder: (child, animation) {
                        return FadeTransition(
                          opacity: animation,
                          child: ScaleTransition(
                            scale: Tween<double>(begin: 0.85, end: 1.0)
                                .animate(animation),
                            child: child,
                          ),
                        );
                      },
                      child: Icon(
                        isExpanded || isDropTarget
                            ? Icons.folder_open_outlined
                            : Icons.folder_outlined,
                        key: ValueKey<bool>(isExpanded || isDropTarget),
                        size: 16,
                        color: isDropTarget
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: isDropTarget
                                  ? colorScheme.onPrimaryContainer
                                  : colorScheme.onSurface,
                              fontWeight: isDropTarget
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarFileTile extends StatelessWidget {
  const _SidebarFileTile({
    super.key,
    required this.title,
    required this.icon,
    required this.isSelected,
    required this.onTap,
    this.depth = 0,
    this.alignWithTree = false,
    this.onMoveTo,
    this.onRename,
    this.onDelete,
  });

  final String title;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;
  final int depth;
  final bool alignWithTree;
  final VoidCallback? onMoveTo;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final moveToCallback = onMoveTo;
    final renameCallback = onRename;
    final deleteCallback = onDelete;
    if (moveToCallback == null &&
        renameCallback == null &&
        deleteCallback == null) {
      return;
    }

    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    final colorScheme = Theme.of(context).colorScheme;
    final action = await showMenu<_SidebarFileMenuAction>(
      context: context,
      constraints: kSlateMenuConstraints,
      menuPadding: kSlateMenuPadding,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<_SidebarFileMenuAction>>[
        if (moveToCallback != null)
          slatePopupMenuItem<_SidebarFileMenuAction>(
            value: _SidebarFileMenuAction.moveTo,
            icon: Icons.drive_file_move_outlined,
            label: '移动到',
          ),
        if (renameCallback != null)
          slatePopupMenuItem<_SidebarFileMenuAction>(
            value: _SidebarFileMenuAction.rename,
            icon: Icons.drive_file_rename_outline_rounded,
            label: '重命名',
          ),
        if (deleteCallback != null)
          slatePopupMenuItem<_SidebarFileMenuAction>(
            value: _SidebarFileMenuAction.delete,
            icon: Icons.delete_outline_rounded,
            label: '删除',
            foregroundColor: colorScheme.error,
          ),
      ],
    );
    if (!context.mounted) return;
    switch (action) {
      case _SidebarFileMenuAction.moveTo:
        moveToCallback?.call();
      case _SidebarFileMenuAction.rename:
        renameCallback?.call();
      case _SidebarFileMenuAction.delete:
        deleteCallback?.call();
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final radius = isSelected ? tokens.selectedMorphRadius : 18.0;
    final hasContextMenu =
        onMoveTo != null || onRename != null || onDelete != null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: GestureDetector(
        onSecondaryTapUp: !hasContextMenu
            ? null
            : (details) => _showContextMenu(context, details.globalPosition),
        child: AnimatedContainer(
          duration: SlateMotion.resolveDuration(context),
          curve: SlateMotion.effectsCurve,
          decoration: BoxDecoration(
            color: isSelected
                ? colorScheme.primaryContainer
                : colorScheme.primaryContainer.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(radius),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(radius),
              splashFactory: NoSplash.splashFactory,
              splashColor: Colors.transparent,
              hoverColor: isSelected
                  ? Colors.transparent
                  : colorScheme.onSurface.withValues(alpha: 0.06),
              highlightColor: Colors.transparent,
              focusColor: Colors.transparent,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  alignWithTree ? 8.0 + depth * 14.0 + 18.0 : 12.0,
                  7,
                  10,
                  7,
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      icon,
                      size: 16,
                      color: isSelected
                          ? colorScheme.onPrimaryContainer
                          : colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: isSelected
                                  ? colorScheme.onPrimaryContainer
                                  : colorScheme.onSurface,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// M3E sidebar refresh icon button with:
/// - Pill-to-squircle container shape morphing while pressed or refreshing
/// - Expressive spring press scale rebound
/// - Continuous clockwise spin during async refreshes with momentum-preserving
///   spring overshoot settle to upright on completion
/// - Full reduced-motion support via [MediaQuery.disableAnimationsOf]
class _SidebarRefreshButton extends StatefulWidget {
  const _SidebarRefreshButton({
    required this.onRefresh,
    this.isRefreshing = false,
  });

  final Future<void> Function()? onRefresh;
  final bool isRefreshing;

  @override
  State<_SidebarRefreshButton> createState() => _SidebarRefreshButtonState();
}

class _SidebarRefreshButtonState extends State<_SidebarRefreshButton>
    with SingleTickerProviderStateMixin {
  static const double _size = 32.0;
  static const double _restRadius = _size / 2; // 16.0 for smooth lerp
  static const double _activeMorphRadius = 9.0;
  static const Duration _continuousTurnDuration = Duration(milliseconds: 760);

  /// Expressive M3E spring for 360° refresh settle (~500ms, ~4% overshoot).
  static const SpringDescription _spinSettleSpring = SpringDescription(
    mass: 1.0,
    stiffness: 225.0,
    damping: 21.6,
  );

  late final AnimationController _spinController;
  bool _initialized = false;
  bool _isHovered = false;
  bool _isPressed = false;
  bool _isLocalFuturePending = false;
  bool _isSpinningContinuously = false;
  bool _isSettling = false;
  double _spinStartTurn = 0.0;
  int _spinGeneration = 0;

  bool get _isBusy => widget.isRefreshing || _isLocalFuturePending;
  bool get _isVisuallyActive =>
      _isBusy || _isSpinningContinuously || _isSettling;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController.unbounded(vsync: this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _stopSpinImmediately();
    } else if (!_initialized && _isBusy) {
      _spinStartTurn = 0.0;
      _startContinuousSpin();
    }
    _initialized = true;
  }

  @override
  void didUpdateWidget(covariant _SidebarRefreshButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isRefreshing != oldWidget.isRefreshing) {
      if (widget.isRefreshing) {
        if (!_isSpinningContinuously &&
            !MediaQuery.disableAnimationsOf(context)) {
          _spinStartTurn = (_spinController.value + 0.5).floorToDouble();
          _startContinuousSpin();
        }
      } else if (!_isBusy && _isSpinningContinuously) {
        _finishSpinWithSpring();
      }
    }
  }

  void _stopSpinImmediately() {
    _spinGeneration++;
    _spinController.stop();
    _spinController.value = 0.0;
    _spinStartTurn = 0.0;
    _isSpinningContinuously = false;
    _isSettling = false;
  }

  void _startContinuousSpin() {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    _isSpinningContinuously = true;
    _isSettling = false;
    final gen = ++_spinGeneration;
    _runContinuousTurn(gen);
  }

  void _runContinuousTurn(int gen) {
    if (!mounted || gen != _spinGeneration) return;
    final nextTurn = _spinController.value + 1.0;
    _spinController
        .animateTo(
      nextTurn,
      duration: _continuousTurnDuration,
      curve: Curves.linear,
    )
        .then<void>((_) {
      if (!mounted || gen != _spinGeneration) return;
      if (_isBusy && !MediaQuery.disableAnimationsOf(context)) {
        _runContinuousTurn(gen);
      } else {
        _finishSpinWithSpring();
      }
    });
  }

  void _finishSpinWithSpring() {
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(_stopSpinImmediately);
      return;
    }

    final gen = ++_spinGeneration;
    final current = _spinController.value;
    final velocity = _spinController.velocity;
    final target = math.max(_spinStartTurn + 1.0, current.ceilToDouble());

    setState(() {
      _isSpinningContinuously = false;
      _isSettling = true;
    });

    final simulation = SpringSimulation(
      _spinSettleSpring,
      current,
      target,
      velocity,
    );
    _spinController.animateWith(simulation).then<void>((_) {
      if (!mounted || gen != _spinGeneration) return;
      _spinController.value = 0.0;
      _spinStartTurn = 0.0;
      if (_isSettling) {
        setState(() => _isSettling = false);
      }
    });
  }

  Future<void> _handlePressed() async {
    final callback = widget.onRefresh;
    if (callback == null || _isBusy) return;

    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    setState(() {
      _isLocalFuturePending = true;
      if (!disableAnimations && !_isSpinningContinuously) {
        _spinStartTurn = (_spinController.value + 0.5).floorToDouble();
        _startContinuousSpin();
      }
    });

    try {
      await callback();
    } finally {
      if (mounted) {
        setState(() => _isLocalFuturePending = false);
        if (!_isBusy && _isSpinningContinuously) {
          _finishSpinWithSpring();
        }
      }
    }
  }

  @override
  void dispose() {
    _spinGeneration++;
    _spinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final canTap = widget.onRefresh != null && !_isBusy;
    final isDisabled = widget.onRefresh == null;
    final isMorphed = _isVisuallyActive || _isPressed;
    final radius = isMorphed ? _activeMorphRadius : _restRadius;

    final Color backgroundColor;
    if (_isVisuallyActive) {
      backgroundColor = colorScheme.primaryContainer;
    } else if (_isPressed && canTap) {
      backgroundColor = Color.alphaBlend(
        colorScheme.primary.withValues(alpha: 0.14),
        colorScheme.primaryContainer.withValues(alpha: 0.55),
      );
    } else if (_isHovered && canTap) {
      backgroundColor = colorScheme.onSurface.withValues(alpha: 0.06);
    } else {
      backgroundColor = colorScheme.primaryContainer.withValues(alpha: 0);
    }

    final Color iconColor;
    if (isDisabled) {
      iconColor = colorScheme.onSurface.withValues(alpha: 0.38);
    } else if (_isVisuallyActive) {
      iconColor = colorScheme.onPrimaryContainer;
    } else {
      iconColor = colorScheme.onSurfaceVariant;
    }

    final morphDuration = SlateMotion.resolveDuration(
      context,
      duration: SlateMotion.fastDuration,
    );
    final scaleDuration = SlateMotion.resolveDuration(
      context,
      duration: SlateMotion.standardDuration,
    );

    return Tooltip(
      message: '刷新',
      child: Semantics(
        button: true,
        enabled: canTap,
        label: '刷新',
        child: MouseRegion(
          cursor:
              canTap ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _isHovered = true),
          onExit: (_) => setState(() {
            _isHovered = false;
            _isPressed = false;
          }),
          child: AnimatedScale(
            scale: _isPressed && canTap ? 0.90 : 1.0,
            duration: scaleDuration,
            curve: SlateMotion.spatialCurve,
            child: AnimatedContainer(
              width: _size,
              height: _size,
              duration: morphDuration,
              curve: SlateMotion.effectsCurve,
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(radius),
              ),
              clipBehavior: Clip.antiAlias,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: canTap ? _handlePressed : null,
                  onTapDown: canTap
                      ? (_) => setState(() => _isPressed = true)
                      : null,
                  onTapUp: (_) {
                    if (_isPressed) setState(() => _isPressed = false);
                  },
                  onTapCancel: () {
                    if (_isPressed) setState(() => _isPressed = false);
                  },
                  borderRadius: BorderRadius.circular(radius),
                  splashFactory: NoSplash.splashFactory,
                  splashColor: Colors.transparent,
                  hoverColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  child: Center(
                    child: AnimatedBuilder(
                      animation: _spinController,
                      builder: (context, child) {
                        return Transform.rotate(
                          angle: _spinController.value * math.pi * 2,
                          child: child,
                        );
                      },
                      child: Icon(
                        Icons.refresh_rounded,
                        size: 17,
                        color: iconColor,
                      ),
                    ),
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

/// Keeps the sidebar directory tree mounted during async refreshes (preventing
/// white flashes) while smoothly revealing a slim M3E top progress bar and
/// softening list opacity for refreshes lasting longer than 120ms.
class _SidebarRefreshListShell extends StatefulWidget {
  const _SidebarRefreshListShell({
    super.key,
    required this.isRefreshing,
    required this.child,
  });

  final bool isRefreshing;
  final Widget child;

  @override
  State<_SidebarRefreshListShell> createState() =>
      _SidebarRefreshListShellState();
}

class _SidebarRefreshListShellState extends State<_SidebarRefreshListShell> {
  static const Duration _progressDelay = Duration(milliseconds: 120);

  Timer? _delayTimer;
  bool _showProgressChrome = false;

  @override
  void initState() {
    super.initState();
    if (widget.isRefreshing) {
      _scheduleProgressChrome();
    }
  }

  @override
  void didUpdateWidget(covariant _SidebarRefreshListShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isRefreshing != oldWidget.isRefreshing) {
      if (widget.isRefreshing) {
        _scheduleProgressChrome();
      } else {
        _delayTimer?.cancel();
        _delayTimer = null;
        if (_showProgressChrome) {
          _showProgressChrome = false;
        }
      }
    }
  }

  void _scheduleProgressChrome() {
    _delayTimer?.cancel();
    _delayTimer = Timer(_progressDelay, () {
      if (!mounted || !widget.isRefreshing) return;
      setState(() => _showProgressChrome = true);
    });
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final duration = SlateMotion.resolveDuration(
      context,
      duration: SlateMotion.fastDuration,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AnimatedSize(
          duration: duration,
          curve: SlateMotion.effectsCurve,
          alignment: Alignment.topCenter,
          child: _showProgressChrome
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      minHeight: 2.5,
                      color: colorScheme.primary,
                      backgroundColor: colorScheme.primaryContainer.withValues(
                        alpha: 0.5,
                      ),
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity, height: 0),
        ),
        Expanded(
          child: AnimatedOpacity(
            opacity: _showProgressChrome ? 0.56 : 1.0,
            duration: duration,
            curve: SlateMotion.effectsCurve,
            child: widget.child,
          ),
        ),
      ],
    );
  }
}

/// Applies a subtle M3E staggered wave reveal (upward emphasized-decelerate
/// glide + opacity fade) to top-level directory tree items when a refresh
/// finishes, with zero overhead once settled (`animation.value == 1.0`).
class _SidebarRefreshStaggerItem extends StatelessWidget {
  const _SidebarRefreshStaggerItem({
    required this.animation,
    required this.index,
    required this.child,
  });

  final Animation<double> animation;
  final int index;
  final Widget child;

  static const int _maxStaggerIndex = 8;
  static const double _staggerStep = 0.045;
  static const double _itemSpan = 0.64;
  static const double _slideDistance = 10.0;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, itemChild) {
        final t = animation.value;
        if (t >= 1.0) {
          return itemChild!;
        }

        final clampedIndex = index.clamp(0, _maxStaggerIndex);
        final start = clampedIndex * _staggerStep;
        final end = (start + _itemSpan).clamp(0.0, 1.0);
        final raw = ((t - start) / (end - start)).clamp(0.0, 1.0);

        final spatialT = SlateMotion.spatialDefaultCurve.transform(raw);
        final opacityT = SlateMotion.effectsCurve.transform(raw);
        final dy = (1.0 - spatialT) * _slideDistance;
        final opacity = 0.25 + 0.75 * opacityT;

        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: itemChild,
          ),
        );
      },
    );
  }
}
