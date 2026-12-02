import 'package:material_ui/material_ui.dart';

import '../../../core/models/document_type.dart';
import '../../../core/theme/slate_motion.dart';
import '../../../core/theme/slate_tokens.dart';
import '../../../core/widgets/slate_text_prompt_dialog.dart';
import '../../../core/widgets/slate_toast.dart';
import '../../../data/remote/webdav_client.dart';
import '../../../data/storage/local_file_repository.dart';
import '../workspace_controller.dart';

enum _SidebarCreateAction {
  whiteboard,
  mindmap,
  folder,
}

/// Unified docked M3E navigation side panel.
/// Both Local Folder and WebDAV modes share the exact same 52dp header height
/// (aligned with [SlateTopBar]), unified `+` (new file / folder) + `refresh`
/// action order, subfolder navigation bar, and empty state.
class SlateSidebar extends StatelessWidget {
  const SlateSidebar({
    super.key,
    required this.workspace,
    required this.onOpenFilePath,
    required this.onOpenRemoteEntry,
    required this.onSyncPendingRemote,
    required this.onOpenSettings,
  });

  final WorkspaceController workspace;
  final ValueChanged<String> onOpenFilePath;
  final ValueChanged<WebDavRemoteEntry> onOpenRemoteEntry;
  final VoidCallback onSyncPendingRemote;
  final VoidCallback onOpenSettings;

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
  }) async {
    final name = await SlateTextPromptDialog.show(
      context,
      title: '新建文件夹',
      labelText: '文件夹名称',
      confirmLabel: '创建',
    );
    if (name == null || name.trim().isEmpty) return;

    try {
      final msg = isWebDav
          ? await workspace.createRemoteFolder(name.trim())
          : await workspace.createLocalFolder(name.trim());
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
    final isWebDav = workspace.storageSourceMode == StorageSourceMode.webdav;

    return Container(
      width: 248,
      color: colorScheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Unified 52dp header aligned with SlateTopBar
          _buildHeader(context, isWebDav: isWebDav),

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

  Widget _buildHeader(BuildContext context, {required bool isWebDav}) {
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

    return SizedBox(
      height: 52,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
        child: Row(
          children: <Widget>[
            Icon(leadingIcon, size: 17, color: leadingColor),
            const SizedBox(width: 8),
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
  }

  Widget _buildSubfolderBar(
    BuildContext context, {
    required String subPath,
    required VoidCallback onBack,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
      child: Material(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        child: InkWell(
          onTap: onBack,
          borderRadius: BorderRadius.circular(tokens.pillRadius),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.arrow_back_rounded,
                  size: 15,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    subPath,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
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

    final subPath = workspace.localSubPath;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (subPath.isNotEmpty)
          _buildSubfolderBar(
            context,
            subPath: subPath,
            onBack: workspace.navigateLocalUp,
          ),
        Expanded(
          child: workspace.workspaceFiles.isEmpty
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  itemCount: workspace.workspaceFiles.length,
                  itemBuilder: (context, index) {
                    final entry = workspace.workspaceFiles[index];
                    if (entry.isDirectory) {
                      return _SidebarFolderTile(
                        title: entry.name,
                        onTap: () => workspace.enterLocalFolder(entry.path),
                      );
                    }
                    return _SidebarFileTile(
                      title: entry.name,
                      icon: (entry.type ?? DocumentType.whiteboard).icon,
                      isSelected: entry.path == activePath,
                      onTap: () => onOpenFilePath(entry.path),
                      onDelete: () => _handleDeleteLocalFile(context, entry),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildRemoteBody(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final profile = workspace.activeWebdavProfile;
    final activeRemotePath = workspace.activeTab?.remotePath;
    final pendingCount = workspace.pendingRemoteSyncCount;
    final subPath = workspace.remoteSubPath;

    if (profile == null) {
      return _SidebarEmptyState(
        message: '未配置 WebDAV',
        actionIcon: Icons.settings_outlined,
        actionLabel: '前往设置',
        onPressed: onOpenSettings,
      );
    }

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
        if (subPath.isNotEmpty)
          _buildSubfolderBar(
            context,
            subPath: subPath,
            onBack: workspace.navigateRemoteUp,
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
              : workspace.remoteFiles.isEmpty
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
                      itemCount: workspace.remoteFiles.length,
                      itemBuilder: (context, index) {
                        final entry = workspace.remoteFiles[index];
                        if (entry.isDirectory) {
                          return _SidebarFolderTile(
                            title: entry.name,
                            onTap: () =>
                                workspace.enterRemoteFolder(entry.relativePath),
                          );
                        }
                        return _SidebarFileTile(
                          title: entry.name,
                          icon: (entry.type ?? DocumentType.whiteboard).icon,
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

class _SidebarFolderTile extends StatelessWidget {
  const _SidebarFolderTile({
    required this.title,
    required this.onTap,
  });

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(tokens.pillRadius),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.folder_rounded,
                  size: 16,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 8),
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
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarFileTile extends StatefulWidget {
  const _SidebarFileTile({
    required this.title,
    required this.icon,
    required this.isSelected,
    required this.onTap,
    this.onDelete,
  });

  final String title;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  State<_SidebarFileTile> createState() => _SidebarFileTileState();
}

class _SidebarFileTileState extends State<_SidebarFileTile> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final radius = widget.isSelected ? tokens.selectedMorphRadius : 18.0;
    final showDelete = widget.onDelete != null && (_isHovered || widget.isSelected);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: AnimatedContainer(
          duration: SlateMotion.resolveDuration(context),
          curve: SlateMotion.effectsCurve,
          decoration: BoxDecoration(
            color: widget.isSelected
                ? colorScheme.primaryContainer
                : Colors.transparent,
            borderRadius: BorderRadius.circular(radius),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onTap,
              borderRadius: BorderRadius.circular(radius),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  12,
                  8,
                  showDelete ? 6 : 12,
                  8,
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      widget.icon,
                      size: 16,
                      color: widget.isSelected
                          ? colorScheme.onPrimaryContainer
                          : colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.title,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: widget.isSelected
                                  ? colorScheme.onPrimaryContainer
                                  : colorScheme.onSurface,
                              fontWeight: widget.isSelected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                      ),
                    ),
                    if (showDelete) ...<Widget>[
                      const SizedBox(width: 2),
                      Tooltip(
                        message: '删除',
                        child: InkWell(
                          onTap: widget.onDelete,
                          borderRadius: BorderRadius.circular(99),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.delete_outline_rounded,
                              size: 15,
                              color: widget.isSelected
                                  ? colorScheme.onPrimaryContainer
                                  : colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ],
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
