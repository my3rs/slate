import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/slate_motion.dart';
import '../theme/slate_tokens.dart';

/// Callback used by [CanvasMinimap] to paint simplified canvas content in
/// world/canvas coordinates.
///
/// The [canvas] is already translated and scaled via [mapper] so callers can
/// draw directly in world coordinates; [mapper.scale] is provided for keeping
/// stroke widths legible at small scales.
typedef CanvasMinimapContentPainter = void Function(
  Canvas canvas,
  CanvasMinimapMapper mapper,
);

/// Pure coordinate transformer between world/canvas space and minimap widget
/// space, preserving aspect ratio and centering the combined content+viewport
/// bounds inside the minimap.
class CanvasMinimapMapper {
  CanvasMinimapMapper({
    required this.worldBounds,
    required this.mapSize,
    required this.scale,
    required this.offset,
  });

  factory CanvasMinimapMapper.fromBounds({
    required Rect? contentBounds,
    required Rect viewportRect,
    required Size mapSize,
    double padding = 10.0,
  }) {
    final safeViewport = _normalizeRect(
      viewportRect,
      fallback: const Rect.fromLTWH(0, 0, 800, 600),
    );

    final Rect baseBounds;
    if (contentBounds != null &&
        contentBounds.width.isFinite &&
        contentBounds.height.isFinite) {
      final combined = contentBounds.expandToInclude(safeViewport);
      final margin = math.max(
        40.0,
        math.max(combined.width, combined.height) * 0.08,
      );
      baseBounds = combined.inflate(margin);
    } else {
      final margin = math.max(
        80.0,
        math.max(safeViewport.width, safeViewport.height) * 0.25,
      );
      baseBounds = safeViewport.inflate(margin);
    }

    final drawableW = math.max(1.0, mapSize.width - padding * 2);
    final drawableH = math.max(1.0, mapSize.height - padding * 2);
    final worldW = math.max(1.0, baseBounds.width);
    final worldH = math.max(1.0, baseBounds.height);

    final scale = math.min(drawableW / worldW, drawableH / worldH);
    final offsetX =
        padding + (drawableW - worldW * scale) / 2 - baseBounds.left * scale;
    final offsetY =
        padding + (drawableH - worldH * scale) / 2 - baseBounds.top * scale;

    return CanvasMinimapMapper(
      worldBounds: baseBounds,
      mapSize: mapSize,
      scale: scale,
      offset: Offset(offsetX, offsetY),
    );
  }

  final Rect worldBounds;
  final Size mapSize;
  final double scale;
  final Offset offset;

  Offset worldToMap(Offset worldPoint) {
    return Offset(
      worldPoint.dx * scale + offset.dx,
      worldPoint.dy * scale + offset.dy,
    );
  }

  Rect worldRectToMap(Rect worldRect) {
    final tl = worldToMap(worldRect.topLeft);
    final br = worldToMap(worldRect.bottomRight);
    return Rect.fromLTRB(tl.dx, tl.dy, br.dx, br.dy);
  }

  Offset mapToWorld(Offset mapPoint) {
    return Offset(
      (mapPoint.dx - offset.dx) / scale,
      (mapPoint.dy - offset.dy) / scale,
    );
  }

  Offset mapDeltaToWorld(Offset mapDelta) {
    return Offset(mapDelta.dx / scale, mapDelta.dy / scale);
  }

  static Rect _normalizeRect(Rect rect, {required Rect fallback}) {
    if (!rect.left.isFinite ||
        !rect.top.isFinite ||
        !rect.width.isFinite ||
        !rect.height.isFinite ||
        rect.width <= 0 ||
        rect.height <= 0) {
      return fallback;
    }
    return rect;
  }
}

/// Animated M3E floating shell for positioning a minimap above the bottom-right
/// view toolbar with matching spring scale+fade transitions.
class CanvasMinimapOverlay extends StatelessWidget {
  const CanvasMinimapOverlay({
    super.key,
    required this.visible,
    required this.child,
  });

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: SlateMotion.resolveDuration(
        context,
        duration: SlateMotion.standardDuration,
      ),
      reverseDuration: SlateMotion.resolveDuration(
        context,
        duration: SlateMotion.fastDuration,
      ),
      transitionBuilder: (widget, anim) {
        return FadeTransition(
          opacity: CurvedAnimation(
            parent: anim,
            curve: SlateMotion.effectsCurve,
          ),
          child: ScaleTransition(
            alignment: Alignment.bottomRight,
            scale: Tween<double>(begin: 0.92, end: 1.0).animate(
              CurvedAnimation(
                parent: anim,
                curve: SlateMotion.spatialCurve,
              ),
            ),
            child: widget,
          ),
        );
      },
      child: visible ? child : const SizedBox.shrink(),
    );
  }
}

