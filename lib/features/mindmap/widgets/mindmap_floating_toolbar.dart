import 'package:material_ui/material_ui.dart';

import '../../../core/utils/platform_utils.dart';
import '../../../core/widgets/canvas_floating_bar.dart';
import '../../../core/widgets/canvas_laser_overlay.dart';

/// Active interactive mode banner for multi-step mind map actions.
enum MindMapInteractionMode {
  normal,
  creatingArrow,
  creatingSummary,
  laser,
}

/// M3E bottom-center creation toolbar for the mind map canvas.
/// Contains node structure & annotation/relation tools; history and view controls
/// live in separate corner pills ([CanvasHistoryBar], [MindMapViewToolbar]).
class MindMapFloatingToolbar extends StatelessWidget {
  const MindMapFloatingToolbar({
    super.key,
    required this.canDelete,
    required this.canInsertParent,
    required this.isReadOnly,
    required this.interactionMode,
    required this.onAddChild,
    required this.onAddSibling,
    required this.onAddParent,
    required this.onDeleteNode,
    required this.onPickIcon,
    required this.onEditStyle,
    required this.onEditLink,
    required this.onToggleSummaryMode,
    required this.onToggleArrowMode,
    required this.onToggleLaserMode,
  });

  final bool canDelete;
  final bool canInsertParent;
  final bool isReadOnly;
  final MindMapInteractionMode interactionMode;

  final VoidCallback onAddChild;
  final VoidCallback onAddSibling;
  final VoidCallback onAddParent;
  final VoidCallback onDeleteNode;
  final VoidCallback onPickIcon;
  final VoidCallback onEditStyle;
  final VoidCallback onEditLink;
  final VoidCallback onToggleSummaryMode;
  final VoidCallback onToggleArrowMode;
  final VoidCallback onToggleLaserMode;

  @override
  Widget build(BuildContext context) {
    return CanvasFloatingBar(
      scrollable: true,
      children: <Widget>[
        // Structure group
        CanvasToolIconButton(
          icon: Icons.subdirectory_arrow_right_rounded,
          tooltip: '子节点 (Tab)',
          onPressed: isReadOnly ? null : onAddChild,
        ),
        CanvasToolIconButton(
          icon: Icons.add_rounded,
          tooltip: '同级节点 (Enter)',
          onPressed: isReadOnly ? null : onAddSibling,
        ),
        CanvasToolIconButton(
          icon: Icons.call_merge_rounded,
          tooltip: '父节点',
          onPressed: (isReadOnly || !canInsertParent) ? null : onAddParent,
        ),
        CanvasToolIconButton(
          icon: Icons.delete_outline_rounded,
          tooltip: '删除 (Delete)',
          onPressed: (isReadOnly || !canDelete) ? null : onDeleteNode,
        ),
        const SizedBox(width: 10),

        // Annotation & relation group
        CanvasToolIconButton(
          icon: Icons.emoji_emotions_outlined,
          tooltip: '图标',
          onPressed: isReadOnly ? null : onPickIcon,
        ),
        CanvasToolIconButton(
          icon: Icons.palette_outlined,
          tooltip: '样式',
          onPressed: isReadOnly ? null : onEditStyle,
        ),
        CanvasToolIconButton(
          icon: Icons.link_rounded,
          tooltip: '链接',
          onPressed: isReadOnly ? null : onEditLink,
        ),
        CanvasToolIconButton(
          icon: Icons.data_object_rounded,
          tooltip: '概要',
          isActive: interactionMode == MindMapInteractionMode.creatingSummary,
          onPressed: isReadOnly ? null : onToggleSummaryMode,
        ),
        CanvasToolIconButton(
          icon: Icons.trending_flat_rounded,
          tooltip: '关联线',
          isActive: interactionMode == MindMapInteractionMode.creatingArrow,
          onPressed: isReadOnly ? null : onToggleArrowMode,
        ),
        const SizedBox(width: 10),
        CanvasToolIconButton(
          iconWidget: const LaserToolIcon(),
          tooltip: '激光笔 (${PlatformUtils.primaryModifierLabel}+L)',
          isActive: interactionMode == MindMapInteractionMode.laser,
          onPressed: onToggleLaserMode,
        ),
      ],
    );
  }
}

/// Bottom-right view & canvas-state control pill for the mind map canvas.
class MindMapViewToolbar extends StatelessWidget {
  const MindMapViewToolbar({
    super.key,
    required this.isFocusMode,
    required this.isReadOnly,
    required this.isStylePanelOpen,
    required this.zoom,
    required this.onToggleStylePanel,
    required this.onToggleFocusMode,
    required this.onToggleReadOnly,
    required this.onZoomOut,
    required this.onZoomIn,
    required this.onResetZoom,
    required this.onCenterView,
    required this.onFitToView,
    this.isMinimapVisible = false,
    this.onToggleMinimap,
  });

  final bool isFocusMode;
  final bool isReadOnly;
  final bool isStylePanelOpen;
  final double zoom;

  final VoidCallback onToggleStylePanel;
  final VoidCallback onToggleFocusMode;
  final VoidCallback onToggleReadOnly;
  final VoidCallback? onZoomOut;
  final VoidCallback? onZoomIn;
  final VoidCallback onResetZoom;
  final VoidCallback onCenterView;
  final VoidCallback onFitToView;
  final bool isMinimapVisible;
  final VoidCallback? onToggleMinimap;

  @override
  Widget build(BuildContext context) {
    return CanvasFloatingBar(
      children: <Widget>[
        CanvasToolIconButton(
          icon: Icons.tune_rounded,
          tooltip: '画布样式',
          isActive: isStylePanelOpen,
          onPressed: isReadOnly ? null : onToggleStylePanel,
        ),
        CanvasToolIconButton(
          icon: isFocusMode
              ? Icons.filter_center_focus_rounded
              : Icons.center_focus_weak_rounded,
          tooltip: isFocusMode ? '退出聚焦' : '聚焦分支',
          isActive: isFocusMode,
          onPressed: onToggleFocusMode,
        ),
        CanvasToolIconButton(
          icon: isReadOnly ? Icons.lock_rounded : Icons.lock_open_rounded,
          tooltip: isReadOnly ? '只读模式' : '锁定只读',
          isActive: isReadOnly,
          onPressed: onToggleReadOnly,
        ),
        const CanvasBarDivider(),
        CanvasZoomControls(
          zoom: zoom,
          onZoomOut: onZoomOut,
          onZoomIn: onZoomIn,
          onResetZoom: onResetZoom,
        ),
        const CanvasBarDivider(),
        CanvasToolIconButton(
          icon: Icons.my_location_rounded,
          tooltip: '居中',
          onPressed: onCenterView,
        ),
        CanvasToolIconButton(
          icon: Icons.fit_screen_rounded,
          tooltip: '适应画布',
          onPressed: onFitToView,
        ),
        if (onToggleMinimap != null)
          CanvasToolIconButton(
            icon: isMinimapVisible ? Icons.map_rounded : Icons.map_outlined,
            tooltip: isMinimapVisible ? '隐藏小地图' : '小地图',
            isActive: isMinimapVisible,
            onPressed: onToggleMinimap,
          ),
      ],
    );
  }
}
