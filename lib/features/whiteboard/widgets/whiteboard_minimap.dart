import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:markdraw/markdraw.dart' hide TextAlign;
import 'package:material_ui/material_ui.dart' hide Element, SelectionOverlay;

import '../../../core/widgets/canvas_minimap.dart';
import '../slate_markdraw_controller.dart';

/// Minimap widget bound to [SlateMarkdrawController] for the whiteboard canvas.
class WhiteboardMinimap extends StatelessWidget {
  const WhiteboardMinimap({
    super.key,
    required this.controller,
    required this.canvasSize,
  });

  final SlateMarkdrawController controller;
  final Size canvasSize;

  @override
  Widget build(BuildContext context) {
    final fallbackBg = Theme.of(context).colorScheme.surface;
    final fallbackStroke = Theme.of(context).colorScheme.onSurface;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final scene = controller.editorState.scene;
        final viewport = controller.editorState.viewport;
        final effectiveSize = (canvasSize.width > 0 && canvasSize.height > 0)
            ? canvasSize
            : const Size(800, 600);
        final viewportRect = viewport.visibleRect(effectiveSize);
        final rawBounds = ExportBounds.compute(scene);
        final contentBounds = rawBounds == null
            ? null
            : Rect.fromLTWH(
                rawBounds.left,
                rawBounds.top,
                rawBounds.size.width,
                rawBounds.size.height,
              );
        final bgColor =
            _parseHexColor(controller.canvasBackgroundColor) ?? fallbackBg;
        final activeElements = scene.activeElements;
        final resolvedImages = controller.resolveImages();

        return CanvasMinimap(
          contentBounds: contentBounds,
          viewportRect: viewportRect,
          canvasBackground: bgColor,
          repaintToken: Object.hash(
            activeElements.length,
            activeElements.isEmpty ? 0 : activeElements.last.versionNonce,
            resolvedImages?.length ?? 0,
            bgColor,
          ),
          paintContent: (canvas, mapper) => _paintScene(
            canvas,
            mapper,
            activeElements,
            resolvedImages: resolvedImages,
            fallbackStroke: fallbackStroke,
          ),
          onNavigateToWorldCenter: (worldCenter) =>
              controller.centerViewportOn(worldCenter, effectiveSize),
        );
      },
    );
  }

  static void _paintScene(
    Canvas canvas,
    CanvasMinimapMapper mapper,
    List<Element> elements, {
    Map<String, ui.Image>? resolvedImages,
    required Color fallbackStroke,
  }) {
    final minStroke = 1.25 / mapper.scale;

    for (final element in elements) {
      if (element.isDeleted) continue;

      final opacity = element.opacity.clamp(0.0, 1.0);
      if (opacity <= 0.01) continue;

      final strokeColor =
          (_parseHexColor(element.strokeColor) ?? fallbackStroke)
              .withValues(alpha: opacity);
      final fillColor =
          _parseHexColor(element.backgroundColor)?.withValues(alpha: opacity);
      final strokeWidth = math.max(element.strokeWidth, minStroke);

      final hasRotation = element.angle.abs() > 1e-4;
      if (hasRotation) {
        final cx = element.x + element.width / 2;
        final cy = element.y + element.height / 2;
        canvas.save();
        canvas.translate(cx, cy);
        canvas.rotate(element.angle);
        canvas.translate(-cx, -cy);
      }

      if (element is FreedrawElement) {
        _paintPolyline(
          canvas,
          element.x,
          element.y,
          element.points,
          color: strokeColor,
          strokeWidth: strokeWidth,
          maxPoints: 64,
        );
      } else if (element is LineElement) {
        _paintPolyline(
          canvas,
          element.x,
          element.y,
          element.points,
          color: strokeColor,
          strokeWidth: strokeWidth,
        );
      } else if (element is EllipseElement) {
        final rect =
            Rect.fromLTWH(element.x, element.y, element.width, element.height);
        if (fillColor != null) {
          canvas.drawOval(rect, Paint()..color = fillColor);
        }
        canvas.drawOval(
          rect,
          Paint()
            ..color = strokeColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeWidth,
        );
      } else if (element is DiamondElement) {
        final cx = element.x + element.width / 2;
        final cy = element.y + element.height / 2;
        final path = Path()
          ..moveTo(cx, element.y)
          ..lineTo(element.x + element.width, cy)
          ..lineTo(cx, element.y + element.height)
          ..lineTo(element.x, cy)
          ..close();
        if (fillColor != null) {
          canvas.drawPath(path, Paint()..color = fillColor);
        }
        canvas.drawPath(
          path,
          Paint()
            ..color = strokeColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeWidth,
        );
      } else if (element is TextElement) {
        final rect = Rect.fromLTWH(
          element.x,
          element.y,
          math.max(element.width, 6.0 / mapper.scale),
          math.max(element.height, 4.0 / mapper.scale),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(2.0 / mapper.scale)),
          Paint()..color = strokeColor.withValues(alpha: opacity * 0.48),
        );
      } else if (element is FrameElement) {
        final rect =
            Rect.fromLTWH(element.x, element.y, element.width, element.height);
        canvas.drawRect(
          rect,
          Paint()
            ..color = strokeColor.withValues(alpha: opacity * 0.45)
            ..style = PaintingStyle.stroke
            ..strokeWidth = minStroke,
        );
      } else if (element is ImageElement) {
        final dst =
            Rect.fromLTWH(element.x, element.y, element.width, element.height);
        final image = resolvedImages?[element.fileId];
        if (image != null) {
          final src = Rect.fromLTWH(
            0,
            0,
            image.width.toDouble(),
            image.height.toDouble(),
          );
          final paint = Paint()..filterQuality = FilterQuality.low;
          if (opacity < 1.0) {
            paint.color = Color.fromRGBO(0, 0, 0, opacity);
          }
          canvas.drawImageRect(image, src, dst, paint);
        } else {
          canvas.drawRect(
            dst,
            Paint()..color = fallbackStroke.withValues(alpha: opacity * 0.14),
          );
          canvas.drawRect(
            dst,
            Paint()
              ..color = fallbackStroke.withValues(alpha: opacity * 0.35)
              ..style = PaintingStyle.stroke
              ..strokeWidth = minStroke,
          );
        }
      } else {
        // Rectangle or generic element
        final rect =
            Rect.fromLTWH(element.x, element.y, element.width, element.height);
        if (fillColor != null) {
          canvas.drawRect(rect, Paint()..color = fillColor);
        }
        canvas.drawRect(
          rect,
          Paint()
            ..color = strokeColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeWidth,
        );
      }

      if (hasRotation) {
        canvas.restore();
      }
    }
  }

  static void _paintPolyline(
    Canvas canvas,
    double originX,
    double originY,
    List<Point> points, {
    required Color color,
    required double strokeWidth,
    int? maxPoints,
  }) {
    if (points.isEmpty) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (points.length == 1) {
      canvas.drawCircle(
        Offset(originX + points.first.x, originY + points.first.y),
        strokeWidth / 2,
        Paint()..color = color,
      );
      return;
    }

    final step = (maxPoints != null && points.length > maxPoints)
        ? (points.length / maxPoints).ceil()
        : 1;
    final path = Path()
      ..moveTo(originX + points.first.x, originY + points.first.y);
    for (int i = step; i < points.length; i += step) {
      path.lineTo(originX + points[i].x, originY + points[i].y);
    }
    if ((points.length - 1) % step != 0) {
      path.lineTo(originX + points.last.x, originY + points.last.y);
    }
    canvas.drawPath(path, paint);
  }

  static Color? _parseHexColor(String raw) {
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty || trimmed == 'transparent') return null;
    final hex = trimmed.startsWith('#') ? trimmed.substring(1) : trimmed;
    if (hex.length == 3) {
      final r = hex[0] * 2;
      final g = hex[1] * 2;
      final b = hex[2] * 2;
      final v = int.tryParse('FF$r$g$b', radix: 16);
      return v != null ? Color(v) : null;
    }
    if (hex.length == 6) {
      final v = int.tryParse('FF$hex', radix: 16);
      return v != null ? Color(v) : null;
    }
    if (hex.length == 8) {
      final v = int.tryParse(hex, radix: 16);
      return v != null ? Color(v) : null;
    }
    return null;
  }
}
