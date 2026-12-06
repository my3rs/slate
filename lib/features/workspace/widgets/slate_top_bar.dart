import 'package:material_ui/material_ui.dart';

import '../../../core/models/document_type.dart';
import '../../../core/models/tab_document.dart';
import '../../../core/theme/slate_motion.dart';
import '../../../core/theme/slate_tokens.dart';
import '../../../core/utils/platform_utils.dart';
import '../../../core/widgets/m3e_split_button.dart';
import '../../../core/widgets/slate_menu.dart';
import '../../../core/widgets/window_chrome.dart';
import '../workspace_controller.dart';

enum SlateExportAction {
  exportDocument,
  toggleLibrary,
  importLibrary,
  exportLibrary,
}

enum _TopBarMenuAction {
  saveAs,
  openFile,
  exportDocument,
  toggleLibrary,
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
    final activeTab = workspace.activeTab;
    final hasActiveTab = activeTab != null;
    final activeType = activeTab?.type;

    return SizedBox(
      height: kSlateTopBarHeight,
      child: Stack(
        children: <Widget>[
          const Positioned.fill(
            child: WindowDragArea(child: SizedBox.expand()),
          ),
          Padding(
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
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SingleChildScrollView(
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
                  ),
                ),
                const SizedBox(width: 10),

            // Unified Save + More M3E split button (no standalone overflow button)
            M3ESplitButton<_TopBarMenuAction>(
            icon: Icons.save_outlined,
            label: '保存',
            primaryTooltip: hasActiveTab
                ? '保存 (${PlatformUtils.shortcutHint('S')})'
                : '当前没有打开的画布',
            menuTooltip: '更多',
            emphasized: activeTab?.isDirty ?? false,
            onPrimaryPressed: hasActiveTab ? onSave : null,
            onSelected: (action) {
              switch (action) {
                case _TopBarMenuAction.saveAs:
                  onSaveAs();
                case _TopBarMenuAction.openFile:
                  onOpen();
                case _TopBarMenuAction.exportDocument:
                  onExportAction(SlateExportAction.exportDocument);
                case _TopBarMenuAction.toggleLibrary:
                  onExportAction(SlateExportAction.toggleLibrary);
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
              if (hasActiveTab)
                slatePopupMenuItem<_TopBarMenuAction>(
                  value: _TopBarMenuAction.saveAs,
                  icon: Icons.save_as_outlined,
                  label: '另存为',
                ),
              slatePopupMenuItem<_TopBarMenuAction>(
                value: _TopBarMenuAction.openFile,
                icon: Icons.folder_open_rounded,
                label: '打开文件',
              ),
              if (hasActiveTab)
                slatePopupMenuItem<_TopBarMenuAction>(
                  value: _TopBarMenuAction.exportDocument,
                  icon: Icons.file_download_outlined,
                  label: '导出...',
                ),
              if (activeType == DocumentType.whiteboard) ...<PopupMenuEntry<
                  _TopBarMenuAction>>[
                slatePopupMenuItem<_TopBarMenuAction>(
                  value: _TopBarMenuAction.toggleLibrary,
                  icon: workspace.isWhiteboardLibraryOpen
                      ? Icons.widgets_rounded
                      : Icons.widgets_outlined,
                  label: workspace.isWhiteboardLibraryOpen
                      ? '隐藏素材库'
                      : '管理素材库',
                ),
                slatePopupMenuItem<_TopBarMenuAction>(
                  value: _TopBarMenuAction.importLibrary,
                  icon: Icons.library_add_outlined,
                  label: '导入素材库',
                ),
                slatePopupMenuItem<_TopBarMenuAction>(
                  value: _TopBarMenuAction.exportLibrary,
                  icon: Icons.library_books_outlined,
                  label: '导出素材库',
                ),
              ],
              kSlateMenuDivider,
              if (hasActiveTab)
                slatePopupMenuItem<_TopBarMenuAction>(
                  value: _TopBarMenuAction.presentation,
                  icon: Icons.slideshow_rounded,
                  label: '演示模式',
                ),
              slatePopupMenuItem<_TopBarMenuAction>(
                value: _TopBarMenuAction.toggleTheme,
                icon: isDark
                    ? Icons.light_mode_rounded
                    : Icons.dark_mode_rounded,
                label: isDark ? '切换浅色模式' : '切换深色模式',
              ),
              slatePopupMenuItem<_TopBarMenuAction>(
                value: _TopBarMenuAction.shortcuts,
                icon: Icons.keyboard_outlined,
                label: '快捷键',
              ),
              slatePopupMenuItem<_TopBarMenuAction>(
                value: _TopBarMenuAction.settings,
                icon: Icons.settings_outlined,
                label: '设置',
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
        ],
      ),
    );
  }
}

class _M3ETabChip extends StatefulWidget {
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
  State<_M3ETabChip> createState() => _M3ETabChipState();
}

class _M3ETabChipState extends State<_M3ETabChip> {
  static const double _height = 34.0;
  static const double _pillRadius = _height / 2;
  static const double _hoverMorphRadius = 14.0;

  bool _isHovered = false;
  bool _isPressed = false;
  bool _isCloseHovered = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final duration = SlateMotion.resolveDuration(context);

    final radius = widget.isActive
        ? tokens.selectedMorphRadius
        : _isPressed
            ? tokens.selectedMorphRadius
            : _isHovered
                ? _hoverMorphRadius
                : _pillRadius;
    final borderRadius = BorderRadius.circular(radius);

    final baseBg = widget.isActive
        ? colorScheme.primaryContainer
        : colorScheme.surfaceContainer;
    final bgColor = widget.isActive
        ? (_isPressed
            ? Color.alphaBlend(
                colorScheme.primary.withValues(alpha: 0.12),
                baseBg,
              )
            : _isHovered
                ? Color.alphaBlend(
                    colorScheme.primary.withValues(alpha: 0.06),
                    baseBg,
                  )
                : baseBg)
        : (_isPressed
            ? Color.alphaBlend(
                colorScheme.primary.withValues(alpha: 0.14),
                baseBg,
              )
            : _isHovered
                ? Color.alphaBlend(
                    colorScheme.primary.withValues(alpha: 0.08),
                    baseBg,
                  )
                : baseBg);

    final fgColor = widget.isActive
        ? colorScheme.onPrimaryContainer
        : (_isHovered ? colorScheme.onSurface : colorScheme.onSurfaceVariant);

    final closeHoverBg = (widget.isActive
            ? colorScheme.onPrimaryContainer
            : colorScheme.onSurface)
        .withValues(alpha: 0.12);

    return Center(
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() {
          _isHovered = false;
          _isPressed = false;
          _isCloseHovered = false;
        }),
        child: AnimatedContainer(
          duration: duration,
          curve: SlateMotion.effectsCurve,
          height: _height,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: borderRadius,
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
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onTap,
              onHighlightChanged: (pressed) {
                if (_isPressed != pressed) {
                  setState(() => _isPressed = pressed);
                }
              },
              hoverColor: Colors.transparent,
              borderRadius: borderRadius,
              child: Padding(
                padding: const EdgeInsets.only(left: 11, right: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      widget.tab.type.icon,
                      size: 15,
                      color: fgColor,
                    ),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: Text(
                        widget.tab.title,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: fgColor,
                              fontWeight: widget.isActive
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                      ),
                    ),
                    if (widget.tab.isDirty) ...<Widget>[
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
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onEnter: (_) => setState(() => _isCloseHovered = true),
                      onExit: (_) => setState(() => _isCloseHovered = false),
                      child: AnimatedContainer(
                        duration: duration,
                        curve: SlateMotion.effectsCurve,
                        decoration: BoxDecoration(
                          color: _isCloseHovered
                              ? closeHoverBg
                              : Colors.transparent,
                          shape: BoxShape.circle,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            onTap: widget.onClose,
                            customBorder: const CircleBorder(),
                            hoverColor: Colors.transparent,
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: Icon(
                                Icons.close_rounded,
                                size: 14,
                                color: _isCloseHovered
                                    ? (widget.isActive
                                        ? colorScheme.onPrimaryContainer
                                        : colorScheme.onSurface)
                                    : fgColor,
                              ),
                            ),
                          ),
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


