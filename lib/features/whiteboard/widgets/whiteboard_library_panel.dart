import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:markdraw/markdraw.dart' hide TextAlign;
import 'package:material_ui/material_ui.dart' hide Element, SelectionOverlay;

import '../../../core/theme/slate_tokens.dart';
import '../../../core/widgets/slate_menu.dart';
import '../../../core/widgets/slate_text_prompt_dialog.dart';
import '../../../core/widgets/slate_toast.dart';
import '../../../data/storage/whiteboard_library_store.dart';
import '../slate_markdraw_controller.dart';

enum _LibraryCardAction {
  insert,
  rename,
  duplicate,
  exportSingle,
  delete,
}

enum _LibraryGroupAction {
  rename,
  exportGroup,
  deleteGroup,
}

/// Native Chinese M3E floating library management panel for the whiteboard.
///
/// Replaces `markdraw`'s hardcoded English `LibraryPanel` with:
/// - Workspace-wide persistent library backed by [WhiteboardLibraryStore]
/// - Live vector thumbnail previews rendered via [StaticCanvasPainter]
/// - Search filter, add-selection-to-library, click/drag placement
/// - Rename, duplicate, single/batch export, single/batch delete, and clear-all
class WhiteboardLibraryPanel extends StatefulWidget {
  const WhiteboardLibraryPanel({
    super.key,
    required this.store,
    required this.controller,
    required this.canvasSize,
    required this.onImportLibrary,
    required this.onExportLibrary,
    required this.onExportSelectedItems,
    required this.onPlaceItem,
    required this.onAddSelectionToLibrary,
    required this.onClose,
  });

  final WhiteboardLibraryStore store;
  final SlateMarkdrawController controller;
  final Size canvasSize;
  final VoidCallback onImportLibrary;
  final VoidCallback onExportLibrary;
  final Future<void> Function(Set<String> itemIds, {String? suggestedName})
      onExportSelectedItems;
  final ValueChanged<LibraryItem> onPlaceItem;
  final Future<void> Function() onAddSelectionToLibrary;
  final VoidCallback onClose;

  @override
  State<WhiteboardLibraryPanel> createState() => _WhiteboardLibraryPanelState();
}

