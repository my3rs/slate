import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// Metadata for a built-in dedicated vector icon badge on a mind-map node.
@immutable
class NodeVectorIconDef {
  const NodeVectorIconDef({
    required this.id,
    required this.label,
    required this.category,
    this.exclusiveGroup,
  });

  /// Token persisted inside `NodeData.icons` (e.g. `vec:p1`, `vec:prog_50`).
  final String id;
  final String label;
  final String category;

  /// Optional mutually-exclusive group (e.g. `'priority'`, `'progress'`, `'flag'`)
  /// so selecting a new priority/progress badge cleanly replaces the previous one.
  final String? exclusiveGroup;
}

/// Dedicated vector icon registry & Canvas renderer for `mind_map_flutter`.
/// Any `NodeData.icons` token starting with `vec:` renders as a crisp vector
/// badge; legacy emoji strings seamlessly fall back to [TextPainter].
class NodeVectorIcons {
  const NodeVectorIcons._();

  static const double iconGap = 4.0;

  static const List<NodeVectorIconDef> catalog = <NodeVectorIconDef>[
    // Priority 1–7
    NodeVectorIconDef(
      id: 'vec:p1',
      label: '优先级 1',
      category: '优先级',
      exclusiveGroup: 'priority',
    ),
    NodeVectorIconDef(
      id: 'vec:p2',
      label: '优先级 2',
      category: '优先级',
      exclusiveGroup: 'priority',
    ),
    NodeVectorIconDef(
      id: 'vec:p3',
      label: '优先级 3',
      category: '优先级',
      exclusiveGroup: 'priority',
    ),
    NodeVectorIconDef(
      id: 'vec:p4',
      label: '优先级 4',
      category: '优先级',
      exclusiveGroup: 'priority',
    ),
    NodeVectorIconDef(
      id: 'vec:p5',
      label: '优先级 5',
      category: '优先级',
      exclusiveGroup: 'priority',
    ),
    NodeVectorIconDef(
      id: 'vec:p6',
      label: '优先级 6',
      category: '优先级',
      exclusiveGroup: 'priority',
    ),
    NodeVectorIconDef(
      id: 'vec:p7',
      label: '优先级 7',
      category: '优先级',
      exclusiveGroup: 'priority',
    ),

    // Progress 0%–100%
    NodeVectorIconDef(
      id: 'vec:prog_0',
      label: '未开始 (0%)',
      category: '进度',
      exclusiveGroup: 'progress',
    ),
    NodeVectorIconDef(
      id: 'vec:prog_25',
      label: '进行中 (25%)',
      category: '进度',
      exclusiveGroup: 'progress',
    ),
    NodeVectorIconDef(
      id: 'vec:prog_50',
      label: '进行中 (50%)',
      category: '进度',
      exclusiveGroup: 'progress',
    ),
    NodeVectorIconDef(
      id: 'vec:prog_75',
      label: '接近完成 (75%)',
      category: '进度',
      exclusiveGroup: 'progress',
    ),
    NodeVectorIconDef(
      id: 'vec:prog_100',
      label: '已完成 (100%)',
      category: '进度',
      exclusiveGroup: 'progress',
    ),

    // Flags
    NodeVectorIconDef(
      id: 'vec:flag_red',
      label: '红旗',
      category: '旗帜',
      exclusiveGroup: 'flag',
    ),
    NodeVectorIconDef(
      id: 'vec:flag_orange',
      label: '橙旗',
      category: '旗帜',
      exclusiveGroup: 'flag',
    ),
    NodeVectorIconDef(
      id: 'vec:flag_blue',
      label: '蓝旗',
      category: '旗帜',
      exclusiveGroup: 'flag',
    ),
    NodeVectorIconDef(
      id: 'vec:flag_green',
      label: '绿旗',
      category: '旗帜',
      exclusiveGroup: 'flag',
    ),
    NodeVectorIconDef(
      id: 'vec:flag_purple',
      label: '紫旗',
      category: '旗帜',
      exclusiveGroup: 'flag',
    ),

    // Status
    NodeVectorIconDef(id: 'vec:check', label: '通过 / 完成', category: '状态'),
    NodeVectorIconDef(id: 'vec:cross', label: '错误 / 取消', category: '状态'),
    NodeVectorIconDef(id: 'vec:warn', label: '注意 / 警示', category: '状态'),
    NodeVectorIconDef(id: 'vec:info', label: '说明 / 提示', category: '状态'),
    NodeVectorIconDef(id: 'vec:question', label: '疑问', category: '状态'),
    NodeVectorIconDef(id: 'vec:clock', label: '待办 / 限时', category: '状态'),

    // Symbols
    NodeVectorIconDef(id: 'vec:star', label: '星标', category: '标记'),
    NodeVectorIconDef(id: 'vec:bolt', label: '关键 / 重点', category: '标记'),
    NodeVectorIconDef(id: 'vec:heart', label: '重要 / 推荐', category: '标记'),
    NodeVectorIconDef(id: 'vec:pin', label: '置顶', category: '标记'),
    NodeVectorIconDef(id: 'vec:bulb', label: '灵感', category: '标记'),
    NodeVectorIconDef(id: 'vec:target', label: '目标', category: '标记'),
    NodeVectorIconDef(id: 'vec:bookmark', label: '书签', category: '标记'),
    NodeVectorIconDef(id: 'vec:lock', label: '锁定', category: '标记'),

    // Arrows / Direction
    NodeVectorIconDef(id: 'vec:up', label: '上升', category: '方向'),
    NodeVectorIconDef(id: 'vec:down', label: '下降', category: '方向'),
    NodeVectorIconDef(id: 'vec:right', label: '推进', category: '方向'),
    NodeVectorIconDef(id: 'vec:refresh', label: '循环 / 迭代', category: '方向'),
  ];

