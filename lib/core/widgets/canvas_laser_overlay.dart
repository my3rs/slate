import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Shared outlined vector icon for the "Laser pointer" tool across whiteboard
/// and mind map toolbars.
class LaserToolIcon extends StatelessWidget {
  const LaserToolIcon({super.key});

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final size = iconTheme.size ?? 19.0;
    final color = iconTheme.color ?? Theme.of(context).colorScheme.onSurface;

    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _LaserToolIconPainter(color: color)),
    );
  }
}

class _LaserToolIconPainter extends CustomPainter {
  const _LaserToolIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 24.0;
    final wandPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4 * s
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(11.5 * s, 11.5 * s),
      Offset(19.5 * s, 19.5 * s),
      wandPaint,
    );

    final tipPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(9.2 * s, 9.2 * s), 1.6 * s, tipPaint);

    final beamPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.95 * s
      ..strokeCap = StrokeCap.round;

    final beams = Path()
      ..moveTo(9.2 * s, 3.8 * s)
      ..lineTo(9.2 * s, 6.0 * s)
      ..moveTo(3.8 * s, 9.2 * s)
      ..lineTo(6.0 * s, 9.2 * s)
      ..moveTo(5.4 * s, 5.4 * s)
      ..lineTo(6.9 * s, 6.9 * s)
      ..moveTo(13.0 * s, 5.4 * s)
      ..lineTo(11.5 * s, 6.9 * s)
      ..moveTo(5.4 * s, 13.0 * s)
      ..lineTo(6.9 * s, 11.5 * s);
    canvas.drawPath(beams, beamPaint);
  }

  @override
  bool shouldRepaint(covariant _LaserToolIconPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// A single timestamped point along a laser pointer stroke.
class LaserTrailPoint {
  const LaserTrailPoint({
    required this.position,
    required this.timestampMs,
  });

  final Offset position;
  final double timestampMs;
}

/// A single continuous laser stroke that decays smoothly over time.
class LaserStroke {
  LaserStroke({required this.points});

  final List<LaserTrailPoint> points;
}

/// Realistic glowing laser pointer overlay shared by Whiteboard and Mind Map.
///
/// Features:
/// - 3-layer optical beam rendering: soft outer red glow, saturated laser body,
///   and hot white-pink inner core.
/// - Tapered, midpoint-smoothed trailing strokes that decay at 60fps.
/// - Multiple independent strokes can fade out concurrently.
/// - Glowing laser dot cursor that follows hover and intensifies while drawing.
/// - Optional forwarding for scroll signals and secondary-button panning so
///   host canvases (e.g. MindMap) keep zoom/pan while laser mode is active.
class CanvasLaserOverlay extends StatefulWidget {
  const CanvasLaserOverlay({
    super.key,
    required this.enabled,
    this.consumePointerEvents = false,
    this.decayDuration = const Duration(milliseconds: 850),
    this.laserColor = const Color(0xFFFF1E32),
    this.onPointerSignal,
    this.onSecondaryPanStart,
    this.onSecondaryPanUpdate,
    this.onSecondaryPanEnd,
  });

  /// Whether the laser pointer tool is currently active.
  /// When set to false, any existing strokes continue to fade out smoothly.
  final bool enabled;

  /// Whether to absorb pointer hit-testing over the canvas while [enabled]
  /// is true (used by Mind Map so dragging the laser does not drag/select nodes).
  /// Whiteboard uses `false` (`HitTestBehavior.translucent`) because
  /// `SlateMarkdrawController` suppresses native laser strokes directly while
  /// keeping scroll, trackpad zoom, and context menu native.
  final bool consumePointerEvents;

  /// How long each point in a laser trail remains visible before fading out.
  final Duration decayDuration;

  /// Primary optical beam color.
  final Color laserColor;

  /// Optional handler for mouse wheel / trackpad scroll signals when
  /// [consumePointerEvents] is true.
  final ValueChanged<PointerSignalEvent>? onPointerSignal;

  /// Optional handlers for secondary mouse button panning when
  /// [consumePointerEvents] is true.
  final ValueChanged<Offset>? onSecondaryPanStart;
  final ValueChanged<Offset>? onSecondaryPanUpdate;
  final VoidCallback? onSecondaryPanEnd;

  @override
  State<CanvasLaserOverlay> createState() => CanvasLaserOverlayState();
}

class CanvasLaserOverlayState extends State<CanvasLaserOverlay>
    with SingleTickerProviderStateMixin {
  static const double _minPointDistance = 1.6;

  late final Ticker _ticker;
  final Stopwatch _clock = Stopwatch();
  final List<LaserStroke> _strokes = <LaserStroke>[];
  LaserStroke? _activeStroke;

  int? _activePrimaryPointer;
  int? _activeSecondaryPointer;
  Offset? _lastSecondaryPos;

  Offset? _pointerPosition;
  bool _isDrawing = false;
  double _nowMs = 0.0;

  /// Visible for testing: number of active (non-expired) strokes.
  int get activeStrokeCount => _strokes.length;

  /// Visible for testing: current hover/pointer position inside the overlay.
  Offset? get pointerPosition => _pointerPosition;

  /// Visible for testing: whether a primary laser stroke is in progress.
  bool get isDrawing => _isDrawing;

  double get _currentTimeMs => _clock.elapsedMicroseconds / 1000.0;

  @override
  void initState() {
    super.initState();
    _clock.start();
    _ticker = createTicker(_onTick);
  }

  @override
  void didUpdateWidget(covariant CanvasLaserOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled) {
      _endPrimaryStroke();
      _endSecondaryPan();
      _pointerPosition = null;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.stop();
    super.dispose();
  }

  void _ensureTickerRunning() {
    if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  void _onTick(Duration _) {
    final now = _currentTimeMs;
    final decayMs = widget.decayDuration.inMilliseconds.toDouble();
    final cutoff = now - decayMs;

    for (final stroke in _strokes) {
      stroke.points.removeWhere((p) => p.timestampMs < cutoff);
    }
    _strokes.removeWhere(
      (stroke) => stroke != _activeStroke && stroke.points.isEmpty,
    );

    if (mounted) {
      setState(() {
        _nowMs = now;
      });
    }

    if (_strokes.isEmpty && !_isDrawing && _ticker.isActive) {
      _ticker.stop();
    }
  }

  bool _isPrimaryPointer(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.mouse) {
      return (event.buttons & kPrimaryMouseButton) != 0;
    }
    // Touch / stylus / trackpad primary contact
    return true;
  }

  bool _isSecondaryMouse(PointerDownEvent event) {
    return event.kind == PointerDeviceKind.mouse &&
        (event.buttons & kSecondaryMouseButton) != 0;
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!widget.enabled) return;

    if (_isSecondaryMouse(event)) {
      if (widget.consumePointerEvents && widget.onSecondaryPanStart != null) {
        _activeSecondaryPointer = event.pointer;
        _lastSecondaryPos = event.localPosition;
        widget.onSecondaryPanStart!(event.localPosition);
      }
      return;
    }

    if (!_isPrimaryPointer(event)) return;

    final now = _currentTimeMs;
    final stroke = LaserStroke(
      points: <LaserTrailPoint>[
        LaserTrailPoint(position: event.localPosition, timestampMs: now),
      ],
    );
    _strokes.add(stroke);
    _activeStroke = stroke;
    _activePrimaryPointer = event.pointer;

    setState(() {
      _pointerPosition = event.localPosition;
      _isDrawing = true;
      _nowMs = now;
    });
    _ensureTickerRunning();
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!widget.enabled) return;

    if (event.pointer == _activeSecondaryPointer && _lastSecondaryPos != null) {
      final delta = event.localPosition - _lastSecondaryPos!;
      _lastSecondaryPos = event.localPosition;
      widget.onSecondaryPanUpdate?.call(delta);
      return;
    }

    if (event.pointer != _activePrimaryPointer || _activeStroke == null) {
      return;
    }

    final now = _currentTimeMs;
    final pts = _activeStroke!.points;
    if (pts.isEmpty ||
        (pts.last.position - event.localPosition).distance >=
            _minPointDistance) {
      pts.add(LaserTrailPoint(position: event.localPosition, timestampMs: now));
    } else {
      // Refresh head timestamp so holding still keeps the tip bright.
      pts[pts.length - 1] = LaserTrailPoint(
        position: event.localPosition,
        timestampMs: now,
      );
    }

    setState(() {
      _pointerPosition = event.localPosition;
      _nowMs = now;
    });
    _ensureTickerRunning();
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (event.pointer == _activeSecondaryPointer) {
      _endSecondaryPan();
      return;
    }
    if (event.pointer == _activePrimaryPointer) {
      _endPrimaryStroke();
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (event.pointer == _activeSecondaryPointer) {
      _endSecondaryPan();
      return;
    }
    if (event.pointer == _activePrimaryPointer) {
      _endPrimaryStroke();
    }
  }

  void _endPrimaryStroke() {
    _activePrimaryPointer = null;
    _activeStroke = null;
    if (_isDrawing) {
      setState(() {
        _isDrawing = false;
      });
    }
    if (_strokes.isNotEmpty) {
      _ensureTickerRunning();
    }
  }

  void _endSecondaryPan() {
    if (_activeSecondaryPointer != null) {
      _activeSecondaryPointer = null;
      _lastSecondaryPos = null;
      widget.onSecondaryPanEnd?.call();
    }
  }

  void _handleHover(PointerHoverEvent event) {
    if (!widget.enabled) return;
    setState(() {
      _pointerPosition = event.localPosition;
    });
  }

  void _handleExit(PointerExitEvent _) {
    if (_pointerPosition != null) {
      setState(() {
        _pointerPosition = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final paintLayer = RepaintBoundary(
      child: CustomPaint(
        painter: CanvasLaserPainter(
          strokes: _strokes,
          nowMs: _nowMs,
          decayMs: widget.decayDuration.inMilliseconds.toDouble(),
          pointerPosition: widget.enabled ? _pointerPosition : null,
          isDrawing: _isDrawing,
          laserColor: widget.laserColor,
        ),
        child: const SizedBox.expand(),
      ),
    );

    if (!widget.enabled) {
      return IgnorePointer(child: paintLayer);
    }

    return MouseRegion(
      opaque: widget.consumePointerEvents,
      cursor: SystemMouseCursors.none,
      onHover: _handleHover,
      onExit: _handleExit,
      child: Listener(
        behavior: widget.consumePointerEvents
            ? HitTestBehavior.opaque
            : HitTestBehavior.translucent,
        onPointerSignal: widget.consumePointerEvents
            ? widget.onPointerSignal
            : null,
        onPointerDown: _handlePointerDown,
        onPointerMove: _handlePointerMove,
        onPointerUp: _handlePointerUp,
        onPointerCancel: _handlePointerCancel,
        child: paintLayer,
      ),
    );
  }
}

/// Optical 3-layer laser beam & glowing pointer dot painter.
class CanvasLaserPainter extends CustomPainter {
  CanvasLaserPainter({
    required this.strokes,
    required this.nowMs,
    required this.decayMs,
    required this.pointerPosition,
    required this.isDrawing,
    required this.laserColor,
  });

  final List<LaserStroke> strokes;
  final double nowMs;
  final double decayMs;
  final Offset? pointerPosition;
  final bool isDrawing;
  final Color laserColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (strokes.isNotEmpty && decayMs > 0) {
      for (final stroke in strokes) {
        _paintStroke(canvas, stroke);
      }
    }

    if (pointerPosition != null) {
      _paintLaserDot(canvas, pointerPosition!, active: isDrawing);
    }
  }

  void _paintStroke(Canvas canvas, LaserStroke stroke) {
    final pts = stroke.points;
    if (pts.isEmpty) return;

    // Collect only currently alive points.
    final alive = <({Offset pos, double life})>[];
    for (final p in pts) {
      final life = _lifeFor(p.timestampMs);
      if (life > 0.005) {
        alive.add((pos: p.position, life: life));
      }
    }
    if (alive.isEmpty) return;

    // Single-point tap pulse
    if (alive.length == 1) {
      _paintTapPulse(canvas, alive.first.pos, alive.first.life);
      return;
    }

    // Smooth & densify polyline with quadratic midpoint interpolation so fast
    // movements never look polygonal or kinked.
    final smoothed = _smoothPoints(alive);
    if (smoothed.length < 2) {
      _paintTapPulse(canvas, alive.last.pos, alive.last.life);
      return;
    }

    final headLife = smoothed.last.life;
    final strokeAlpha = Curves.easeOut.transform(headLife).clamp(0.0, 1.0);
    if (strokeAlpha <= 0.01) return;

    // Build three continuous, seamless tapered ribbons:
    // 1. Wide ambient red bloom
    // 2. Intense luminous red laser body
    // 3. Softly feathered hot pink-white inner core (breaks past pure-red
    //    sRGB luminance ceiling so the beam genuinely looks self-luminous)
    final ambientPath = _buildTaperedRibbon(
      smoothed,
      maxHalfWidth: 8.8,
      minHalfWidth: 0.4,
      taperExponent: 0.85,
    );
    final bodyPath = _buildTaperedRibbon(
      smoothed,
      maxHalfWidth: 3.1,
      minHalfWidth: 0.18,
      taperExponent: 0.9,
    );
    final corePath = _buildTaperedRibbon(
      smoothed,
      maxHalfWidth: 1.15,
      minHalfWidth: 0.0,
      taperExponent: 1.2,
    );

    // Pass 1: Soft wide outer laser halo
    final ambientPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = const Color(0xFFFF1744)
          .withValues(alpha: (0.45 * strokeAlpha).clamp(0.0, 1.0))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7.0);
    canvas.drawPath(ambientPath, ambientPaint);

    // Pass 2: Intense saturated red laser body
    final bodyPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = const Color(0xFFFF243A)
          .withValues(alpha: (0.95 * strokeAlpha).clamp(0.0, 1.0))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.1);
    canvas.drawPath(bodyPath, bodyPaint);

    // Pass 3: Crisp luminous hot white core on top (no blur so peak luminance stays bright)
    final corePaint = Paint()
      ..style = PaintingStyle.fill
      ..color = const Color(0xFFFFF8F9)
          .withValues(alpha: (0.96 * strokeAlpha).clamp(0.0, 1.0));
    canvas.drawPath(corePath, corePaint);
  }

  /// Subdivides the stroke using midpoint quadratic Bezier sampling to produce
  /// a dense, silky-smooth point sequence with interpolated life values.
  List<({Offset pos, double life})> _smoothPoints(
    List<({Offset pos, double life})> input,
  ) {
    if (input.length <= 2) return input;

    final out = <({Offset pos, double life})>[input.first];

    for (var i = 1; i < input.length - 1; i++) {
      final prev = input[i - 1];
      final curr = input[i];
      final next = input[i + 1];

      final startPos = i == 1 ? prev.pos : Offset.lerp(prev.pos, curr.pos, 0.5)!;
      final startLife = i == 1 ? prev.life : (prev.life + curr.life) * 0.5;
      final endPos =
          i == input.length - 2 ? next.pos : Offset.lerp(curr.pos, next.pos, 0.5)!;
      final endLife =
          i == input.length - 2 ? next.life : (curr.life + next.life) * 0.5;

      final approxLen =
          (curr.pos - startPos).distance + (endPos - curr.pos).distance;
      final steps = (approxLen / 6.0).ceil().clamp(1, 10);

      for (var s = 1; s <= steps; s++) {
        final t = s / steps;
        final mt = 1.0 - t;
        final x = mt * mt * startPos.dx +
            2.0 * mt * t * curr.pos.dx +
            t * t * endPos.dx;
        final y = mt * mt * startPos.dy +
            2.0 * mt * t * curr.pos.dy +
            t * t * endPos.dy;
        final life = startLife + (endLife - startLife) * t;
        final pos = Offset(x, y);
        if ((pos - out.last.pos).distance >= 0.8) {
          out.add((pos: pos, life: life));
        }
      }
    }

    if ((input.last.pos - out.last.pos).distance >= 0.5) {
      out.add(input.last);
    } else {
      out[out.length - 1] = input.last;
    }

    return out;
  }

  /// Builds a single closed, seamless polygon whose half-width tapers smoothly
  /// from a sleek needle tail to a rounded glowing head.
  Path _buildTaperedRibbon(
    List<({Offset pos, double life})> pts, {
    required double maxHalfWidth,
    required double minHalfWidth,
    required double taperExponent,
  }) {
    final n = pts.length;
    final leftSide = <Offset>[];
    final rightSide = <Offset>[];

    Offset lastNormal = const Offset(0, 1);

    for (var i = 0; i < n; i++) {
      final Offset tangent;
      if (i == 0) {
        tangent = pts[1].pos - pts[0].pos;
      } else if (i == n - 1) {
        tangent = pts[n - 1].pos - pts[n - 2].pos;
      } else {
        tangent = pts[i + 1].pos - pts[i - 1].pos;
      }

      final len = tangent.distance;
      final normal = len > 1e-4
          ? Offset(-tangent.dy / len, tangent.dx / len)
          : lastNormal;
      lastNormal = normal;

      // Combine temporal decay (life) and spatial progression along the trail
      // so the tail always tapers cleanly to a sharp tip.
      final progress = n <= 1 ? 1.0 : i / (n - 1);
      final easedLife = Curves.easeOut.transform(pts[i].life);
      final combined = (easedLife * (0.15 + 0.85 * progress)).clamp(0.0, 1.0);
      final halfW = minHalfWidth +
          (maxHalfWidth - minHalfWidth) *
              math.pow(combined, taperExponent).toDouble();

      leftSide.add(pts[i].pos + normal * halfW);
      rightSide.add(pts[i].pos - normal * halfW);
    }

    final path = Path()..moveTo(leftSide.first.dx, leftSide.first.dy);
    for (var i = 1; i < n; i++) {
      path.lineTo(leftSide[i].dx, leftSide[i].dy);
    }

    // Smooth rounded cap at the laser head
    final headPos = pts.last.pos;
    final headLeft = leftSide.last;
    final headRight = rightSide.last;
    final headRadius = (headLeft - headPos).distance;
    if (headRadius > 0.2) {
      path.arcToPoint(
        headRight,
        radius: Radius.circular(headRadius),
        clockwise: false,
      );
    } else {
      path.lineTo(headRight.dx, headRight.dy);
    }

    for (var i = n - 2; i >= 0; i--) {
      path.lineTo(rightSide[i].dx, rightSide[i].dy);
    }
    path.close();
    return path;
  }

  void _paintTapPulse(Canvas canvas, Offset center, double life) {
    final eased = Curves.easeOutCubic.transform(life);
    final expansion = 1.0 - eased;

    final ambientPaint = Paint()
      ..color = const Color(0xFFFF1744)
          .withValues(alpha: (0.45 * eased).clamp(0.0, 1.0))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9.0);
    canvas.drawCircle(center, 10.0 + 8.0 * expansion, ambientPaint);

    final bodyPaint = Paint()
      ..color = const Color(0xFFFF243A)
          .withValues(alpha: (0.92 * eased).clamp(0.0, 1.0))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5);
    canvas.drawCircle(center, 5.0 * (0.5 + 0.5 * eased), bodyPaint);

    final corePaint = Paint()
      ..color = const Color(0xFFFFFFFF)
          .withValues(alpha: (0.96 * eased).clamp(0.0, 1.0));
    canvas.drawCircle(center, 2.2 * eased, corePaint);
  }

  void _paintLaserDot(Canvas canvas, Offset center, {required bool active}) {
    final ambientRadius = active ? 15.0 : 10.5;
    final bodyRadius = active ? 5.2 : 4.2;
    final coreRadius = active ? 2.4 : 1.9;

    // Wide ambient bloom
    final ambientGlow = Paint()
      ..color = const Color(0xFFFF1744).withValues(alpha: active ? 0.52 : 0.36)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, active ? 8.5 : 6.0);
    canvas.drawCircle(center, ambientRadius, ambientGlow);

    // Saturated laser core disc
    final body = Paint()
      ..color = const Color(0xFFFF1E38).withValues(alpha: active ? 0.96 : 0.88)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2);
    canvas.drawCircle(center, bodyRadius, body);

    // Crisp hot white specular center
    final hotCore = Paint()
      ..color = const Color(0xFFFFFFFF).withValues(alpha: active ? 0.98 : 0.92);
    canvas.drawCircle(center, coreRadius, hotCore);
  }

  double _lifeFor(double timestampMs) {
    final age = nowMs - timestampMs;
    if (age <= 0) return 1.0;
    return (1.0 - age / decayMs).clamp(0.0, 1.0);
  }

  @override
  bool shouldRepaint(covariant CanvasLaserPainter oldDelegate) {
    return oldDelegate.nowMs != nowMs ||
        oldDelegate.pointerPosition != pointerPosition ||
        oldDelegate.isDrawing != isDrawing ||
        oldDelegate.strokes.length != strokes.length ||
        oldDelegate.laserColor != laserColor;
  }
}