class _WhiteboardLibraryPanelState extends State<WhiteboardLibraryPanel> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _selectedIds = <String>{};
  final Set<String> _collapsedGroups = <String>{};
  String _searchQuery = '';
  bool _isSelectionMode = false;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    widget.store.addListener(_pruneSelection);
  }

  @override
  void didUpdateWidget(covariant WhiteboardLibraryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_pruneSelection);
      widget.store.addListener(_pruneSelection);
      _pruneSelection();
    }
  }

  @override
  void dispose() {
    widget.store.removeListener(_pruneSelection);
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    final next = _searchController.text;
    if (next == _searchQuery) return;
    setState(() => _searchQuery = next);
  }

  void _pruneSelection() {
    if (_selectedIds.isEmpty && !_isSelectionMode) return;
    final validIds = widget.store.items.map((item) => item.id).toSet();
    final before = _selectedIds.length;
    _selectedIds.removeWhere((id) => !validIds.contains(id));
    final shouldExitSelection = _isSelectionMode && validIds.isEmpty;
    if (_selectedIds.length != before || shouldExitSelection) {
      if (mounted) {
        setState(() {
          if (shouldExitSelection) {
            _isSelectionMode = false;
          }
        });
      }
    }
  }

  void _toggleSelectionMode() {
    setState(() {
      _isSelectionMode = !_isSelectionMode;
      if (!_isSelectionMode) {
        _selectedIds.clear();
      }
    });
  }

  void _toggleItemSelected(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _toggleSelectAll(List<LibraryItem> visibleItems) {
    final visibleIds = visibleItems.map((item) => item.id).toSet();
    final allSelected = visibleIds.isNotEmpty &&
        visibleIds.every((id) => _selectedIds.contains(id));
    setState(() {
      if (allSelected) {
        _selectedIds.removeAll(visibleIds);
      } else {
        _selectedIds.addAll(visibleIds);
      }
    });
  }

  Future<void> _renameItem(LibraryItem item) async {
    final nextName = await SlateTextPromptDialog.show(
      context,
      title: '重命名素材',
      confirmLabel: '确定',
      labelText: '素材名称',
      initialValue: item.name,
      selectAllOnOpen: true,
    );
    if (!mounted || nextName == null) return;
    final trimmed = nextName.trim();
    if (trimmed.isEmpty) {
      SlateToast.show(context, '素材名称不能为空', isError: true);
      return;
    }
    final changed = await widget.store.renameItem(item.id, trimmed);
    if (mounted && changed) {
      SlateToast.show(context, '已重命名为「$trimmed」');
    }
  }

  Future<void> _duplicateItem(LibraryItem item) async {
    final copy = await widget.store.duplicateItem(item.id);
    if (mounted && copy != null) {
      SlateToast.show(context, '已复制素材「${copy.name}」');
    }
  }

  Future<void> _deleteSingleItem(LibraryItem item) async {
    final removed = await widget.store.removeItem(item.id);
    if (mounted && removed) {
      SlateToast.show(context, '已删除素材「${item.name}」');
    }
  }

  Future<void> _deleteSelectedItems() async {
    if (_selectedIds.isEmpty) return;
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('删除选中素材'),
          content: Text('确定要删除已选中的 $count 个素材吗？此操作无法撤销。'),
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
    if (!mounted || confirmed != true) return;
    final idsToDelete = Set<String>.of(_selectedIds);
    final removed = await widget.store.removeItems(idsToDelete);
    if (mounted) {
      setState(() {
        _selectedIds.clear();
        if (widget.store.isEmpty) {
          _isSelectionMode = false;
        }
      });
      if (removed > 0) {
        SlateToast.show(context, '已删除 $removed 个素材');
      }
    }
  }

  Future<void> _clearAllItems() async {
    if (widget.store.isEmpty) return;
    final count = widget.store.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('清空素材库'),
          content: Text('确定要清空全部 $count 个素材吗？建议先导出备份，清空后无法撤销。'),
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
              child: const Text('清空'),
            ),
          ],
        );
      },
    );
    if (!mounted || confirmed != true) return;
    final removed = await widget.store.clearAll();
    if (mounted) {
      setState(() {
        _isSelectionMode = false;
        _selectedIds.clear();
      });
      if (removed > 0) {
        SlateToast.show(context, '已清空素材库（共移除 $removed 个素材）');
      }
    }
  }

  void _toggleGroupCollapsed(String groupName) {
    setState(() {
      if (_collapsedGroups.contains(groupName)) {
        _collapsedGroups.remove(groupName);
      } else {
        _collapsedGroups.add(groupName);
      }
    });
  }

  void _toggleSelectGroup(WhiteboardLibraryGroup group) {
    final groupIds = group.items.map((item) => item.id).toSet();
    final allSelected =
        groupIds.isNotEmpty && groupIds.every((id) => _selectedIds.contains(id));
    setState(() {
      if (allSelected) {
        _selectedIds.removeAll(groupIds);
      } else {
        _selectedIds.addAll(groupIds);
      }
    });
  }

  Future<void> _renameGroup(String oldName) async {
    final nextName = await SlateTextPromptDialog.show(
      context,
      title: '重命名分组',
      confirmLabel: '确定',
      labelText: '分组名称',
      initialValue: oldName,
      selectAllOnOpen: true,
    );
    if (!mounted || nextName == null) return;
    final trimmed = nextName.trim();
    if (trimmed.isEmpty) {
      SlateToast.show(context, '分组名称不能为空', isError: true);
      return;
    }
    final wasCollapsed = _collapsedGroups.contains(oldName);
    final changed = await widget.store.renameGroup(oldName, trimmed);
    if (!mounted || !changed) return;
    if (wasCollapsed) {
      setState(() {
        _collapsedGroups.remove(oldName);
        _collapsedGroups.add(trimmed);
      });
    }
    SlateToast.show(context, '已重命名分组为「$trimmed」');
  }

  Future<void> _deleteGroup(WhiteboardLibraryGroup group) async {
    final count = group.items.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('删除素材分组'),
          content: Text('确定要删除分组「${group.name}」及其中的 $count 个素材吗？此操作无法撤销。'),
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
    if (!mounted || confirmed != true) return;
    final removed = await widget.store.removeGroup(group.name);
    if (mounted) {
      _collapsedGroups.remove(group.name);
      if (removed > 0) {
        SlateToast.show(context, '已删除分组「${group.name}」（$removed 个素材）');
      }
    }
  }

  Future<void> _handleGroupAction(
    WhiteboardLibraryGroup group,
    _LibraryGroupAction action,
  ) async {
    switch (action) {
      case _LibraryGroupAction.rename:
        await _renameGroup(group.name);
      case _LibraryGroupAction.exportGroup:
        await widget.onExportSelectedItems(
          group.items.map((item) => item.id).toSet(),
          suggestedName: group.name,
        );
      case _LibraryGroupAction.deleteGroup:
        await _deleteGroup(group);
    }
  }

  Future<void> _handleCardAction(
    LibraryItem item,
    _LibraryCardAction action,
  ) async {
    switch (action) {
      case _LibraryCardAction.insert:
        widget.onPlaceItem(item);
      case _LibraryCardAction.rename:
        await _renameItem(item);
      case _LibraryCardAction.duplicate:
        await _duplicateItem(item);
      case _LibraryCardAction.exportSingle:
        await widget.onExportSelectedItems(
          <String>{item.id},
          suggestedName: item.name,
        );
      case _LibraryCardAction.delete:
        await _deleteSingleItem(item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.slateTokens;
    final isDark = theme.brightness == Brightness.dark;

    const panelRadius = BorderRadius.all(Radius.circular(20));
    final panelFill = tokens.floatingSurface.withValues(
      alpha: isDark ? 0.78 : 0.84,
    );
    final panelBorder = colorScheme.outlineVariant.withValues(
      alpha: isDark ? 0.42 : 0.65,
    );

    return RepaintBoundary(
      child: TextFieldTapRegion(
        child: SizedBox(
          width: 284,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: panelRadius,
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: colorScheme.shadow.withValues(
                    alpha: isDark ? 0.34 : 0.10,
                  ),
                  blurRadius: 16,
                  offset: Offset.zero,
                  blurStyle: BlurStyle.outer,
                ),
                BoxShadow(
                  color: colorScheme.shadow.withValues(
                    alpha: isDark ? 0.16 : 0.05,
                  ),
                  blurRadius: 4,
                  offset: Offset.zero,
                  blurStyle: BlurStyle.outer,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: panelRadius,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: panelFill,
                    borderRadius: panelRadius,
                    border: Border.all(color: panelBorder, width: 1),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: ListenableBuilder(
                      listenable: Listenable.merge(<Listenable>[
                        widget.store,
                        widget.controller,
                      ]),
                      builder: (context, _) {
                        final allItems = widget.store.items;
                        final visibleGroups =
                            widget.store.groupedItems(query: _searchQuery);
                        final visibleItems = <LibraryItem>[
                          for (final group in visibleGroups) ...group.items,
                        ];
                        final selectedCount = widget.controller.selectedElements.length;
                        final hasCanvasSelection = selectedCount > 0;

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _buildHeader(
                              context,
                              totalCount: allItems.length,
                            ),
                            Divider(
                              height: 1,
                              color: colorScheme.outlineVariant
                                  .withValues(alpha: 0.45),
                            ),
                            if (hasCanvasSelection)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  10,
                                  10,
                                  10,
                                  2,
                                ),
                                child: FilledButton.tonalIcon(
                                  onPressed: () => unawaited(
                                    widget.onAddSelectionToLibrary(),
                                  ),
                                  icon: const Icon(
                                    Icons.add_box_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    '保存选中图形到素材库 ($selectedCount)',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  style: FilledButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                  ),
                                ),
                              ),
                            if (allItems.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  10,
                                  8,
                                  10,
                                  6,
                                ),
                                child: SizedBox(
                                  height: 34,
                                  child: TextField(
                                    controller: _searchController,
                                    style: theme.textTheme.bodySmall,
                                    decoration: InputDecoration(
                                      isDense: true,
                                      hintText: '搜索素材或分组...',
                                      hintStyle: theme.textTheme.bodySmall
                                          ?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                      prefixIcon: Icon(
                                        Icons.search_rounded,
                                        size: 16,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                      prefixIconConstraints:
                                          const BoxConstraints(
                                        minWidth: 32,
                                        minHeight: 32,
                                      ),
                                      suffixIcon: _searchQuery.isEmpty
                                          ? null
                                          : IconButton(
                                              icon: const Icon(
                                                Icons.close_rounded,
                                                size: 15,
                                              ),
                                              tooltip: '清空搜索',
                                              padding: EdgeInsets.zero,
                                              constraints:
                                                  const BoxConstraints(
                                                minWidth: 28,
                                                minHeight: 28,
                                              ),
                                              onPressed: () =>
                                                  _searchController.clear(),
                                            ),
                                      filled: true,
                                      fillColor: colorScheme.surface
                                          .withValues(alpha: isDark ? 0.45 : 0.7),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 6,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: BorderSide(
                                          color: colorScheme.outlineVariant
                                              .withValues(alpha: 0.45),
                                        ),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: BorderSide(
                                          color: colorScheme.outlineVariant
                                              .withValues(alpha: 0.45),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (_isSelectionMode && allItems.isNotEmpty)
                              _buildBatchActionBar(context, visibleItems),
                            Expanded(
                              child: allItems.isEmpty
                                  ? _buildEmptyState(context)
                                  : visibleGroups.isEmpty
                                      ? _buildNoSearchMatches(context)
                                      : _buildGroupedList(
                                          context,
                                          visibleGroups,
                                        ),
                            ),
                            if (allItems.isNotEmpty && !_isSelectionMode)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  4,
                                  12,
                                  8,
                                ),
                                child: Text(
                                  '点击插入画布中心，或直接拖拽到画布任意位置',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                    fontSize: 10.5,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                          ],
                        );
                      },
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

  Widget _buildHeader(BuildContext context, {required int totalCount}) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.widgets_rounded,
            size: 16,
            color: colorScheme.primary,
          ),
          const SizedBox(width: 6),
          Text(
            '素材库',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '$totalCount',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.w600,
                fontSize: 11,
              ),
            ),
          ),
          const Spacer(),
          _HeaderIconButton(
            icon: Icons.file_upload_outlined,
            tooltip: '导入素材库',
            onPressed: widget.onImportLibrary,
          ),
          _HeaderIconButton(
            icon: Icons.file_download_outlined,
            tooltip: '导出全部素材',
            onPressed: totalCount > 0 ? widget.onExportLibrary : null,
          ),
          _HeaderIconButton(
            icon: _isSelectionMode
                ? Icons.checklist_rtl_rounded
                : Icons.checklist_rounded,
            tooltip: _isSelectionMode ? '退出批量管理' : '批量管理',
            isActive: _isSelectionMode,
            onPressed: totalCount > 0 ? _toggleSelectionMode : null,
          ),
          if (totalCount > 0)
            _HeaderIconButton(
              icon: Icons.delete_sweep_outlined,
              tooltip: '清空素材库',
              onPressed: () => unawaited(_clearAllItems()),
            ),
          _HeaderIconButton(
            icon: Icons.close_rounded,
            tooltip: '关闭素材库',
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }

  Widget _buildBatchActionBar(
    BuildContext context,
    List<LibraryItem> visibleItems,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final visibleIds = visibleItems.map((item) => item.id).toSet();
    final allSelected = visibleIds.isNotEmpty &&
        visibleIds.every((id) => _selectedIds.contains(id));

    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          TextButton(
            onPressed: visibleItems.isEmpty
                ? null
                : () => _toggleSelectAll(visibleItems),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: const Size(0, 28),
            ),
            child: Text(
              allSelected ? '取消全选' : '全选',
              style: theme.textTheme.labelSmall,
            ),
          ),
          Text(
            '已选 ${_selectedIds.length}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSecondaryContainer,
            ),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.file_download_outlined, size: 16),
            tooltip: '导出选中素材',
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              minimumSize: const Size(28, 28),
              fixedSize: const Size(28, 28),
              padding: EdgeInsets.zero,
            ),
            onPressed: _selectedIds.isEmpty
                ? null
                : () => unawaited(
                      widget.onExportSelectedItems(
                        Set<String>.of(_selectedIds),
                      ),
                    ),
          ),
          IconButton(
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 16,
              color: _selectedIds.isEmpty ? null : colorScheme.error,
            ),
            tooltip: '删除选中素材',
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              minimumSize: const Size(28, 28),
              fixedSize: const Size(28, 28),
              padding: EdgeInsets.zero,
            ),
            onPressed: _selectedIds.isEmpty
                ? null
                : () => unawaited(_deleteSelectedItems()),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.widgets_outlined,
              size: 36,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
            ),
            const SizedBox(height: 10),
            Text(
              '素材库为空',
              style: theme.textTheme.titleSmall?.copyWith(
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '选中画布图形后可保存为素材，或导入 .excalidrawlib 素材包',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: widget.onImportLibrary,
              icon: const Icon(Icons.file_upload_outlined, size: 16),
              label: const Text('导入素材库'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoSearchMatches(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.search_off_rounded,
              size: 30,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 8),
            Text(
              '没有匹配的素材',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGroupedList(
    BuildContext context,
    List<WhiteboardLibraryGroup> groups,
  ) {
    final isSearching = _searchQuery.trim().isNotEmpty;
    final slivers = <Widget>[];

    for (var i = 0; i < groups.length; i++) {
      final group = groups[i];
      final isCollapsed = !isSearching && _collapsedGroups.contains(group.name);

      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(10, i == 0 ? 4 : 10, 10, 4),
            child: _buildGroupHeader(
              context,
              group: group,
              isCollapsed: isCollapsed,
            ),
          ),
        ),
      );

      if (!isCollapsed) {
        slivers.add(
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              10,
              2,
              10,
              i == groups.length - 1 ? 8 : 2,
            ),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 0.94,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) => _buildGridItem(context, group.items[index]),
                childCount: group.items.length,
              ),
            ),
          ),
        );
      }
    }

    return CustomScrollView(slivers: slivers);
  }

  Widget _buildGroupHeader(
    BuildContext context, {
    required WhiteboardLibraryGroup group,
    required bool isCollapsed,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final groupIds = group.items.map((item) => item.id).toSet();
    final allSelected =
        groupIds.isNotEmpty && groupIds.every((id) => _selectedIds.contains(id));

    return Material(
      color: colorScheme.surfaceContainerHighest.withValues(
        alpha: isDark ? 0.34 : 0.55,
      ),
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _toggleGroupCollapsed(group.name),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 4, 4),
          child: Row(
            children: <Widget>[
              Icon(
                isCollapsed
                    ? Icons.chevron_right_rounded
                    : Icons.expand_more_rounded,
                size: 16,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '${group.items.length} 项',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 10.5,
                ),
              ),
              const SizedBox(width: 2),
              if (_isSelectionMode)
                TextButton(
                  onPressed: () => _toggleSelectGroup(group),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 24),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    allSelected ? '取消' : '选此组',
                    style: theme.textTheme.labelSmall?.copyWith(fontSize: 10.5),
                  ),
                )
              else
                PopupMenuButton<_LibraryGroupAction>(
                  tooltip: '分组操作',
                  padding: EdgeInsets.zero,
                  menuPadding: kSlateMenuPadding,
                  iconSize: 15,
                  constraints: kSlateMenuConstraints,
                  style: IconButton.styleFrom(
                    fixedSize: const Size(22, 22),
                    minimumSize: const Size(22, 22),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: colorScheme.onSurfaceVariant,
                  ),
                  icon: const Icon(Icons.more_horiz_rounded, size: 14),
                  onSelected: (action) =>
                      unawaited(_handleGroupAction(group, action)),
                  itemBuilder: (context) =>
                      <PopupMenuEntry<_LibraryGroupAction>>[
                    slatePopupMenuItem<_LibraryGroupAction>(
                      value: _LibraryGroupAction.rename,
                      icon: Icons.edit_outlined,
                      label: '重命名分组',
                    ),
                    slatePopupMenuItem<_LibraryGroupAction>(
                      value: _LibraryGroupAction.exportGroup,
                      icon: Icons.file_download_outlined,
                      label: '导出此分组',
                    ),
                    kSlateMenuDivider,
                    slatePopupMenuItem<_LibraryGroupAction>(
                      value: _LibraryGroupAction.deleteGroup,
                      icon: Icons.delete_outline_rounded,
                      label: '删除此分组',
                      foregroundColor: colorScheme.error,
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGridItem(BuildContext context, LibraryItem item) {
    final isSelected = _selectedIds.contains(item.id);
    final card = _LibraryItemCard(
      key: ValueKey<String>('library_item_${item.id}'),
      item: item,
      isSelectionMode: _isSelectionMode,
      isSelected: isSelected,
      onTap: () {
        if (_isSelectionMode) {
          _toggleItemSelected(item.id);
        } else {
          widget.onPlaceItem(item);
        }
      },
      onAction: (action) => unawaited(_handleCardAction(item, action)),
    );

    if (_isSelectionMode) {
      return card;
    }

    final colorScheme = Theme.of(context).colorScheme;
    return Draggable<LibraryItem>(
      data: item,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(14),
        color: colorScheme.surfaceContainerHigh,
        child: SizedBox(
          width: 112,
          height: 92,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: <Widget>[
                Expanded(
                  child: _LibraryItemThumbnail(item: item),
                ),
                const SizedBox(height: 4),
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ),
      ),
      childWhenDragging: Opacity(
        opacity: 0.38,
        child: card,
      ),
      child: card,
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.isActive = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 350),
      child: IconButton(
        icon: Icon(icon, size: 17),
        onPressed: onPressed,
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: const Size(28, 28),
          fixedSize: const Size(28, 28),
          padding: EdgeInsets.zero,
          backgroundColor: isActive ? colorScheme.primaryContainer : null,
          foregroundColor: isActive ? colorScheme.onPrimaryContainer : null,
        ),
      ),
    );
  }
}

class _LibraryItemCard extends StatefulWidget {
  const _LibraryItemCard({
    super.key,
    required this.item,
    required this.isSelectionMode,
    required this.isSelected,
    required this.onTap,
    required this.onAction,
  });

  final LibraryItem item;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback onTap;
  final ValueChanged<_LibraryCardAction> onAction;

  @override
  State<_LibraryItemCard> createState() => _LibraryItemCardState();
}

class _LibraryItemCardState extends State<_LibraryItemCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.slateTokens;
    final isDark = theme.brightness == Brightness.dark;

    final borderColor = widget.isSelected
        ? colorScheme.primary
        : _hovered
            ? colorScheme.primary.withValues(alpha: 0.5)
            : colorScheme.outlineVariant.withValues(alpha: isDark ? 0.45 : 0.7);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Tooltip(
        message: '${widget.item.name}（${widget.item.elements.length} 个元素）',
        waitDuration: const Duration(milliseconds: 500),
        child: Material(
          color: tokens.canvasBackground.withValues(alpha: isDark ? 0.92 : 0.96),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: borderColor,
              width: widget.isSelected ? 1.8 : 1.0,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            child: Stack(
              children: <Widget>[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                        child: _LibraryItemThumbnail(item: widget.item),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHighest.withValues(
                          alpha: isDark ? 0.35 : 0.55,
                        ),
                      ),
                      child: Text(
                        widget.item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                if (widget.isSelectionMode)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: widget.isSelected
                            ? colorScheme.primary
                            : colorScheme.surface.withValues(alpha: 0.9),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: widget.isSelected
                              ? colorScheme.primary
                              : colorScheme.outline,
                          width: 1.5,
                        ),
                      ),
                      child: widget.isSelected
                          ? Icon(
                              Icons.check_rounded,
                              size: 13,
                              color: colorScheme.onPrimary,
                            )
                          : null,
                    ),
                  ),
                if (!widget.isSelectionMode)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: AnimatedOpacity(
                      opacity: _hovered ? 1.0 : 0.72,
                      duration: const Duration(milliseconds: 120),
                      child: PopupMenuButton<_LibraryCardAction>(
                        tooltip: '素材操作',
                        padding: EdgeInsets.zero,
                        menuPadding: kSlateMenuPadding,
                        iconSize: 16,
                        constraints: kSlateMenuConstraints,
                        style: IconButton.styleFrom(
                          fixedSize: const Size(24, 24),
                          minimumSize: const Size(24, 24),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          backgroundColor: colorScheme.surfaceContainer
                              .withValues(alpha: 0.88),
                          foregroundColor: colorScheme.onSurfaceVariant,
                        ),
                        icon: const Icon(Icons.more_horiz_rounded, size: 15),
                        onSelected: widget.onAction,
                        itemBuilder: (context) =>
                            <PopupMenuEntry<_LibraryCardAction>>[
                          slatePopupMenuItem<_LibraryCardAction>(
                            value: _LibraryCardAction.insert,
                            icon: Icons.add_circle_outline_rounded,
                            label: '插入到画布',
                          ),
                          slatePopupMenuItem<_LibraryCardAction>(
                            value: _LibraryCardAction.rename,
                            icon: Icons.edit_outlined,
                            label: '重命名',
                          ),
                          slatePopupMenuItem<_LibraryCardAction>(
                            value: _LibraryCardAction.duplicate,
                            icon: Icons.copy_rounded,
                            label: '复制副本',
                          ),
                          slatePopupMenuItem<_LibraryCardAction>(
                            value: _LibraryCardAction.exportSingle,
                            icon: Icons.file_download_outlined,
                            label: '导出此素材',
                          ),
                          kSlateMenuDivider,
                          slatePopupMenuItem<_LibraryCardAction>(
                            value: _LibraryCardAction.delete,
                            icon: Icons.delete_outline_rounded,
                            label: '删除',
                            foregroundColor: colorScheme.error,
                          ),
                        ],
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
}

/// Renders a live vector thumbnail of a [LibraryItem] using `markdraw`'s
/// [StaticCanvasPainter] and [RoughCanvasAdapter].
class _LibraryItemThumbnail extends StatelessWidget {
  const _LibraryItemThumbnail({required this.item});

  final LibraryItem item;

  static final RoughCanvasAdapter _sharedAdapter = RoughCanvasAdapter()
    ..cache = RoughPathCache();

  @override
  Widget build(BuildContext context) {
    if (item.elements.isEmpty) {
      return Center(
        child: Icon(
          Icons.category_outlined,
          size: 24,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
    }

    var scene = Scene();
    for (final element in item.elements) {
      scene = scene.addElement(element);
    }
    final bounds = ExportBounds.compute(scene);
    if (bounds == null) {
      return Center(
        child: Icon(
          Icons.category_outlined,
          size: 24,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        if (width <= 0 || height <= 0) {
          return const SizedBox.shrink();
        }

        const padding = 6.0;
        final availW = math.max(1.0, width - padding * 2);
        final availH = math.max(1.0, height - padding * 2);
        final contentW = math.max(1.0, bounds.size.width);
        final contentH = math.max(1.0, bounds.size.height);
        final zoom = math.min(availW / contentW, availH / contentH).clamp(
              0.04,
              2.5,
            );
        final offsetX = bounds.left - (width / zoom - contentW) / 2;
        final offsetY = bounds.top - (height / zoom - contentH) / 2;

        return ClipRect(
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size(width, height),
              painter: StaticCanvasPainter(
                scene: scene,
                adapter: _sharedAdapter,
                viewport: ViewportState(
                  offset: Offset(offsetX, offsetY),
                  zoom: zoom,
                ),
                isDarkBackground: isDark,
              ),
            ),
          ),
        );
      },
    );
  }
}
