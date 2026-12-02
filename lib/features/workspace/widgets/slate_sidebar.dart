import 'package:material_ui/material_ui.dart';

import '../../../core/models/document_type.dart';
import '../../../core/theme/slate_motion.dart';
import '../../../core/theme/slate_tokens.dart';
import '../../../core/widgets/slate_text_prompt_dialog.dart';
import '../../../core/widgets/slate_toast.dart';
import '../../../core/widgets/window_chrome.dart';
import '../../../data/remote/webdav_client.dart';
import '../../../data/storage/local_file_repository.dart';
import '../workspace_controller.dart';

enum _SidebarCreateAction {
  whiteboard,
  mindmap,
  folder,
}

enum _SidebarFileMenuAction {
  delete,
}

enum _SidebarFolderMenuAction {
  createSubfolder,
}

class _LocalTreeNode {
  const _LocalTreeNode({
    required this.entry,
    required this.depth,
  });

  final WorkspaceFileEntry? entry;
  final int depth;
}

class _RemoteTreeNode {
  const _RemoteTreeNode({
    required this.entry,
    required this.depth,
  });

  final WebDavRemoteEntry? entry;
  final int depth;
}

/// Unified docked M3E navigation side panel extending all the way to the top
/// edge of the frameless window.
class SlateSidebar extends StatelessWidget {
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
    final VoidCallback? onRefresh;

