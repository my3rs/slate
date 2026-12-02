import 'package:material_ui/material_ui.dart';

import '../../../core/models/document_type.dart';
import '../../../core/models/tab_document.dart';
import '../../../core/theme/slate_motion.dart';
import '../../../core/theme/slate_tokens.dart';
import '../../../core/utils/platform_utils.dart';
import '../../../core/widgets/m3e_split_button.dart';
import '../../../core/widgets/window_chrome.dart';
import '../workspace_controller.dart';

enum SlateExportAction {
  exportDocument,
  importLibrary,
  exportLibrary,
}

enum _TopBarMenuAction {
  saveAs,
  openFile,
  exportDocument,
  importLibrary,
  exportLibrary,
  presentation,
  toggleTheme,
  shortcuts,
  settings,
}

/// Clean M3E frameless top bar for the right workspace column:
/// Leading: animated clearance for macOS traffic lights + fixed sidebar toggle
/// Center: scrollable shape-morphing tabs with draggable empty window chrome
/// Trailing: unified Save + More split button (+ Windows caption controls on Windows)
class SlateTopBar extends StatelessWidget {
  const SlateTopBar({
    super.key,
    required this.workspace,
    required this.onOpen,
    required this.onSave,
    required this.onSaveAs,
    required this.onRequestCloseTab,
    required this.onExportAction,
    required this.onShowShortcutsHelp,
    required this.onOpenSettings,
    this.leadingInset = 12.0,
    this.showWindowsCaptionButtons = false,
    this.isWindowMaximized = false,
  });

  final WorkspaceController workspace;
  final VoidCallback onOpen;
  final VoidCallback onSave;
  final VoidCallback onSaveAs;
  final ValueChanged<int> onRequestCloseTab;
  final ValueChanged<SlateExportAction> onExportAction;
  final VoidCallback onShowShortcutsHelp;
  final VoidCallback onOpenSettings;
  final double leadingInset;
  final bool showWindowsCaptionButtons;
  final bool isWindowMaximized;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeType = workspace.activeTab?.type ?? DocumentType.whiteboard;