/// Unified M3E minimap floating card shared by Whiteboard and MindMap canvases.
///
/// Supports:
/// - Click anywhere to jump the viewport center to that world coordinate.
/// - Drag inside the viewport lens to smoothly pan the canvas.
/// - Drag outside the lens to jump and continuously scrub the viewport center.
class CanvasMinimap extends StatefulWidget {
  const CanvasMinimap({
    super.key,
    required this.contentBounds,
    required this.viewportRect,
    required this.canvasBackground,
    required this.paintContent,
    required this.onNavigateToWorldCenter,
    this.width = 212,
    this.height = 136,
    this.repaintToken,
    this.emptyLabel = '空白画布',
  });

  /// Bounding box of all canvas content in world coordinates, or `null` when empty.
  final Rect? contentBounds;

  /// Currently visible viewport rectangle in world coordinates.
  final Rect viewportRect;

  /// Background color used for the inner minimap preview surface.
  final Color canvasBackground;

  /// Paints simplified canvas elements/nodes in world coordinates.
  final CanvasMinimapContentPainter paintContent;

  /// Invoked when the user clicks or drags on the minimap to move the viewport
  /// so that [worldCenter] becomes the center of the main canvas viewport.
  final ValueChanged<Offset> onNavigateToWorldCenter;

  final double width;
  final double height;

  /// Optional token whose inequality triggers repaint even if bounds match.
  final Object? repaintToken;

  /// Subtle hint displayed when [contentBounds] is null.
  final String emptyLabel;

  @override
  State<CanvasMinimap> createState() => _CanvasMinimapState();
}

class _CanvasMinimapState extends State<CanvasMinimap> {
  static const double _outerPadding = 6.0;
  static const double _mapInnerPadding = 10.0;

  bool _isDragging = false;
  bool _isHovering = false;
  Offset? _grabOffsetWorld;
  CanvasMinimapMapper? _dragMapper;

  Size get _innerSize => Size(
        math.max(1.0, widget.width - _outerPadding * 2),
        math.max(1.0, widget.height - _outerPadding * 2),
      );

  CanvasMinimapMapper _buildMapper() {
    return _dragMapper ??
        CanvasMinimapMapper.fromBounds(
          contentBounds: widget.contentBounds,
          viewportRect: widget.viewportRect,
          mapSize: _innerSize,
          padding: _mapInnerPadding,
        );
  }

  Rect _visibleLensRect(CanvasMinimapMapper mapper) {
    final raw = mapper.worldRectToMap(widget.viewportRect);
    const minExtent = 10.0;
    final w = math.max(minExtent, raw.width);
    final h = math.max(minExtent, raw.height);
    return Rect.fromCenter(center: raw.center, width: w, height: h);
  }

  void _handlePanStart(DragStartDetails details) {
    final mapper = CanvasMinimapMapper.fromBounds(
      contentBounds: widget.contentBounds,
      viewportRect: widget.viewportRect,
      mapSize: _innerSize,
      padding: _mapInnerPadding,
    );
    _dragMapper = mapper;

    final local = details.localPosition;
    final lensRect = _visibleLensRect(mapper);
    final worldPoint = mapper.mapToWorld(local);

    if (lensRect.contains(local)) {
      // Preserve grab offset inside the viewport lens for natural panning.
      _grabOffsetWorld = widget.viewportRect.center - worldPoint;
    } else {
      _grabOffsetWorld = Offset.zero;
      widget.onNavigateToWorldCenter(worldPoint);
    }

    setState(() => _isDragging = true);
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    final mapper = _dragMapper ?? _buildMapper();
    final worldPoint = mapper.mapToWorld(details.localPosition);
    final targetCenter = worldPoint + (_grabOffsetWorld ?? Offset.zero);
    widget.onNavigateToWorldCenter(targetCenter);
  }