    if (isWebDav) {
      leadingIcon = Icons.dns_outlined;
      leadingColor = workspace.isRemoteOnline
          ? colorScheme.primary
          : colorScheme.onSurfaceVariant;
      title = profile?.name ?? 'WebDAV';
      showCreate = profile != null;
      canCreateFolder = profile != null;
      showRefresh = profile != null;
      onRefresh = workspace.isRemoteLoading ? null : workspace.refreshRemoteFiles;
    } else {
      final folderName = folderPath == null || folderPath.isEmpty
          ? null
          : folderPath.split(RegExp(r'[\\/]')).last;
      leadingIcon = Icons.folder_outlined;
      leadingColor = colorScheme.primary;
      title = folderName ?? '本地文件夹';
      showCreate = true;
      canCreateFolder = folderPath != null && folderPath.isNotEmpty;
      showRefresh = folderPath != null && folderPath.isNotEmpty;
      onRefresh = workspace.refreshWorkspaceFiles;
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
                  const PopupMenuItem<_SidebarCreateAction>(
                    value: _SidebarCreateAction.whiteboard,
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.draw_rounded, size: 17),
                        SizedBox(width: 10),
                        Text('新建白板'),
                      ],
                    ),
                  ),
                  const PopupMenuItem<_SidebarCreateAction>(
                    value: _SidebarCreateAction.mindmap,
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.account_tree_rounded, size: 17),
                        SizedBox(width: 10),
                        Text('新建导图'),
                      ],
                    ),
                  ),
                  if (canCreateFolder)
                    const PopupMenuItem<_SidebarCreateAction>(
                      value: _SidebarCreateAction.folder,
                      child: Row(
                        children: <Widget>[
                          Icon(Icons.create_new_folder_outlined, size: 17),
                          SizedBox(width: 10),
                          Text('新建文件夹'),
                        ],
                      ),
                    ),
                ],
              ),
            if (showRefresh)
              IconButton(
                icon: const Icon(Icons.refresh_rounded, size: 17),
                tooltip: '刷新',
                style: IconButton.styleFrom(
                  fixedSize: const Size(32, 32),
                  minimumSize: const Size(32, 32),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: onRefresh,
              ),
          ],
        ),
      ),
    );

    if (draggable) {
      return WindowDragArea(child: headerContent);
    }
    return headerContent;
  }

  void _collectLocalTreeNodes(
    List<WorkspaceFileEntry> entries,
    int depth,
    List<_LocalTreeNode> out,
  ) {
    for (final entry in entries) {
      out.add(_LocalTreeNode(entry: entry, depth: depth));
      if (entry.isDirectory &&
          workspace.isLocalFolderExpanded(entry.path) &&
          !workspace.isLocalFolderLoading(entry.path)) {
        final children = workspace.localFolderChildren(entry.path);
        if (children.isEmpty) {
          out.add(_LocalTreeNode(entry: null, depth: depth + 1));
        } else {
          _collectLocalTreeNodes(children, depth + 1, out);
        }
      }
    }
  }

  void _collectRemoteTreeNodes(
    List<WebDavRemoteEntry> entries,
    int depth,
    List<_RemoteTreeNode> out,
  ) {
    for (final entry in entries) {
      out.add(_RemoteTreeNode(entry: entry, depth: depth));
      if (entry.isDirectory &&
          workspace.isRemoteFolderExpanded(entry.relativePath) &&
          !workspace.isRemoteFolderLoading(entry.relativePath)) {
        final children = workspace.remoteFolderChildren(entry.relativePath);
        if (children.isEmpty) {
          out.add(_RemoteTreeNode(entry: null, depth: depth + 1));
        } else {
          _collectRemoteTreeNodes(children, depth + 1, out);
        }
      }
    }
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

    final nodes = <_LocalTreeNode>[];
    _collectLocalTreeNodes(workspace.workspaceFiles, 0, nodes);

    return nodes.isEmpty
        ? Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Text(
              '暂无文件',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
          )
        : ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            itemCount: nodes.length,
            itemBuilder: (context, index) {
              final node = nodes[index];
              final entry = node.entry;
              if (entry == null) {
                return _SidebarEmptyFolderRow(depth: node.depth);
              }
              if (entry.isDirectory) {
                return _SidebarFolderTile(
                  title: entry.name,
                  depth: node.depth,
                  isExpanded: workspace.isLocalFolderExpanded(entry.path),
                  isLoading: workspace.isLocalFolderLoading(entry.path),
                  onTap: () => workspace.toggleLocalFolderExpanded(entry.path),
                  onCreateSubfolder: () => _handleCreateFolder(
                    context,
                    isWebDav: false,
                    parentPath: entry.path,
                  ),
                );
              }
              return _SidebarFileTile(
                title: entry.name,
                icon: (entry.type ?? DocumentType.whiteboard).icon,
                depth: node.depth,
                alignWithTree: true,
                isSelected: entry.path == activePath,
                onTap: () => onOpenFilePath(entry.path),
                onDelete: () => _handleDeleteLocalFile(context, entry),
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

    final nodes = <_RemoteTreeNode>[];
    _collectRemoteTreeNodes(workspace.remoteFiles, 0, nodes);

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
          child: workspace.isRemoteLoading
              ? const Center(
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : nodes.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: Text(
                        '暂无文件',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                      itemCount: nodes.length,
                      itemBuilder: (context, index) {
                        final node = nodes[index];
                        final entry = node.entry;
                        if (entry == null) {
                          return _SidebarEmptyFolderRow(depth: node.depth);
                        }
                        if (entry.isDirectory) {
                          return _SidebarFolderTile(
                            title: entry.name,
                            depth: node.depth,
                            isExpanded: workspace
                                .isRemoteFolderExpanded(entry.relativePath),
                            isLoading: workspace
                                .isRemoteFolderLoading(entry.relativePath),
                            onTap: () => workspace
                                .toggleRemoteFolderExpanded(entry.relativePath),
                            onCreateSubfolder: () => _handleCreateFolder(
                              context,
                              isWebDav: true,
                              parentPath: entry.relativePath,
                            ),
                          );
                        }
                        return _SidebarFileTile(
                          title: entry.name,
                          icon: (entry.type ?? DocumentType.whiteboard).icon,
                          depth: node.depth,
                          alignWithTree: true,
                          isSelected: entry.relativePath == activeRemotePath,
                          onTap: () => onOpenRemoteEntry(entry),
                          onDelete: () =>
                              _handleDeleteRemoteEntry(context, entry),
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

class _SidebarEmptyFolderRow extends StatelessWidget {
  const _SidebarEmptyFolderRow({required this.depth});

  final int depth;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final leftPadding = 8.0 + depth * 14.0 + 18.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(leftPadding, 5, 10, 5),
      child: Text(
        '空文件夹',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
            ),
      ),
    );
  }
}

class _SidebarFolderTile extends StatelessWidget {
  const _SidebarFolderTile({
    required this.title,
    required this.depth,
    required this.isExpanded,
    required this.isLoading,
    required this.onTap,
    this.onCreateSubfolder,
  });

  final String title;
  final int depth;
  final bool isExpanded;
  final bool isLoading;
  final VoidCallback onTap;
  final VoidCallback? onCreateSubfolder;

  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final createCallback = onCreateSubfolder;
    if (createCallback == null) return;

    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    final action = await showMenu<_SidebarFolderMenuAction>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: const <PopupMenuEntry<_SidebarFolderMenuAction>>[
        PopupMenuItem<_SidebarFolderMenuAction>(
          value: _SidebarFolderMenuAction.createSubfolder,
          child: Row(
            children: <Widget>[
              Icon(Icons.create_new_folder_outlined, size: 17),
              SizedBox(width: 10),
              Text('新建子文件夹'),
            ],
          ),
        ),
      ],
    );
    if (action == _SidebarFolderMenuAction.createSubfolder && context.mounted) {
      createCallback();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final leftPadding = 8.0 + depth * 14.0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: GestureDetector(
        onSecondaryTapUp: onCreateSubfolder == null
            ? null
            : (details) => _showContextMenu(context, details.globalPosition),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(tokens.pillRadius),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(tokens.pillRadius),
            child: Padding(
              padding: EdgeInsets.fromLTRB(leftPadding, 7, 10, 7),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: Center(
                      child: isLoading
                          ? const SizedBox(
                              width: 11,
                              height: 11,
                              child: CircularProgressIndicator(strokeWidth: 1.6),
                            )
                          : AnimatedRotation(
                              turns: isExpanded ? 0.25 : 0.0,
                              duration: SlateMotion.resolveDuration(
                                context,
                                duration: SlateMotion.fastDuration,
                              ),
                              curve: SlateMotion.effectsCurve,
                              child: Icon(
                                Icons.keyboard_arrow_right_rounded,
                                size: 16,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    isExpanded
                        ? Icons.folder_open_rounded
                        : Icons.folder_rounded,
                    size: 16,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      title,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colorScheme.onSurface,
                            fontWeight: FontWeight.w500,
                          ),
                    ),
                  ),
                ],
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
    required this.title,
    required this.icon,
    required this.isSelected,
    required this.onTap,
    this.depth = 0,
    this.alignWithTree = false,
    this.onDelete,
  });

  final String title;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;
  final int depth;
  final bool alignWithTree;
  final VoidCallback? onDelete;

  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final deleteCallback = onDelete;
    if (deleteCallback == null) return;

    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    final colorScheme = Theme.of(context).colorScheme;
    final action = await showMenu<_SidebarFileMenuAction>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<_SidebarFileMenuAction>>[
        PopupMenuItem<_SidebarFileMenuAction>(
          value: _SidebarFileMenuAction.delete,
          child: Row(
            children: <Widget>[
              Icon(
                Icons.delete_outline_rounded,
                size: 17,
                color: colorScheme.error,
              ),
              const SizedBox(width: 10),
              Text(
                '删除',
                style: TextStyle(color: colorScheme.error),
              ),
            ],
          ),
        ),
      ],
    );
    if (action == _SidebarFileMenuAction.delete && context.mounted) {
      deleteCallback();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final radius = isSelected ? tokens.selectedMorphRadius : 18.0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: GestureDetector(
        onSecondaryTapUp: onDelete == null
            ? null
            : (details) => _showContextMenu(context, details.globalPosition),
        child: AnimatedContainer(
          duration: SlateMotion.resolveDuration(context),
          curve: SlateMotion.effectsCurve,
          decoration: BoxDecoration(
            color:
                isSelected ? colorScheme.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(radius),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(radius),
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
