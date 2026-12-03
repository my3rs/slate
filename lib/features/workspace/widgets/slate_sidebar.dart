import 'dart:async';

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

enum _SidebarCreateAction {
  whiteboard,
  mindmap,
  folder,
}

enum _SidebarFileMenuAction {
  rename,
  delete,
}

enum _SidebarFolderMenuAction {
  createSubfolder,
  rename,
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
    final VoidCallback? onRefresh;

    if (isWebDav) {
      leadingIcon = Icons.dns_outlined;
      leadingColor = workspace.isRemoteOnline
          ? colorScheme.onSurfaceVariant
          : colorScheme.onSurfaceVariant.withValues(alpha: 0.55);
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
      leadingColor = colorScheme.onSurfaceVariant;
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
      return SizedBox(
        height: height,
        child: Stack(
          children: <Widget>[
            const Positioned.fill(
              child: WindowDragArea(child: SizedBox.expand()),
            ),
            headerContent,
          ],
        ),
      );
    }
    return headerContent;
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
      return Column(
        key: ValueKey<String>('local_folder_node:${entry.path}'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _SidebarFolderTile(
            key: ValueKey<String>('local_folder:${entry.path}'),
            title: entry.name,
            depth: depth,
            isExpanded: isExpanded,
            isLoading: isLoading,
            onTap: () => workspace.toggleLocalFolderExpanded(entry.path),
            onCreateSubfolder: () => _handleCreateFolder(
              context,
              isWebDav: false,
              parentPath: entry.path,
            ),
            onRename: () => _handleRenameLocalFolder(context, entry),
          ),
          _SidebarCollapsibleSubtree(
            isExpanded: isExpanded && !isLoading,
            childBuilder: (context) {
              final children = workspace.localFolderChildren(entry.path);
              if (children.isEmpty) {
                return _SidebarEmptyFolderRow(depth: depth + 1);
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

    return _SidebarFileTile(
      key: ValueKey<String>('local_file:${entry.path}'),
      title: entry.name,
      icon: (entry.type ?? DocumentType.whiteboard).icon,
      depth: depth,
      alignWithTree: true,
      isSelected: entry.path == activePath,
      onTap: () => onOpenFilePath(entry.path),
      onRename: () => _handleRenameLocalFile(context, entry),
      onDelete: () => _handleDeleteLocalFile(context, entry),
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
      return Column(
        key: ValueKey<String>('remote_folder_node:${entry.relativePath}'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _SidebarFolderTile(
            key: ValueKey<String>('remote_folder:${entry.relativePath}'),
            title: entry.name,
            depth: depth,
            isExpanded: isExpanded,
            isLoading: isLoading,
            onTap: () => workspace.toggleRemoteFolderExpanded(entry.relativePath),
            onCreateSubfolder: () => _handleCreateFolder(
              context,
              isWebDav: true,
              parentPath: entry.relativePath,
            ),
            onRename: () => _handleRenameRemoteFolder(context, entry),
          ),
          _SidebarCollapsibleSubtree(
            isExpanded: isExpanded && !isLoading,
            childBuilder: (context) {
              final children = workspace.remoteFolderChildren(entry.relativePath);
              if (children.isEmpty) {
                return _SidebarEmptyFolderRow(depth: depth + 1);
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

    return _SidebarFileTile(
      key: ValueKey<String>('remote_file:${entry.relativePath}'),
      title: entry.name,
      icon: (entry.type ?? DocumentType.whiteboard).icon,
      depth: depth,
      alignWithTree: true,
      isSelected: entry.relativePath == activeRemotePath,
      onTap: () => onOpenRemoteEntry(entry),
      onRename: () => _handleRenameRemoteFile(context, entry),
      onDelete: () => _handleDeleteRemoteEntry(context, entry),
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

    return entries.isEmpty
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
            itemCount: entries.length,
            itemBuilder: (context, index) {
              return _buildLocalTreeEntry(
                context,
                entries[index],
                0,
                activePath,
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
          child: workspace.isRemoteLoading
              ? const Center(
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : entries.isEmpty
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
                      itemCount: entries.length,
                      itemBuilder: (context, index) {
                        return _buildRemoteTreeEntry(
                          context,
                          entries[index],
                          0,
                          activeRemotePath,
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

class _SidebarFolderTile extends StatelessWidget {
  const _SidebarFolderTile({
    super.key,
    required this.title,
    required this.depth,
    required this.isExpanded,
    required this.isLoading,
    required this.onTap,
    this.onCreateSubfolder,
    this.onRename,
  });

  final String title;
  final int depth;
  final bool isExpanded;
  final bool isLoading;
  final VoidCallback onTap;
  final VoidCallback? onCreateSubfolder;
  final VoidCallback? onRename;

  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final createCallback = onCreateSubfolder;
    final renameCallback = onRename;
    if (createCallback == null && renameCallback == null) return;

    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    final action = await showMenu<_SidebarFolderMenuAction>(
      context: context,
      constraints: kSlateMenuConstraints,
      menuPadding: kSlateMenuPadding,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<_SidebarFolderMenuAction>>[
        if (createCallback != null)
          slatePopupMenuItem<_SidebarFolderMenuAction>(
            value: _SidebarFolderMenuAction.createSubfolder,
            icon: Icons.create_new_folder_outlined,
            label: '新建子文件夹',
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
      case _SidebarFolderMenuAction.createSubfolder:
        createCallback?.call();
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
    final hasContextMenu = onCreateSubfolder != null || onRename != null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: GestureDetector(
        onSecondaryTapUp: !hasContextMenu
            ? null
            : (details) => _showContextMenu(context, details.globalPosition),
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
                    color: colorScheme.onSurfaceVariant,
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
                      isExpanded
                          ? Icons.folder_open_outlined
                          : Icons.folder_outlined,
                      key: ValueKey<bool>(isExpanded),
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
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
    super.key,
    required this.title,
    required this.icon,
    required this.isSelected,
    required this.onTap,
    this.depth = 0,
    this.alignWithTree = false,
    this.onRename,
    this.onDelete,
  });

  final String title;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;
  final int depth;
  final bool alignWithTree;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final renameCallback = onRename;
    final deleteCallback = onDelete;
    if (renameCallback == null && deleteCallback == null) return;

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
    final hasContextMenu = onRename != null || onDelete != null;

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
