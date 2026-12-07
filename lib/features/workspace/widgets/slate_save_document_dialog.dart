import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/models/tab_document.dart';
import '../../../core/theme/slate_motion.dart';
import '../../../core/widgets/slate_text_prompt_dialog.dart';
import '../../../core/widgets/slate_toast.dart';
import '../workspace_controller.dart';

/// Whether the user chose to save inside the active workspace tree or via the
/// native OS save file dialog.
enum SlateSaveTargetKind {
  workspaceFolder,
  systemPicker,
}

/// Confirmed save target returned by [SlateSaveDocumentDialog].
@immutable
class SlateSaveTargetSelection {
  const SlateSaveTargetSelection.workspaceFolder({
    required this.fileName,
    required this.folderPath,
  })  : kind = SlateSaveTargetKind.workspaceFolder,
        initialDirectory = null;

  const SlateSaveTargetSelection.systemPicker({
    required this.fileName,
    this.initialDirectory,
  })  : kind = SlateSaveTargetKind.systemPicker,
        folderPath = '';

  final SlateSaveTargetKind kind;

  /// Base file name without extension.
  final String fileName;

  /// Selected folder path: absolute local directory path in local mode, or
  /// relative WebDAV path (empty string = root) in WebDAV mode.
  final String folderPath;

  /// Optional initial local directory hint when opening the native OS picker.
  final String? initialDirectory;
}

class _FolderNode {
  const _FolderNode({
    required this.path,
    required this.name,
  });

  final String path;
  final String name;
}

/// M3E save dialog allowing the user to name an untitled document AND choose
/// any target directory (root, nested subfolder, newly created folder, or OS
/// native file picker).
class SlateSaveDocumentDialog extends StatefulWidget {
  const SlateSaveDocumentDialog({
    super.key,
    required this.workspace,
    required this.document,
  });

  final WorkspaceController workspace;
  final TabDocument document;

  static Future<SlateSaveTargetSelection?> show(
    BuildContext context, {
    required WorkspaceController workspace,
    required TabDocument document,
  }) {
    return showDialog<SlateSaveTargetSelection>(
      context: context,
      builder: (_) => SlateSaveDocumentDialog(
        workspace: workspace,
        document: document,
      ),
    );
  }

  @override
  State<SlateSaveDocumentDialog> createState() =>
      _SlateSaveDocumentDialogState();
}

class _SlateSaveDocumentDialogState extends State<SlateSaveDocumentDialog> {
  late final TextEditingController _nameController;
  late final bool _isWebDav;
  late final String _rootPath;
  late final String _rootDisplayName;

  late String _selectedFolderPath;
  final Set<String> _expandedFolders = <String>{};
  final Set<String> _loadingFolders = <String>{};
  final Set<String> _loadedFolders = <String>{};
  final Map<String, List<_FolderNode>> _childrenByFolder =
      <String, List<_FolderNode>>{};

  String? _nameError;
  String? _folderError;