    return WindowDragArea(
      child: Container(
        height: kSlateTopBarHeight,
        color: Colors.transparent,
        padding: EdgeInsets.only(
          right: showWindowsCaptionButtons ? 0 : 12,
        ),
        child: Row(
          children: <Widget>[
            // Reserve space for native macOS traffic lights & fixed sidebar toggle
            AnimatedContainer(
              width: leadingInset,
              duration: SlateMotion.resolveDuration(
                context,
                duration: SlateMotion.panelDuration,
              ),
              curve: SlateMotion.spatialDefaultCurve,
            ),

            // Scrollable M3E shape-morphing tabs with draggable empty space
            Expanded(
              child: Stack(
                alignment: Alignment.centerLeft,
                children: <Widget>[
                  const Positioned.fill(
                    child: WindowDragArea(child: SizedBox.expand()),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        for (int index = 0;
                            index < workspace.tabs.length;
                            index++) ...<Widget>[
                          if (index > 0) const SizedBox(width: 6),
                          _M3ETabChip(
                            tab: workspace.tabs[index],
                            isActive: index == workspace.activeIndex,
                            onTap: () => workspace.selectTab(index),
                            onClose: () => onRequestCloseTab(index),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),

            // Unified Save + More M3E split button (no standalone overflow button)
            M3ESplitButton<_TopBarMenuAction>(
            icon: Icons.save_outlined,
            label: '保存',
            primaryTooltip: '保存 (${PlatformUtils.shortcutHint('S')})',
            menuTooltip: '更多',
            onPrimaryPressed: onSave,
            onSelected: (action) {
              switch (action) {
                case _TopBarMenuAction.saveAs:
                  onSaveAs();
                case _TopBarMenuAction.openFile:
                  onOpen();
                case _TopBarMenuAction.exportDocument:
                  onExportAction(SlateExportAction.exportDocument);
                case _TopBarMenuAction.importLibrary:
                  onExportAction(SlateExportAction.importLibrary);
                case _TopBarMenuAction.exportLibrary:
                  onExportAction(SlateExportAction.exportLibrary);
                case _TopBarMenuAction.presentation:
                  workspace.togglePresentationMode();
                case _TopBarMenuAction.toggleTheme:
                  workspace.toggleThemeMode(Theme.of(context).brightness);
                case _TopBarMenuAction.shortcuts:
                  onShowShortcutsHelp();
                case _TopBarMenuAction.settings:
                  onOpenSettings();
              }
            },
            itemBuilder: (context) => <PopupMenuEntry<_TopBarMenuAction>>[
              PopupMenuItem<_TopBarMenuAction>(
                value: _TopBarMenuAction.saveAs,
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.save_as_outlined, size: 18),
                    const SizedBox(width: 10),
                    Text('另存为 (${PlatformUtils.shortcutHint('⇧S')})'),
                  ],
                ),
              ),
              PopupMenuItem<_TopBarMenuAction>(
                value: _TopBarMenuAction.openFile,
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.folder_open_rounded, size: 18),
                    const SizedBox(width: 10),
                    Text('打开文件 (${PlatformUtils.shortcutHint('O')})'),
                  ],
                ),
              ),
              const PopupMenuItem<_TopBarMenuAction>(
                value: _TopBarMenuAction.exportDocument,
                child: Row(
                  children: <Widget>[
                    Icon(Icons.file_download_outlined, size: 18),
                    SizedBox(width: 10),
                    Text('导出...'),
                  ],
                ),
              ),
              if (activeType == DocumentType.whiteboard) ...<PopupMenuEntry<
                  _TopBarMenuAction>>[
                const PopupMenuItem<_TopBarMenuAction>(
                  value: _TopBarMenuAction.importLibrary,
                  child: Row(
                    children: <Widget>[
                      Icon(Icons.library_add_outlined, size: 18),
                      SizedBox(width: 10),
                      Text('导入素材库'),
                    ],
                  ),
                ),
                const PopupMenuItem<_TopBarMenuAction>(
                  value: _TopBarMenuAction.exportLibrary,
                  child: Row(
                    children: <Widget>[
                      Icon(Icons.library_books_outlined, size: 18),
                      SizedBox(width: 10),
                      Text('导出素材库'),
                    ],
                  ),
                ),
              ],
              const PopupMenuDivider(),
              const PopupMenuItem<_TopBarMenuAction>(
                value: _TopBarMenuAction.presentation,
                child: Row(
                  children: <Widget>[
                    Icon(Icons.slideshow_rounded, size: 18),
                    SizedBox(width: 10),
                    Text('演示模式'),
                  ],
                ),
              ),
              PopupMenuItem<_TopBarMenuAction>(
                value: _TopBarMenuAction.toggleTheme,
                child: Row(
                  children: <Widget>[
                    Icon(
                      isDark
                          ? Icons.light_mode_rounded
                          : Icons.dark_mode_rounded,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Text(isDark ? '切换浅色模式' : '切换深色模式'),
                  ],
                ),
              ),
              PopupMenuItem<_TopBarMenuAction>(
                value: _TopBarMenuAction.shortcuts,
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.keyboard_outlined, size: 18),
                    const SizedBox(width: 10),
                    Text('快捷键 (${PlatformUtils.shortcutHint('/')})'),
                  ],
                ),
              ),
              PopupMenuItem<_TopBarMenuAction>(
                value: _TopBarMenuAction.settings,
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.settings_outlined, size: 18),
                    const SizedBox(width: 10),
                    Text('设置 (${PlatformUtils.shortcutHint(',')})'),
                  ],
                ),
              ),
            ],
          ),
          if (showWindowsCaptionButtons) ...<Widget>[
            const SizedBox(width: 8),
            WindowsCaptionButtons(isMaximized: isWindowMaximized),
          ],
        ],
      ),
      ),
    );
  }
}

class _M3ETabChip extends StatelessWidget {
  const _M3ETabChip({
    required this.tab,
    required this.isActive,
    required this.onTap,
    required this.onClose,
  });

  final TabDocument tab;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = isActive ? tokens.selectedMorphRadius : tokens.pillRadius;

    return Center(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: AnimatedContainer(
            duration: SlateMotion.resolveDuration(context),
            curve: SlateMotion.effectsCurve,
            height: 34,
            padding: const EdgeInsets.only(left: 11, right: 6),
            decoration: BoxDecoration(
              color: isActive
                  ? colorScheme.primaryContainer
                  : colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(radius),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: colorScheme.shadow.withValues(
                    alpha: isDark ? 0.28 : 0.08,
                  ),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  tab.type.icon,
                  size: 15,
                  color: isActive
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: Text(
                    tab.title,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: isActive
                              ? colorScheme.onPrimaryContainer
                              : colorScheme.onSurfaceVariant,
                          fontWeight:
                              isActive ? FontWeight.w600 : FontWeight.w500,
                        ),
                  ),
                ),
                if (tab.isDirty) ...<Widget>[
                  const SizedBox(width: 6),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: colorScheme.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                InkWell(
                  onTap: onClose,
                  borderRadius: BorderRadius.circular(99),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: isActive
                          ? colorScheme.onPrimaryContainer
                          : colorScheme.onSurfaceVariant,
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