  static final Map<String, NodeVectorIconDef> byId =
      <String, NodeVectorIconDef>{
    for (final def in catalog) def.id: def,
  };

  static bool isVectorIcon(String token) => byId.containsKey(token);

  static double badgeSizeForFont(double fontSize) {
    return (fontSize * 1.12).clamp(15.0, 26.0);
  }

  /// Measures the total inline width of [icons] (mixing vector badges and
  /// legacy text/emoji tokens).
  static double measureIconsWidth(
    List<String> icons,
    TextStyle fallbackStyle,
  ) {
    if (icons.isEmpty) return 0.0;
    final fontSize = fallbackStyle.fontSize ?? 14.0;
    final badgeSize = badgeSizeForFont(fontSize);
    double total = 0.0;

    for (int i = 0; i < icons.length; i++) {
      final token = icons[i];
      if (isVectorIcon(token)) {
        total += badgeSize;
      } else {
        final painter = TextPainter(
          text: TextSpan(text: token, style: fallbackStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        total += painter.width;
      }
      if (i < icons.length - 1) {
        total += iconGap;
      }
    }
    return total;
  }

  /// Paints all [icons] horizontally starting at [origin], vertically centered
  /// within [lineHeight].
  static void paintIcons(
    Canvas canvas,
    List<String> icons,
    Offset origin,
    double lineHeight,
    TextStyle fallbackStyle,
  ) {
    if (icons.isEmpty) return;
    final fontSize = fallbackStyle.fontSize ?? 14.0;
    final badgeSize = badgeSizeForFont(fontSize);
    double x = origin.dx;

    for (int i = 0; i < icons.length; i++) {
      final token = icons[i];
      if (isVectorIcon(token)) {
        final top = origin.dy + (lineHeight - badgeSize) / 2;
        paintVectorIcon(
          canvas,
          token,
          Rect.fromLTWH(x, top, badgeSize, badgeSize),
        );
        x += badgeSize;
      } else {
        final painter = TextPainter(
          text: TextSpan(text: token, style: fallbackStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        final top = origin.dy + (lineHeight - painter.height) / 2;
        painter.paint(canvas, Offset(x, top));
        x += painter.width;
      }
      if (i < icons.length - 1) {
        x += iconGap;
      }
    }
  }

  /// Paints a single dedicated vector icon inside [rect].
  static void paintVectorIcon(Canvas canvas, String id, Rect rect) {
    final c = rect.center;
    final r = math.min(rect.width, rect.height) / 2;

    switch (id) {
      case 'vec:p1':
        _drawPriority(canvas, c, r, '1', const Color(0xFFDC2626));
      case 'vec:p2':
        _drawPriority(canvas, c, r, '2', const Color(0xFFEA580C));
      case 'vec:p3':
        _drawPriority(canvas, c, r, '3', const Color(0xFFD97706));
      case 'vec:p4':
        _drawPriority(canvas, c, r, '4', const Color(0xFF16A34A));
      case 'vec:p5':
        _drawPriority(canvas, c, r, '5', const Color(0xFF2563EB));
      case 'vec:p6':
        _drawPriority(canvas, c, r, '6', const Color(0xFF4F46E5));
      case 'vec:p7':
        _drawPriority(canvas, c, r, '7', const Color(0xFF64748B));

      case 'vec:prog_0':
        _drawProgress(canvas, c, r, 0.0);
      case 'vec:prog_25':
        _drawProgress(canvas, c, r, 0.25);
      case 'vec:prog_50':
        _drawProgress(canvas, c, r, 0.50);
      case 'vec:prog_75':
        _drawProgress(canvas, c, r, 0.75);
      case 'vec:prog_100':
        _drawProgress(canvas, c, r, 1.0);

      case 'vec:flag_red':
        _drawFlag(canvas, rect, const Color(0xFFDC2626));
      case 'vec:flag_orange':
        _drawFlag(canvas, rect, const Color(0xFFEA580C));
      case 'vec:flag_blue':
        _drawFlag(canvas, rect, const Color(0xFF2563EB));
      case 'vec:flag_green':
        _drawFlag(canvas, rect, const Color(0xFF16A34A));
      case 'vec:flag_purple':
        _drawFlag(canvas, rect, const Color(0xFF7C3AED));

      case 'vec:check':
        _drawCheckBadge(canvas, c, r, const Color(0xFF16A34A));
      case 'vec:cross':
        _drawCrossBadge(canvas, c, r, const Color(0xFFE11D48));
      case 'vec:warn':
        _drawWarnTriangle(canvas, rect, const Color(0xFFD97706));
      case 'vec:info':
        _drawTextCircleBadge(canvas, c, r, 'i', const Color(0xFF2563EB));
      case 'vec:question':
        _drawTextCircleBadge(canvas, c, r, '?', const Color(0xFF7C3AED));
      case 'vec:clock':
        _drawClock(canvas, c, r, const Color(0xFF0284C7));

      case 'vec:star':
        _drawStar(canvas, c, r * 0.94, const Color(0xFFF59E0B));
      case 'vec:bolt':
        _drawBolt(canvas, rect, const Color(0xFFEA580C));
      case 'vec:heart':
        _drawHeart(canvas, rect, const Color(0xFFE11D48));
      case 'vec:pin':
        _drawPin(canvas, rect, const Color(0xFF2563EB));
      case 'vec:bulb':
        _drawBulb(canvas, rect, const Color(0xFFF59E0B));
      case 'vec:target':
        _drawTarget(canvas, c, r, const Color(0xFFDC2626));
      case 'vec:bookmark':
        _drawBookmark(canvas, rect, const Color(0xFF2563EB));
      case 'vec:lock':
        _drawLock(canvas, rect, const Color(0xFF64748B));

      case 'vec:up':
        _drawArrowBadge(canvas, c, r, -math.pi / 2, const Color(0xFF16A34A));
      case 'vec:down':
        _drawArrowBadge(canvas, c, r, math.pi / 2, const Color(0xFFDC2626));
      case 'vec:right':
        _drawArrowBadge(canvas, c, r, 0.0, const Color(0xFF2563EB));
      case 'vec:refresh':
        _drawRefreshBadge(canvas, c, r, const Color(0xFF0D9488));
    }
  }

  static void _drawPriority(
    Canvas canvas,
    Offset c,
    double r,
    String digit,
    Color bg,
  ) {
    canvas.drawCircle(c, r * 0.94, Paint()..color = bg);
    final tp = TextPainter(
      text: TextSpan(
        text: digit,
        style: TextStyle(
          color: Colors.white,
          fontSize: r * 1.25,
          fontWeight: FontWeight.w700,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - tp.height / 2));
  }

  static void _drawProgress(Canvas canvas, Offset c, double r, double ratio) {
    final radius = r * 0.9;
    if (ratio >= 1.0) {
      _drawCheckBadge(canvas, c, r, const Color(0xFF16A34A));
      return;
    }
    const accent = Color(0xFF2563EB);
    canvas.drawCircle(
      c,
      radius,
      Paint()..color = const Color(0xFFE2E8F0),
    );
    if (ratio > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: radius),
        -math.pi / 2,
        2 * math.pi * ratio,
        true,
        Paint()..color = accent,
      );
    }
    canvas.drawCircle(
      c,
      radius,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.4, r * 0.17),
    );
  }

  static void _drawFlag(Canvas canvas, Rect rect, Color color) {
    final w = rect.width;
    final h = rect.height;
    final poleX = rect.left + w * 0.24;
    final polePaint = Paint()
      ..color = const Color(0xFF475569)
      ..strokeWidth = math.max(1.5, w * 0.1)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(poleX, rect.top + h * 0.12),
      Offset(poleX, rect.bottom - h * 0.1),
      polePaint,
    );

    final path = Path()
      ..moveTo(poleX + w * 0.04, rect.top + h * 0.14)
      ..lineTo(rect.right - w * 0.12, rect.top + h * 0.34)
      ..lineTo(poleX + w * 0.04, rect.top + h * 0.56)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  static void _drawCheckBadge(Canvas canvas, Offset c, double r, Color bg) {
    canvas.drawCircle(c, r * 0.94, Paint()..color = bg);
    final path = Path()
      ..moveTo(c.dx - r * 0.42, c.dy + r * 0.02)
      ..lineTo(c.dx - r * 0.10, c.dy + r * 0.34)
      ..lineTo(c.dx + r * 0.44, c.dy - r * 0.30);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.6, r * 0.22)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  static void _drawCrossBadge(Canvas canvas, Offset c, double r, Color bg) {
    canvas.drawCircle(c, r * 0.94, Paint()..color = bg);
    final p = Paint()
      ..color = Colors.white
      ..strokeWidth = math.max(1.6, r * 0.22)
      ..strokeCap = StrokeCap.round;
    final d = r * 0.34;
    canvas.drawLine(Offset(c.dx - d, c.dy - d), Offset(c.dx + d, c.dy + d), p);
    canvas.drawLine(Offset(c.dx + d, c.dy - d), Offset(c.dx - d, c.dy + d), p);
  }

  static void _drawWarnTriangle(Canvas canvas, Rect rect, Color color) {
    final w = rect.width;
    final h = rect.height;
    final path = Path()
      ..moveTo(rect.center.dx, rect.top + h * 0.08)
      ..lineTo(rect.right - w * 0.08, rect.bottom - h * 0.12)
      ..lineTo(rect.left + w * 0.08, rect.bottom - h * 0.12)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
    final stroke = Paint()
      ..color = Colors.white
      ..strokeWidth = math.max(1.5, w * 0.11)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(rect.center.dx, rect.top + h * 0.36),
      Offset(rect.center.dx, rect.top + h * 0.62),
      stroke,
    );
    canvas.drawCircle(
      Offset(rect.center.dx, rect.top + h * 0.76),
      math.max(1.0, w * 0.065),
      Paint()..color = Colors.white,
    );
  }

  static void _drawTextCircleBadge(
    Canvas canvas,
    Offset c,
    double r,
    String symbol,
    Color bg,
  ) {
    canvas.drawCircle(c, r * 0.94, Paint()..color = bg);
    final tp = TextPainter(
      text: TextSpan(
        text: symbol,
        style: TextStyle(
          color: Colors.white,
          fontSize: r * 1.25,
          fontWeight: FontWeight.w700,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - tp.height / 2));
  }

  static void _drawClock(Canvas canvas, Offset c, double r, Color color) {
    final rad = r * 0.9;
    canvas.drawCircle(c, rad, Paint()..color = color.withValues(alpha: 0.15));
    canvas.drawCircle(
      c,
      rad,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, r * 0.18),
    );
    final handPaint = Paint()
      ..color = color
      ..strokeWidth = math.max(1.4, r * 0.17)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(c, Offset(c.dx, c.dy - rad * 0.55), handPaint);
    canvas.drawLine(c, Offset(c.dx + rad * 0.42, c.dy + rad * 0.12), handPaint);
  }

  static void _drawStar(Canvas canvas, Offset c, double outerR, Color color) {
    final innerR = outerR * 0.46;
    final path = Path();
    for (int i = 0; i < 10; i++) {
      final rad = i.isEven ? outerR : innerR;
      final angle = -math.pi / 2 + i * math.pi / 5;
      final pt = Offset(c.dx + rad * math.cos(angle), c.dy + rad * math.sin(angle));
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  static void _drawBolt(Canvas canvas, Rect rect, Color color) {
    final w = rect.width;
    final h = rect.height;
    final path = Path()
      ..moveTo(rect.left + w * 0.56, rect.top + h * 0.06)
      ..lineTo(rect.left + w * 0.22, rect.top + h * 0.54)
      ..lineTo(rect.left + w * 0.48, rect.top + h * 0.54)
      ..lineTo(rect.left + w * 0.40, rect.bottom - h * 0.06)
      ..lineTo(rect.left + w * 0.78, rect.top + h * 0.44)
      ..lineTo(rect.left + w * 0.52, rect.top + h * 0.44)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  static void _drawHeart(Canvas canvas, Rect rect, Color color) {
    final w = rect.width;
    final h = rect.height;
    final path = Path()
      ..moveTo(rect.center.dx, rect.bottom - h * 0.14)
      ..cubicTo(
        rect.left + w * 0.06,
        rect.top + h * 0.56,
        rect.left + w * 0.06,
        rect.top + h * 0.14,
        rect.center.dx,
        rect.top + h * 0.30,
      )
      ..cubicTo(
        rect.right - w * 0.06,
        rect.top + h * 0.14,
        rect.right - w * 0.06,
        rect.top + h * 0.56,
        rect.center.dx,
        rect.bottom - h * 0.14,
      );
    canvas.drawPath(path, Paint()..color = color);
  }

  static void _drawPin(Canvas canvas, Rect rect, Color color) {
    final w = rect.width;
    final h = rect.height;
    final cx = rect.center.dx;
    canvas.drawCircle(
      Offset(cx, rect.top + h * 0.34),
      w * 0.26,
      Paint()..color = color,
    );
    canvas.drawLine(
      Offset(cx, rect.top + h * 0.56),
      Offset(cx, rect.bottom - h * 0.10),
      Paint()
        ..color = color
        ..strokeWidth = math.max(1.6, w * 0.11)
        ..strokeCap = StrokeCap.round,
    );
  }

  static void _drawBulb(Canvas canvas, Rect rect, Color color) {
    final w = rect.width;
    final h = rect.height;
    final cx = rect.center.dx;
    canvas.drawCircle(
      Offset(cx, rect.top + h * 0.38),
      w * 0.30,
      Paint()..color = color,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, rect.bottom - h * 0.20),
          width: w * 0.32,
          height: h * 0.18,
        ),
        Radius.circular(w * 0.08),
      ),
      Paint()..color = const Color(0xFF64748B),
    );
  }

  static void _drawTarget(Canvas canvas, Offset c, double r, Color color) {
    canvas.drawCircle(c, r * 0.92, Paint()..color = color);
    canvas.drawCircle(c, r * 0.60, Paint()..color = Colors.white);
    canvas.drawCircle(c, r * 0.30, Paint()..color = color);
  }

  static void _drawBookmark(Canvas canvas, Rect rect, Color color) {
    final w = rect.width;
    final h = rect.height;
    final path = Path()
      ..moveTo(rect.left + w * 0.22, rect.top + h * 0.12)
      ..lineTo(rect.right - w * 0.22, rect.top + h * 0.12)
      ..lineTo(rect.right - w * 0.22, rect.bottom - h * 0.10)
      ..lineTo(rect.center.dx, rect.bottom - h * 0.30)
      ..lineTo(rect.left + w * 0.22, rect.bottom - h * 0.10)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  static void _drawLock(Canvas canvas, Rect rect, Color color) {
    final w = rect.width;
    final h = rect.height;
    final cx = rect.center.dx;
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(cx, rect.top + h * 0.38),
        width: w * 0.44,
        height: h * 0.46,
      ),
      math.pi,
      math.pi,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, w * 0.11),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
          rect.left + w * 0.18,
          rect.top + h * 0.42,
          rect.right - w * 0.18,
          rect.bottom - h * 0.12,
        ),
        Radius.circular(w * 0.12),
      ),
      Paint()..color = color,
    );
  }

  static void _drawArrowBadge(
    Canvas canvas,
    Offset c,
    double r,
    double angle,
    Color bg,
  ) {
    canvas.drawCircle(c, r * 0.94, Paint()..color = bg);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    final p = Paint()
      ..color = Colors.white
      ..strokeWidth = math.max(1.5, r * 0.2)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(-r * 0.38, 0), Offset(r * 0.36, 0), p);
    final head = Path()
      ..moveTo(r * 0.08, -r * 0.30)
      ..lineTo(r * 0.38, 0)
      ..lineTo(r * 0.08, r * 0.30);
    canvas.drawPath(head, p);
    canvas.restore();
  }

  static void _drawRefreshBadge(Canvas canvas, Offset c, double r, Color bg) {
    canvas.drawCircle(c, r * 0.94, Paint()..color = bg);
    final arcR = r * 0.46;
    final p = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, r * 0.19)
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: arcR),
      -math.pi * 0.75,
      math.pi * 1.45,
      false,
      p,
    );
    final tip = Offset(c.dx + arcR * 0.78, c.dy - arcR * 0.56);
    canvas.drawCircle(tip, math.max(1.2, r * 0.13), Paint()..color = Colors.white);
  }
}
