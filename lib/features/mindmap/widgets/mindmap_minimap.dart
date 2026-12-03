import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mind_map_flutter/mind_map_flutter.dart';

import '../../../core/widgets/canvas_minimap.dart';

/// Minimap widget bound to [MindMapController] for the mind map canvas.
///
/// Memoizes [LayoutEngine] results so panning and zooming stay 60fps without
/// re-running tree layout on every viewport tick.
class MindMapMinimap extends StatefulWidget {
  const MindMapMinimap({
    super.key,
    required this.controller,
    required this.viewportSize,
  });

  final MindMapController controller;
  final Size viewportSize;

  @override
  State<MindMapMinimap> createState() => _MindMapMinimapState();
}

class _MindMapMinimapState extends State<MindMapMinimap> {
  final LayoutEngine _layoutEngine = LayoutEngine();

  NodeData? _cachedRootRef;
  MindMapTheme? _cachedThemeRef;
  LayoutDirection? _cachedDirection;
  bool? _cachedFocusMode;
  String? _cachedFocusedNodeId;

  NodeData? _cachedLayoutRoot;
  Map<String, NodeLayout> _cachedLayouts = const <String, NodeLayout>{};
  Rect? _cachedContentBounds;

  void _ensureLayout(MindMapController controller) {
    final data = controller.getData();
    final isFocusMode = controller.isFocusMode;
    final focusedNodeId = controller.focusedNodeId;

    if (identical(_cachedRootRef, data.nodeData) &&
        identical(_cachedThemeRef, data.theme) &&
        _cachedDirection == data.direction &&
        _cachedFocusMode == isFocusMode &&
        _cachedFocusedNodeId == focusedNodeId) {
      return;
    }

    NodeData layoutRoot = data.nodeData;
    if (isFocusMode && focusedNodeId != null) {
      final focused = _findNode(data.nodeData, focusedNodeId);
      if (focused != null) {
        layoutRoot = focused;
      }
    }

    final layouts = _layoutEngine.calculateLayout(
      layoutRoot,
      data.theme,
      data.direction,
    );

    Rect? bounds;
    for (final layout in layouts.values) {
      final rect = layout.bounds;
      bounds = bounds == null ? rect : bounds.expandToInclude(rect);
    }

    _cachedRootRef = data.nodeData;
    _cachedThemeRef = data.theme;
    _cachedDirection = data.direction;
    _cachedFocusMode = isFocusMode;
    _cachedFocusedNodeId = focusedNodeId;
    _cachedLayoutRoot = layoutRoot;
    _cachedLayouts = layouts;
    _cachedContentBounds = bounds;
  }

