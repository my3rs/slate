import 'package:material_ui/material_ui.dart';

/// Custom vector icon for the whiteboard "Group" action:
/// four rounded corner brackets enclosing two overlapping shapes.
class WhiteboardGroupIcon extends StatelessWidget {
  const WhiteboardGroupIcon({
    super.key,
    this.size,
    this.color,
  });

  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final resolvedSize = size ?? iconTheme.size ?? 19.0;
    final resolvedColor =
        color ?? iconTheme.color ?? Theme.of(context).colorScheme.onSurface;

    return SizedBox.square(
      dimension: resolvedSize,
      child: CustomPaint(
        painter: _WhiteboardGroupIconPainter(color: resolvedColor),
      ),
    );
  }
}

/// Custom vector icon for the whiteboard "Ungroup" action:
/// two separated shapes with subtle outward corner split marks.
class WhiteboardUngroupIcon extends StatelessWidget {
  const WhiteboardUngroupIcon({
    super.key,
    this.size,
    this.color,
  });

  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final resolvedSize = size ?? iconTheme.size ?? 19.0;
    final resolvedColor =
        color ?? iconTheme.color ?? Theme.of(context).colorScheme.onSurface;

    return SizedBox.square(
      dimension: resolvedSize,
      child: CustomPaint(
        painter: _WhiteboardUngroupIconPainter(color: resolvedColor),
      ),
    );
  }
}

class _WhiteboardGroupIconPainter extends CustomPainter {
  const _WhiteboardGroupIconPainter({required this.color});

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

    // Four rounded L-shaped corner brackets.
    final r = Radius.circular(1.5 * s);
    final brackets = Path()
      // Top-left
      ..moveTo(3.5 * s, 7.5 * s)
      ..lineTo(3.5 * s, 5.0 * s)
      ..arcToPoint(Offset(5.0 * s, 3.5 * s), radius: r)
      ..lineTo(7.5 * s, 3.5 * s)
      // Top-right
      ..moveTo(16.5 * s, 3.5 * s)
      ..lineTo(19.0 * s, 3.5 * s)
      ..arcToPoint(Offset(20.5 * s, 5.0 * s), radius: r)
      ..lineTo(20.5 * s, 7.5 * s)
      // Bottom-right
      ..moveTo(20.5 * s, 16.5 * s)
      ..lineTo(20.5 * s, 19.0 * s)
      ..arcToPoint(Offset(19.0 * s, 20.5 * s), radius: r)
      ..lineTo(16.5 * s, 20.5 * s)
      // Bottom-left
      ..moveTo(7.5 * s, 20.5 * s)
      ..lineTo(5.0 * s, 20.5 * s)
      ..arcToPoint(Offset(3.5 * s, 19.0 * s), radius: r)
      ..lineTo(3.5 * s, 16.5 * s);
    canvas.drawPath(brackets, paint);

    // Two overlapping inner shapes; clip the back shape behind the front one
    // so the overlap stays transparent on any surface color.
    final shapeRadius = Radius.circular(1.2 * s);
    final backRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(7.0 * s, 7.0 * s, 6.2 * s, 6.2 * s),
      shapeRadius,
    );
    final frontRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(10.8 * s, 10.8 * s, 6.2 * s, 6.2 * s),
      shapeRadius,
    );

    final fullBounds = Path()..addRect(Offset.zero & size);
    final frontClip = Path()..addRRect(frontRect);
    final backClip =
        Path.combine(PathOperation.difference, fullBounds, frontClip);

    canvas.save();
    canvas.clipPath(backClip);
    canvas.drawRRect(backRect, paint);
    canvas.restore();

    canvas.drawRRect(frontRect, paint);
  }

  @override
  bool shouldRepaint(covariant _WhiteboardGroupIconPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _WhiteboardUngroupIconPainter extends CustomPainter {
  const _WhiteboardUngroupIconPainter({required this.color});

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

    final shapeRadius = Radius.circular(1.4 * s);
    final topLeftRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(4.0 * s, 4.0 * s, 7.2 * s, 7.2 * s),
      shapeRadius,
    );
    final bottomRightRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(12.8 * s, 12.8 * s, 7.2 * s, 7.2 * s),
      shapeRadius,
    );

    canvas.drawRRect(topLeftRect, paint);
    canvas.drawRRect(bottomRightRect, paint);

    // Subtle outward corner split marks on the opposite diagonal.
    final splitPaint = Paint()
      ..color = color.withValues(alpha: color.a * 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.95 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final splitMarks = Path()
      ..moveTo(15.5 * s, 4.5 * s)
      ..lineTo(19.0 * s, 4.5 * s)
      ..lineTo(19.0 * s, 8.0 * s)
      ..moveTo(8.5 * s, 19.5 * s)
      ..lineTo(5.0 * s, 19.5 * s)
      ..lineTo(5.0 * s, 16.0 * s);
    canvas.drawPath(splitMarks, splitPaint);
  }

  @override
  bool shouldRepaint(covariant _WhiteboardUngroupIconPainter oldDelegate) =>
      oldDelegate.color != color;
}