  void _handlePanEnd([Object? _]) {
    _grabOffsetWorld = null;
    _dragMapper = null;
    if (_isDragging) {
      setState(() => _isDragging = false);
    }
  }

  void _handleTapDown(TapDownDetails details) {
    final mapper = _buildMapper();
    final worldPoint = mapper.mapToWorld(details.localPosition);
    widget.onNavigateToWorldCenter(worldPoint);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mapper = _buildMapper();

    return Focus(
      canRequestFocus: false,
      descendantsAreFocusable: false,
      child: Material(
        color: tokens.floatingSurface.withValues(alpha: isDark ? 0.94 : 0.96),
        elevation: 3,
        shadowColor: colorScheme.shadow.withValues(alpha: isDark ? 0.36 : 0.14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: tokens.subtleOutline.withValues(alpha: isDark ? 0.8 : 0.95),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(_outerPadding),
          child: SizedBox(
            width: _innerSize.width,
            height: _innerSize.height,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: MouseRegion(
                cursor: _isDragging
                    ? SystemMouseCursors.grabbing
                    : SystemMouseCursors.grab,
                onEnter: (_) => setState(() => _isHovering = true),
                onExit: (_) => setState(() => _isHovering = false),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: _handleTapDown,
                  onPanStart: _handlePanStart,
                  onPanUpdate: _handlePanUpdate,
                  onPanEnd: _handlePanEnd,
                  onPanCancel: _handlePanEnd,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      ColoredBox(color: widget.canvasBackground),
                      CustomPaint(
                        painter: _CanvasMinimapPainter(
                          mapper: mapper,
                          viewportRect: widget.viewportRect,
                          paintContent: widget.paintContent,
                          lensFillColor: colorScheme.primary.withValues(
                            alpha: _isDragging
                                ? (isDark ? 0.24 : 0.18)
                                : _isHovering
                                    ? (isDark ? 0.20 : 0.14)
                                    : (isDark ? 0.16 : 0.11),
                          ),
                          lensBorderColor: colorScheme.primary.withValues(
                            alpha: _isDragging ? 1.0 : 0.85,
                          ),
                          repaintToken: widget.repaintToken,
                        ),
                      ),
                      if (widget.contentBounds == null)
                        IgnorePointer(
                          child: Center(
                            child: Text(
                              widget.emptyLabel,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant
                                        .withValues(alpha: 0.55),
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
      ),
    );
  }
}

class _CanvasMinimapPainter extends CustomPainter {
  const _CanvasMinimapPainter({
    required this.mapper,
    required this.viewportRect,
    required this.paintContent,
    required this.lensFillColor,
    required this.lensBorderColor,
    required this.repaintToken,
  });

  final CanvasMinimapMapper mapper;
  final Rect viewportRect;
  final CanvasMinimapContentPainter paintContent;
  final Color lensFillColor;
  final Color lensBorderColor;
  final Object? repaintToken;

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Paint simplified world content in world coordinates.
    canvas.save();
    canvas.translate(mapper.offset.dx, mapper.offset.dy);
    canvas.scale(mapper.scale, mapper.scale);
    paintContent(canvas, mapper);
    canvas.restore();

    // 2. Paint current viewport lens indicator in minimap coordinates.
    final rawLens = mapper.worldRectToMap(viewportRect);
    const minExtent = 10.0;
    final lensRect = Rect.fromCenter(
      center: rawLens.center,
      width: math.max(minExtent, rawLens.width),
      height: math.max(minExtent, rawLens.height),
    );
    final lensRRect = RRect.fromRectAndRadius(
      lensRect,
      const Radius.circular(3.5),
    );

    final fillPaint = Paint()
      ..color = lensFillColor
      ..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..color = lensBorderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    canvas.drawRRect(lensRRect, fillPaint);
    canvas.drawRRect(lensRRect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _CanvasMinimapPainter oldDelegate) {
    return oldDelegate.viewportRect != viewportRect ||
        oldDelegate.mapper.worldBounds != mapper.worldBounds ||
        oldDelegate.mapper.scale != mapper.scale ||
        oldDelegate.mapper.offset != mapper.offset ||
        oldDelegate.lensFillColor != lensFillColor ||
        oldDelegate.lensBorderColor != lensBorderColor ||
        oldDelegate.repaintToken != repaintToken;
  }
}