  static NodeData? _findNode(NodeData node, String id) {
    if (node.id == id) return node;
    for (final child in node.children) {
      final found = _findNode(child, id);
      if (found != null) return found;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        _ensureLayout(widget.controller);

        final data = widget.controller.getData();
        final zm = widget.controller.zoomPanManager;
        final effectiveSize =
            (widget.viewportSize.width > 0 && widget.viewportSize.height > 0)
                ? widget.viewportSize
                : const Size(800, 600);
        final scale = zm.scale > 0 ? zm.scale : 1.0;
        final viewportRect = Rect.fromLTWH(
          -zm.translation.dx / scale,
          -zm.translation.dy / scale,
          effectiveSize.width / scale,
          effectiveSize.height / scale,
        );
        final selectedIds = widget.controller.getSelectedNodeIds().toSet();
        final layoutRoot = _cachedLayoutRoot ?? data.nodeData;
        final layouts = _cachedLayouts;

        return CanvasMinimap(
          contentBounds: _cachedContentBounds,
          viewportRect: viewportRect,
          canvasBackground: data.theme.variables.bgColor,
          repaintToken: Object.hash(
            layoutRoot,
            data.theme,
            data.direction,
            selectedIds.length,
            selectedIds.isEmpty ? null : selectedIds.first,
          ),
          paintContent: (canvas, mapper) => _paintMindMap(
            canvas,
            mapper,
            root: layoutRoot,
            layouts: layouts,
            theme: data.theme,
            selectedIds: selectedIds,
            selectionColor: colorScheme.primary,
          ),
          onNavigateToWorldCenter: (worldCenter) {
            widget.controller.zoomPanManager
                .centerOn(worldCenter, effectiveSize);
          },
        );
      },
    );
  }

  static void _paintMindMap(
    Canvas canvas,
    CanvasMinimapMapper mapper, {
    required NodeData root,
    required Map<String, NodeLayout> layouts,
    required MindMapTheme theme,
    required Set<String> selectedIds,
    required Color selectionColor,
  }) {
    final branchStrokeWidth = math.max(1.0 / mapper.scale, 1.5);
    final palette = theme.palette;
    final defaultBranchColor = theme.variables.mainColor;

    // 1. Paint connector lines first so node pills sit crisply on top.
    void paintBranches(NodeData node, int depth, Color? branchColor) {
      if (!node.expanded) return;
      final parentLayout = layouts[node.id];
      if (parentLayout == null) return;
      final parentCenter = parentLayout.bounds.center;

      for (int i = 0; i < node.children.length; i++) {
        final child = node.children[i];
        final childLayout = layouts[child.id];
        if (childLayout == null) continue;

        final resolvedColor = depth == 0
            ? (child.branchColor ??
                (palette.isNotEmpty
                    ? palette[i % palette.length]
                    : defaultBranchColor))
            : (branchColor ?? defaultBranchColor);

        final childCenter = childLayout.bounds.center;
        final midX = (parentCenter.dx + childCenter.dx) / 2;
        final path = Path()
          ..moveTo(parentCenter.dx, parentCenter.dy)
          ..cubicTo(
            midX,
            parentCenter.dy,
            midX,
            childCenter.dy,
            childCenter.dx,
            childCenter.dy,
          );
        canvas.drawPath(
          path,
          Paint()
            ..color = resolvedColor.withValues(alpha: 0.72)
            ..style = PaintingStyle.stroke
            ..strokeWidth = branchStrokeWidth
            ..strokeCap = StrokeCap.round,
        );

        paintBranches(child, depth + 1, resolvedColor);
      }
    }

    paintBranches(root, 0, null);

    // 2. Paint simplified rounded node pills.
    final minNodeW = 4.0 / mapper.scale;
    final minNodeH = 3.0 / mapper.scale;
    final selectionStroke = 1.5 / mapper.scale;

    void paintNodes(NodeData node, int depth, Color? branchColor) {
      final layout = layouts[node.id];
      if (layout != null) {
        final raw = layout.bounds;
        final rect = Rect.fromCenter(
          center: raw.center,
          width: math.max(raw.width, minNodeW),
          height: math.max(raw.height, minNodeH),
        );
        final radius = Radius.circular(
          depth == 0 ? math.max(4.0 / mapper.scale, 6.0) : 3.0 / mapper.scale,
        );
        final rrect = RRect.fromRectAndRadius(rect, radius);

        final Color fillColor;
        if (node.style?.background != null) {
          fillColor = node.style!.background!;
        } else if (depth == 0) {
          fillColor = theme.variables.rootBgColor;
        } else if (depth == 1) {
          fillColor = (branchColor ?? theme.variables.mainBgColor)
              .withValues(alpha: 0.88);
        } else {
          fillColor = (branchColor ?? theme.variables.color)
              .withValues(alpha: 0.55);
        }

        canvas.drawRRect(rrect, Paint()..color = fillColor);

        if (selectedIds.contains(node.id)) {
          canvas.drawRRect(
            rrect,
            Paint()
              ..color = selectionColor
              ..style = PaintingStyle.stroke
              ..strokeWidth = selectionStroke,
          );
        }
      }

      if (!node.expanded) return;
      for (int i = 0; i < node.children.length; i++) {
        final child = node.children[i];
        final resolvedColor = depth == 0
            ? (child.branchColor ??
                (palette.isNotEmpty
                    ? palette[i % palette.length]
                    : defaultBranchColor))
            : branchColor;
        paintNodes(child, depth + 1, resolvedColor);
      }
    }

    paintNodes(root, 0, null);
  }
}