  WorkspaceController get workspace => widget.workspace;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.document.title);
    if (widget.document.title.isNotEmpty) {
      _nameController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.document.title.length,
      );
    }

    _isWebDav = workspace.storageSourceMode == StorageSourceMode.webdav;
    if (_isWebDav) {
      _rootPath = '';
      _rootDisplayName = workspace.activeWebdavProfile?.name ?? 'WebDAV';
      _selectedFolderPath = '';
      final seeded = workspace.remoteFiles
          .where((e) => e.isDirectory)
          .map((e) => _FolderNode(path: e.relativePath, name: e.name))
          .toList(growable: false);
      if (seeded.isNotEmpty || workspace.isRemoteOnline) {
        _childrenByFolder[_rootPath] = seeded;
        _loadedFolders.add(_rootPath);
      } else {
        _loadSubdirectories(_rootPath);
      }
    } else {
      _rootPath = workspace.workspaceFolderPath ?? '';
      _rootDisplayName = _rootPath.isEmpty
          ? '本地文件夹'
          : _rootPath
              .replaceFirst(RegExp(r'[\\/]+$'), '')
              .split(RegExp(r'[\\/]'))
              .last;
      _selectedFolderPath = _rootPath;
      final seeded = workspace.workspaceFiles
          .where((e) => e.isDirectory)
          .map((e) => _FolderNode(path: e.path, name: e.name))
          .toList(growable: false);
      _childrenByFolder[_rootPath] = seeded;
      _loadedFolders.add(_rootPath);
      // Refresh root subdirectories in background in case disk changed.
      _loadSubdirectories(_rootPath, silent: true);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _loadSubdirectories(
    String folderPath, {
    bool silent = false,
  }) async {
    if (!silent) {
      setState(() {
        _loadingFolders.add(folderPath);
        _folderError = null;
      });
    }
    try {
      final List<_FolderNode> nodes;
      if (_isWebDav) {
        final dirs = await workspace.listRemoteSubdirectories(folderPath);
        nodes = dirs
            .map((e) => _FolderNode(path: e.relativePath, name: e.name))
            .toList(growable: false);
      } else {
        final dirs = await workspace.listLocalSubdirectories(folderPath);
        nodes = dirs
            .map((e) => _FolderNode(path: e.path, name: e.name))
            .toList(growable: false);
      }
      if (!mounted) return;
      setState(() {
        _childrenByFolder[folderPath] = nodes;
        _loadedFolders.add(folderPath);
        _loadingFolders.remove(folderPath);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingFolders.remove(folderPath);
        if (!silent) {
          _expandedFolders.remove(folderPath);
          _folderError = '读取子文件夹失败：$e';
        }
      });
    }
  }

  Future<void> _toggleExpand(String folderPath) async {
    if (_expandedFolders.contains(folderPath)) {
      setState(() => _expandedFolders.remove(folderPath));
      return;
    }
    setState(() => _expandedFolders.add(folderPath));
    if (!_loadedFolders.contains(folderPath)) {
      await _loadSubdirectories(folderPath);
    }
  }

  String _selectedPathDisplayLabel() {
    if (_selectedFolderPath == _rootPath) {
      return '$_rootDisplayName（根目录）';
    }
    if (_isWebDav) {
      return '$_rootDisplayName / ${_selectedFolderPath.replaceAll('/', ' / ')}';
    }
    final normalizedRoot =
        _rootPath.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '');
    final normalizedSelected = _selectedFolderPath
        .replaceAll('\\', '/')
        .replaceFirst(RegExp(r'/+$'), '');
    if (normalizedSelected.startsWith('$normalizedRoot/')) {
      final rel = normalizedSelected.substring(normalizedRoot.length + 1);
      return '$_rootDisplayName / ${rel.replaceAll('/', ' / ')}';
    }
    return _selectedFolderPath;
  }

  Future<void> _handleCreateFolder() async {
    final name = await SlateTextPromptDialog.show(
      context,
      title: '新建文件夹',
      subtitle: '创建位置：${_selectedPathDisplayLabel()}',
      labelText: '文件夹名称',
      confirmLabel: '创建',
    );
    if (name == null || name.trim().isEmpty || !mounted) return;

    final clean = name.trim();
    final parentPath = _selectedFolderPath;
    try {
      if (_isWebDav) {
        await workspace.createRemoteFolder(
          clean,
          parentRelativePath: parentPath,
        );
      } else {
        await workspace.createLocalFolder(
          clean,
          parentPath: parentPath,
        );
      }
      if (!mounted) return;

      // Refresh parent's children and auto-select the newly created folder.
      await _loadSubdirectories(parentPath);
      if (!mounted) return;

      final String newFolderPath;
      if (_isWebDav) {
        newFolderPath = parentPath.isEmpty ? clean : '$parentPath/$clean';
      } else {
        final sep = Platform.pathSeparator;
        final normalizedParent =
            parentPath.endsWith('/') || parentPath.endsWith(r'\')
                ? parentPath
                : '$parentPath$sep';
        newFolderPath = '$normalizedParent$clean';
      }

      setState(() {
        if (parentPath != _rootPath) {
          _expandedFolders.add(parentPath);
        }
        _selectedFolderPath = newFolderPath;
        _childrenByFolder[newFolderPath] = const <_FolderNode>[];
        _loadedFolders.add(newFolderPath);
      });
    } catch (e) {
      if (mounted) {
        SlateToast.show(context, '创建文件夹失败：$e', isError: true);
      }
    }
  }

  String? _validateFileName(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return '请输入文件名';
    if (clean == '.' ||
        clean == '..' ||
        clean.contains('/') ||
        clean.contains(r'\')) {
      return '文件名不能包含 / 或 \\';
    }
    return null;
  }

  void _submitWorkspaceSave() {
    final error = _validateFileName(_nameController.text);
    if (error != null) {
      setState(() => _nameError = error);
      return;
    }
    Navigator.of(context).pop(
      SlateSaveTargetSelection.workspaceFolder(
        fileName: _nameController.text.trim(),
        folderPath: _selectedFolderPath,
      ),
    );
  }

  void _chooseSystemPicker() {
    final raw = _nameController.text.trim();
    final safeName = _validateFileName(raw) == null
        ? raw
        : widget.document.title;
    Navigator.of(context).pop(
      SlateSaveTargetSelection.systemPicker(
        fileName: safeName,
        initialDirectory: _isWebDav ? workspace.workspaceFolderPath : _selectedFolderPath,
      ),
    );
  }

  List<Widget> _buildSubtreeWidgets(String parentPath, int depth) {
    final children = _childrenByFolder[parentPath] ?? const <_FolderNode>[];
    final widgets = <Widget>[];
    for (final node in children) {
      final isExpanded = _expandedFolders.contains(node.path);
      final isLoading = _loadingFolders.contains(node.path);
      final isLoaded = _loadedFolders.contains(node.path);
      final grandChildren =
          _childrenByFolder[node.path] ?? const <_FolderNode>[];
      final hasKnownNoChildren = isLoaded && grandChildren.isEmpty;

      widgets.add(
        _SaveFolderRow(
          key: ValueKey<String>('save_folder:${node.path}'),
          title: node.name,
          depth: depth,
          isSelected: _selectedFolderPath == node.path,
          isExpanded: isExpanded,
          isLoading: isLoading,
          showChevron: !hasKnownNoChildren,
          onSelect: () => setState(() => _selectedFolderPath = node.path),
          onToggleExpand: () => _toggleExpand(node.path),
        ),
      );
      if (isExpanded && !isLoading && grandChildren.isNotEmpty) {
        widgets.addAll(_buildSubtreeWidgets(node.path, depth + 1));
      }
    }
    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final rootChildren = _childrenByFolder[_rootPath] ?? const <_FolderNode>[];
    final isRootLoading = _loadingFolders.contains(_rootPath);

    return AlertDialog(
      title: Text('保存${widget.document.type.displayName}'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              controller: _nameController,
              autofocus: true,
              decoration: InputDecoration(
                labelText: '文件名',
                suffixText: widget.document.type.defaultExtension,
                errorText: _nameError,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onChanged: (_) {
                if (_nameError != null) {
                  setState(() => _nameError = null);
                }
              },
              onSubmitted: (_) => _submitWorkspaceSave(),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '保存位置',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Tooltip(
                  message: '在当前选中位置新建文件夹',
                  child: TextButton.icon(
                    onPressed: _handleCreateFolder,
                    icon: const Icon(
                      Icons.create_new_folder_outlined,
                      size: 16,
                    ),
                    label: const Text('新建文件夹'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _selectedPathDisplayLabel(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              height: 210,
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                children: <Widget>[
                  _SaveFolderRow(
                    key: const ValueKey<String>('save_folder_root'),
                    title: _rootDisplayName,
                    badge: '根目录',
                    icon: _isWebDav
                        ? Icons.dns_outlined
                        : Icons.folder_rounded,
                    depth: 0,
                    isSelected: _selectedFolderPath == _rootPath,
                    isExpanded: true,
                    isLoading: isRootLoading,
                    showChevron: false,
                    onSelect: () =>
                        setState(() => _selectedFolderPath = _rootPath),
                    onToggleExpand: () {},
                  ),
                  if (_folderError != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(28, 8, 12, 8),
                      child: Text(
                        _folderError!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.error,
                        ),
                      ),
                    )
                  else if (rootChildren.isNotEmpty)
                    ..._buildSubtreeWidgets(_rootPath, 1),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton.icon(
          onPressed: _chooseSystemPicker,
          icon: const Icon(Icons.folder_open_rounded, size: 16),
          label: Text(_isWebDav ? '保存到本地...' : '选择其他位置...'),
        ),
        const SizedBox(width: 8),
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submitWorkspaceSave,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _SaveFolderRow extends StatelessWidget {
  const _SaveFolderRow({
    super.key,
    required this.title,
    required this.depth,
    required this.isSelected,
    required this.isExpanded,
    required this.isLoading,
    required this.showChevron,
    required this.onSelect,
    required this.onToggleExpand,
    this.badge,
    this.icon,
  });

  final String title;
  final String? badge;
  final IconData? icon;
  final int depth;
  final bool isSelected;
  final bool isExpanded;
  final bool isLoading;
  final bool showChevron;
  final VoidCallback onSelect;
  final VoidCallback onToggleExpand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final fgColor = isSelected
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurface;
    final iconColor = isSelected
        ? colorScheme.primary
        : colorScheme.onSurfaceVariant;
    final leftIndent = depth == 0 ? 8.0 : 8.0 + (depth - 1) * 18.0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: isSelected
            ? colorScheme.primaryContainer
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onSelect,
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            height: 34,
            child: Padding(
              padding: EdgeInsets.only(left: leftIndent, right: 10),
              child: Row(
                children: <Widget>[
                  if (depth > 0)
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: isLoading
                          ? const Center(
                              child: SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                ),
                              ),
                            )
                          : showChevron
                              ? InkWell(
                                  key: ValueKey<String>(
                                    'save_folder_expand:$title',
                                  ),
                                  onTap: onToggleExpand,
                                  borderRadius: BorderRadius.circular(6),
                                  child: Center(
                                    child: AnimatedRotation(
                                      turns: isExpanded ? 0.25 : 0.0,
                                      duration: SlateMotion.resolveDuration(
                                        context,
                                        duration: SlateMotion.fastDuration,
                                      ),
                                      curve: SlateMotion.effectsCurve,
                                      child: Icon(
                                        Icons.keyboard_arrow_right_rounded,
                                        size: 16,
                                        color: iconColor,
                                      ),
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                    ),
                  Icon(
                    icon ??
                        (isExpanded
                            ? Icons.folder_open_rounded
                            : Icons.folder_outlined),
                    size: 17,
                    color: iconColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            title,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: fgColor,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                        if (badge != null) ...<Widget>[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? colorScheme.primary.withValues(alpha: 0.14)
                                  : colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              badge!,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: isSelected
                                    ? colorScheme.primary
                                    : colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (isSelected)
                    Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: colorScheme.primary,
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
