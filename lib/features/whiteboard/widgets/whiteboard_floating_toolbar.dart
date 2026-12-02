import 'dart:math' as math;

import 'package:markdraw/markdraw.dart' hide TextAlign;
import 'package:material_ui/material_ui.dart' hide Element, SelectionOverlay;

import '../../../core/utils/platform_utils.dart';
import '../../../core/widgets/canvas_floating_bar.dart';

/// M3E bottom-center drawing toolbar for the whiteboard canvas.
/// Contains only drawing & canvas-interaction tools; history and view controls
/// live in separate corner pills ([CanvasHistoryBar], [WhiteboardViewToolbar]).
class WhiteboardFloatingToolbar extends StatelessWidget {
  const WhiteboardFloatingToolbar({
    super.key,
    required this.activeTool,
    required this.onSelectTool,
  });

  final ToolType activeTool;
  final ValueChanged<ToolType> onSelectTool;

  static ({IconData icon, String tooltip, double rotation, double size})?
      _describeTool(ToolType tool) {
    return switch (tool.name) {
      'select' => (
          icon: Icons.near_me_outlined,
          tooltip: '选择 (V)',
          rotation: 0,
          size: 19,
        ),
      'hand' => (
          icon: Icons.pan_tool_outlined,
          tooltip: '平移 (H / 长按空格)',
          rotation: 0,
          size: 19,
        ),
      'rectangle' => (
          icon: Icons.crop_square_rounded,
          tooltip: '矩形 (R)',
          rotation: 0,
          size: 19,
        ),
      'ellipse' => (
          icon: Icons.circle_outlined,
          tooltip: '椭圆 (E)',
          rotation: 0,
          size: 19,
        ),
      'diamond' => (
          // Geometric rhombus: 45-degree rotated rounded square matching rectangle stroke weight
          icon: Icons.crop_square_rounded,
          tooltip: '菱形 (D)',
          rotation: math.pi / 4,
          size: 17,
        ),
      'line' => (
          icon: Icons.horizontal_rule_rounded,
          tooltip: '直线 (L)',
          rotation: 0,
          size: 19,
        ),
      'arrow' => (
          icon: Icons.north_east_rounded,
          tooltip: '箭头 (A)',
          rotation: 0,
          size: 19,
        ),
      'freedraw' || 'pencil' => (
          icon: Icons.draw_rounded,
          tooltip: '画笔 (P)',
          rotation: 0,
          size: 19,
        ),
      'text' => (
          icon: Icons.text_fields_rounded,
          tooltip: '文本 (T)',
          rotation: 0,
          size: 19,
        ),
      'frame' => (
          icon: Icons.crop_free_rounded,
          tooltip: '画框 (F)',
          rotation: 0,
          size: 19,
        ),
      'eraser' => (
          icon: Icons.auto_fix_normal_outlined,
          tooltip: '橡皮擦',
          rotation: 0,
          size: 19,
        ),
      'laser' => (
          icon: Icons.flare_rounded,
          tooltip: '激光笔',
          rotation: 0,
          size: 19,
        ),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final toolButtons = <Widget>[];
    for (final tool in ToolType.values) {
      final meta = _describeTool(tool);
      if (meta == null) continue;
      toolButtons.add(
        CanvasToolIconButton(
          icon: meta.icon,
          tooltip: meta.tooltip,
          rotation: meta.rotation,
          iconSize: meta.size,
          isActive: tool == activeTool,
          onPressed: () => onSelectTool(tool),
        ),
      );
    }

    return CanvasFloatingBar(
      scrollable: true,
      children: toolButtons,
    );
  }
}

/// Bottom-right control pill for the whiteboard canvas
/// (Group / Ungroup + Reset zoom / Fit).
class WhiteboardViewToolbar extends StatelessWidget {
  const WhiteboardViewToolbar({
    super.key,
    required this.onResetZoom,
    required this.onZoomToFit,
    this.onGroup,
    this.onUngroup,
  });

  final VoidCallback onResetZoom;
  final VoidCallback onZoomToFit;
  final VoidCallback? onGroup;
  final VoidCallback? onUngroup;

  @override
  Widget build(BuildContext context) {
    final mod = PlatformUtils.primaryModifierLabel;
    final dividerColor =
        Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6);

    return CanvasFloatingBar(
      children: <Widget>[
        CanvasToolIconButton(
          icon: Icons.group_work_rounded,
          tooltip: '编组 ($mod+G)',
          onPressed: onGroup,
        ),
        CanvasToolIconButton(
          icon: Icons.group_work_outlined,
          tooltip: '取消编组 ($mod+⇧+G)',
          onPressed: onUngroup,
        ),
        Container(
          width: 1,
          height: 20,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          color: dividerColor,
        ),
        CanvasToolIconButton(
          icon: Icons.restart_alt_rounded,
          tooltip: '重置缩放 (100%)',
          onPressed: onResetZoom,
        ),
        CanvasToolIconButton(
          icon: Icons.fit_screen_rounded,
          tooltip: '适应画布',
          onPressed: onZoomToFit,
        ),
      ],
    );
  }
}
