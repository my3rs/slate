import 'dart:ui';

/// Draws the drag-to-select marquee rectangle matching the whiteboard
/// (`markdraw` `SelectionRenderer.drawMarquee`) visual style.
class SelectionRectRenderer {
  SelectionRectRenderer._();

  static const Color fillColor = Color(0x114A90D9);
  static const Color strokeColor = Color(0xFF4A90D9);
  static const double strokeWidth = 1.0;
  static const double dashLength = 6.0;
  static const double gapLength = 4.0;

  static void draw(Canvas canvas, Rect rect) {
    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;

    final strokePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    canvas.drawRect(rect, fillPaint);
    _drawDashedRect(canvas, rect, strokePaint);
  }

  static void _drawDashedRect(Canvas canvas, Rect rect, Paint paint) {
    _drawDashedLine(canvas, rect.topLeft, rect.topRight, paint);
    _drawDashedLine(canvas, rect.topRight, rect.bottomRight, paint);
    _drawDashedLine(canvas, rect.bottomRight, rect.bottomLeft, paint);
    _drawDashedLine(canvas, rect.bottomLeft, rect.topLeft, paint);
  }

  static void _drawDashedLine(
    Canvas canvas,
    Offset start,
    Offset end,
    Paint paint,
  ) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final distance = Offset(dx, dy).distance;
    if (distance == 0) return;

    final unitX = dx / distance;
    final unitY = dy / distance;

    var drawn = 0.0;
    var drawing = true;
    while (drawn < distance) {
      final segLen = drawing ? dashLength : gapLength;
      final remaining = distance - drawn;
      final len = segLen < remaining ? segLen : remaining;

      if (drawing) {
        canvas.drawLine(
          Offset(start.dx + unitX * drawn, start.dy + unitY * drawn),
          Offset(
            start.dx + unitX * (drawn + len),
            start.dy + unitY * (drawn + len),
          ),
          paint,
        );
      }
      drawn += len;
      drawing = !drawing;
    }
  }
}
