import 'dart:math' as math;

import 'package:markdraw/markdraw.dart' hide TextAlign;
import 'package:material_ui/material_ui.dart' hide Element, SelectionOverlay;

import '../../../core/utils/platform_utils.dart';
import '../../../core/widgets/canvas_floating_bar.dart';
import '../../../core/widgets/canvas_laser_overlay.dart';
import 'whiteboard_group_icons.dart';

/// M3E bottom-center drawing toolbar for the whiteboard canvas.
/// Contains only drawing & canvas-interaction tools; history and view controls
/// live in separate corner pills ([CanvasHistoryBar], [WhiteboardViewToolbar]).
class WhiteboardFloatingToolbar extends StatelessWidget {
  const WhiteboardFloatingToolbar({
    super.key,
    required this.activeTool,
    required this.onSelectTool,
    this.onInsertImage,
  });

  final ToolType activeTool;
  final ValueChanged<ToolType> onSelectTool;
  final VoidCallback? onInsertImage;

  static ({
    IconData? icon,
    Widget? iconWidget,
    String tooltip,
    double rotation,
    double size,
  })? _describeTool(ToolType tool) {
    return switch (tool.name) {
      'select' => (
          icon: Icons.near_me_outlined,
          iconWidget: null,
          tooltip: '选择 (V)',
          rotation: 0,
          size: 19,
        ),
      'hand' => (
          icon: Icons.pan_tool_outlined,
          iconWidget: null,
          tooltip: '平移 (H / 长按空格)',
          rotation: 0,
          size: 19,
        ),
      'rectangle' => (
          icon: Icons.crop_square_rounded,
          iconWidget: null,
          tooltip: '矩形 (R)',
          rotation: 0,
          size: 19,
        ),
      'ellipse' => (
          icon: Icons.circle_outlined,
          iconWidget: null,
          tooltip: '椭圆 (E)',
          rotation: 0,
          size: 19,
        ),
      'diamond' => (
          // Geometric rhombus: 45-degree rotated rounded square matching rectangle stroke weight
          icon: Icons.crop_square_rounded,
          iconWidget: null,
          tooltip: '菱形 (D)',
          rotation: math.pi / 4,
          size: 17,
        ),
      'line' => (
          icon: Icons.horizontal_rule_rounded,
          iconWidget: null,
          tooltip: '直线 (L)',
          rotation: 0,
          size: 19,
        ),
      'arrow' => (
          icon: Icons.north_east_rounded,
          iconWidget: null,
          tooltip: '箭头 (A)',
          rotation: 0,
          size: 19,
        ),
      'freedraw' || 'pencil' => (
          icon: null,
          iconWidget: const _WhiteboardPencilToolIcon(),
          tooltip: '画笔 (P)',
          rotation: 0,
          size: 19,
        ),
      'text' => (
          icon: null,
          iconWidget: const _WhiteboardTextToolIcon(),
          tooltip: '文本 (T)',
          rotation: 0,
          size: 19,
        ),
      'frame' => (
          icon: Icons.crop_free_rounded,
          iconWidget: null,
          tooltip: '画框 (F)',
          rotation: 0,
          size: 19,
        ),
      'eraser' => (
          icon: null,
          iconWidget: const _WhiteboardEraserToolIcon(),
          tooltip: '橡皮擦',
          rotation: 0,
          size: 19,
        ),
      'laser' => (
          icon: null,
          iconWidget: const LaserToolIcon(),
          tooltip: '激光笔 (K)',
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
      if (tool == ToolType.eraser && onInsertImage != null) {
        toolButtons.add(
          CanvasToolIconButton(
            key: const ValueKey<String>('wb_tool_insert_image'),
            icon: Icons.add_photo_alternate_outlined,
            tooltip: '插入图片 (9)',
            iconSize: 19,
            onPressed: onInsertImage,
          ),
        );
      }
      final meta = _describeTool(tool);
      if (meta == null) continue;
      toolButtons.add(
        CanvasToolIconButton(
          icon: meta.icon,
          iconWidget: meta.iconWidget,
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
/// (Group / Ungroup + Zoom out / Zoom % reset / Zoom in / Fit / Minimap / Library).
class WhiteboardViewToolbar extends StatelessWidget {
  const WhiteboardViewToolbar({
    super.key,
    required this.zoom,
    required this.onZoomOut,
    required this.onZoomIn,
    required this.onResetZoom,
    required this.onZoomToFit,
    this.isMinimapVisible = false,
    this.onToggleMinimap,
    this.isLibraryVisible = false,
    this.onToggleLibrary,
    this.libraryItemCount = 0,
    this.onGroup,
    this.onUngroup,
  });

  final double zoom;
  final VoidCallback? onZoomOut;
  final VoidCallback? onZoomIn;
  final VoidCallback onResetZoom;
  final VoidCallback onZoomToFit;
  final bool isMinimapVisible;
  final VoidCallback? onToggleMinimap;
  final bool isLibraryVisible;
  final VoidCallback? onToggleLibrary;
  final int libraryItemCount;
  final VoidCallback? onGroup;
  final VoidCallback? onUngroup;

  @override
  Widget build(BuildContext context) {
    final mod = PlatformUtils.primaryModifierLabel;

    return CanvasFloatingBar(
      children: <Widget>[
        CanvasToolIconButton(
          iconWidget: const WhiteboardGroupIcon(),
          tooltip: '编组 ($mod+G)',
          onPressed: onGroup,
        ),
        CanvasToolIconButton(
          iconWidget: const WhiteboardUngroupIcon(),
          tooltip: '取消编组 ($mod+⇧+G)',
          onPressed: onUngroup,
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
          icon: Icons.fit_screen_rounded,
          tooltip: '适应画布',
          onPressed: onZoomToFit,
        ),
        if (onToggleMinimap != null)
          CanvasToolIconButton(
            icon: isMinimapVisible ? Icons.map_rounded : Icons.map_outlined,
            tooltip: isMinimapVisible ? '隐藏小地图' : '小地图',
            isActive: isMinimapVisible,
            onPressed: onToggleMinimap,
          ),
        if (onToggleLibrary != null)
          CanvasToolIconButton(
            icon: isLibraryVisible
                ? Icons.widgets_rounded
                : Icons.widgets_outlined,
            tooltip: isLibraryVisible
                ? '隐藏素材库'
                : (libraryItemCount > 0 ? '素材库 ($libraryItemCount)' : '素材库'),
            isActive: isLibraryVisible,
            onPressed: onToggleLibrary,
          ),
      ],
    );
  }
}

/// Custom vector icon for the whiteboard "Text (T)" tool:
/// a crisp single T with subtle rounded serifs matching Figma/Miro conventions.
class _WhiteboardTextToolIcon extends StatelessWidget {
  const _WhiteboardTextToolIcon();

  @override
  Widget build(BuildContext context) {
    return _WhiteboardToolVectorIcon(
      painterBuilder: (color) => _WhiteboardTextToolIconPainter(color: color),
    );
  }
}

/// Custom outlined vector icon for the whiteboard "Pencil (P)" tool.
class _WhiteboardPencilToolIcon extends StatelessWidget {
  const _WhiteboardPencilToolIcon();

  @override
  Widget build(BuildContext context) {
    return _WhiteboardToolVectorIcon(
      painterBuilder: (color) => _WhiteboardPencilToolIconPainter(color: color),
    );
  }
}

/// Custom outlined vector icon for the whiteboard "Eraser" tool.
class _WhiteboardEraserToolIcon extends StatelessWidget {
  const _WhiteboardEraserToolIcon();

  @override
  Widget build(BuildContext context) {
    return _WhiteboardToolVectorIcon(
      painterBuilder: (color) => _WhiteboardEraserToolIconPainter(color: color),
    );
  }
}

class _WhiteboardToolVectorIcon extends StatelessWidget {
  const _WhiteboardToolVectorIcon({required this.painterBuilder});

  final CustomPainter Function(Color color) painterBuilder;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final size = iconTheme.size ?? 19.0;
    final color = iconTheme.color ?? Theme.of(context).colorScheme.onSurface;

    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: painterBuilder(color)),
    );
  }
}

class _WhiteboardTextToolIconPainter extends CustomPainter {
  const _WhiteboardTextToolIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 24.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final r = Radius.circular(1.0 * s);
    final path = Path()
      ..moveTo(5.0 * s, 7.0 * s)
      ..lineTo(5.0 * s, 5.5 * s)
      ..arcToPoint(Offset(6.0 * s, 4.5 * s), radius: r)
      ..lineTo(18.0 * s, 4.5 * s)
      ..arcToPoint(Offset(19.0 * s, 5.5 * s), radius: r)
      ..lineTo(19.0 * s, 7.0 * s)
      ..moveTo(12.0 * s, 4.5 * s)
      ..lineTo(12.0 * s, 19.5 * s)
      ..moveTo(9.0 * s, 19.5 * s)
      ..lineTo(15.0 * s, 19.5 * s);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _WhiteboardTextToolIconPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _WhiteboardPencilToolIconPainter extends CustomPainter {
  const _WhiteboardPencilToolIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 24.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.95 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final body = Path()
      ..moveTo(16.8 * s, 3.8 * s)
      ..arcToPoint(
        Offset(19.8 * s, 6.8 * s),
        radius: Radius.circular(2.12 * s),
      )
      ..lineTo(8.2 * s, 18.4 * s)
      ..lineTo(4.0 * s, 19.8 * s)
      ..lineTo(5.4 * s, 15.6 * s)
      ..close();
    canvas.drawPath(body, paint);

    canvas.drawLine(
      Offset(14.5 * s, 6.1 * s),
      Offset(17.5 * s, 9.1 * s),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _WhiteboardPencilToolIconPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _WhiteboardEraserToolIconPainter extends CustomPainter {
  const _WhiteboardEraserToolIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 24.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.95 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final r = Radius.circular(2.0 * s);
    final body = Path()
      ..moveTo(7.2 * s, 19.5 * s)
      ..lineTo(3.8 * s, 16.1 * s)
      ..arcToPoint(Offset(3.8 * s, 13.3 * s), radius: r)
      ..lineTo(12.4 * s, 4.7 * s)
      ..arcToPoint(Offset(15.2 * s, 4.7 * s), radius: r)
      ..lineTo(19.8 * s, 9.3 * s)
      ..arcToPoint(Offset(19.8 * s, 12.1 * s), radius: r)
      ..lineTo(12.4 * s, 19.5 * s)
      ..close();
    canvas.drawPath(body, paint);

    // Sleeve divider + baseline
    canvas.drawLine(
      Offset(10.2 * s, 6.9 * s),
      Offset(17.6 * s, 14.3 * s),
      paint,
    );
    canvas.drawLine(
      Offset(13.0 * s, 19.5 * s),
      Offset(20.5 * s, 19.5 * s),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _WhiteboardEraserToolIconPainter oldDelegate) =>
      oldDelegate.color != color;
}
