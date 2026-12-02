import 'package:markdraw/markdraw.dart' hide TextAlign;
import 'package:material_ui/material_ui.dart' hide Element, SelectionOverlay;

import '../../../core/theme/slate_motion.dart';
import '../../../core/theme/slate_tokens.dart';
import '../../../core/widgets/m3e_connected_button_group.dart';

/// Native Chinese M3E floating property panel for the whiteboard canvas.
/// Replaces `markdraw`'s hardcoded English `PropertyPanel` while syncing live
/// with [MarkdrawController] via `applyStyleChange`.
class WhiteboardPropertyPanel extends StatelessWidget {
  const WhiteboardPropertyPanel({
    super.key,
    required this.controller,
  });

  final MarkdrawController controller;

  static const List<({String hex, String label})> _lightStrokeSwatches =
      <({String hex, String label})>[
    (hex: '#1e1e1e', label: '深黑'),
    (hex: '#2563eb', label: '科技蓝'),
    (hex: '#059669', label: '翠绿'),
    (hex: '#d97706', label: '琥珀'),
    (hex: '#e11d48', label: '玫红'),
    (hex: '#7c3aed', label: '紫罗兰'),
  ];

  static const List<({String hex, String label})> _darkStrokeSwatches =
      <({String hex, String label})>[
    (hex: '#f1f5f9', label: '亮白'),
    (hex: '#60a5fa', label: '科技蓝'),
    (hex: '#34d399', label: '翠绿'),
    (hex: '#fbbf24', label: '琥珀'),
    (hex: '#fb7185', label: '玫红'),
    (hex: '#a78bfa', label: '紫罗兰'),
  ];

  static const List<({String hex, String label})> _bgSwatches =
      <({String hex, String label})>[
    (hex: 'transparent', label: '无填充'),
    (hex: '#dbeafe', label: '浅蓝'),
    (hex: '#dcfce7', label: '浅绿'),
    (hex: '#fef3c7', label: '浅黄'),
    (hex: '#fce7f3', label: '浅粉'),
    (hex: '#ede9fe', label: '浅紫'),
  ];

  static Color _parseHex(String? raw, Color fallback) {
    if (raw == null || raw.isEmpty || raw == 'transparent') {
      return Colors.transparent;
    }
    final cleaned = raw.trim().replaceFirst('#', '');
    if (cleaned.length == 6) {
      final value = int.tryParse('FF$cleaned', radix: 16);
      if (value != null) return Color(value);
    } else if (cleaned.length == 8) {
      final value = int.tryParse(cleaned, radix: 16);
      if (value != null) return Color(value);
    }
    return fallback;
  }

  static bool _sameColor(String? a, String b) {
    if (a == null) return false;
    return a.trim().toLowerCase() == b.trim().toLowerCase();
  }

  static String _strokeStyleLabel(StrokeStyle style) {
    return switch (style.name) {
      'solid' => '实线',
      'dashed' => '虚线',
      'dotted' => '点线',
      _ => style.name,
    };
  }

  static String _fillStyleLabel(FillStyle style) {
    return switch (style.name) {
      'hachure' => '斜线',
      'crossHatch' => '网格',
      'solid' => '实心',
      'zigzag' => '锯齿',
      _ => style.name,
    };
  }

  static String _fillStyleIconKey(FillStyle style) {
    return switch (style.name) {
      'crossHatch' => 'cross-hatch',
      _ => style.name,
    };
  }

  static String _arrowTypeLabel(ArrowType type) {
    return switch (type.name) {
      'sharp' => '直线',
      'round' || 'curved' => '曲线',
      'elbow' => '折线',
      _ => type.name,
    };
  }

  static bool _toolHasText(ToolType type) => type == ToolType.text;

  static bool _toolHasLines(ToolType type) =>
      type == ToolType.line || type == ToolType.arrow;

  static bool _toolHasArrows(ToolType type) => type == ToolType.arrow;

  static bool _toolHasRoundness(ToolType type) =>
      type == ToolType.rectangle || type == ToolType.diamond;

  ElementStyle? _resolveActiveStyle({
    required bool isEditingText,
  }) {
    final elements = controller.selectedElements;
    if (elements.isNotEmpty) {
      final boundText = <TextElement>[];
      for (final e in elements) {
        final bt = controller.editorState.scene.findBoundText(e.id);
        if (bt != null) boundText.add(bt);
      }
      var style = PropertyPanelState.fromElements(
        elements,
        boundTextElements: boundText,
      );
      if (isEditingText && boundText.length == 1) {
        style = style.copyWith(strokeColor: boundText.first.strokeColor);
      }
      return style;
    }

    if (controller.isCreationTool) {
      final ds = controller.defaultStyle;
      final activeTool = controller.editorState.activeToolType;
      return ElementStyle(
        strokeColor: ds.strokeColor,
        backgroundColor: ds.backgroundColor,
        strokeWidth: ds.strokeWidth,
        strokeStyle: ds.strokeStyle,
        fillStyle: ds.fillStyle,
        roughness: ds.roughness,
        opacity: ds.opacity,
        fontSize: ds.fontSize,
        fontFamily: ds.fontFamily,
        textAlign: ds.textAlign,
        verticalAlign: ds.verticalAlign,
        startArrowhead: ds.startArrowhead,
        endArrowhead: ds.endArrowhead,
        arrowType: ds.arrowType,
        roundness: ds.roundness,
        hasText: _toolHasText(activeTool),
        hasLines: _toolHasLines(activeTool),
        hasArrows: _toolHasArrows(activeTool),
        hasRoundness: _toolHasRoundness(activeTool),
      );
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final strokeSwatches =
        isDark ? _darkStrokeSwatches : _lightStrokeSwatches;

    final elements = controller.selectedElements;
    final isEditingText = controller.editingTextElementId != null;
    final style = _resolveActiveStyle(isEditingText: isEditingText);
    if (style == null) {
      return const SizedBox.shrink();
    }

    final textOnly = elements.isNotEmpty
        ? elements.every((e) => e is TextElement)
        : style.hasText;
    final showTextProps = elements.isNotEmpty
        ? style.hasText &&
            (!style.hasArrowBoundText ||
                style.hasShapeBoundText ||
                elements.whereType<TextElement>().isNotEmpty)
        : style.hasText;
    final currentOpacity = (style.opacity ?? 1.0).clamp(0.1, 1.0);
    final hasBgFill = style.backgroundColor != null &&
        style.backgroundColor != 'transparent';

    return TextFieldTapRegion(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 220),
        child: Material(
          color: tokens.floatingSurface,
          elevation: 3,
          shadowColor:
              colorScheme.shadow.withValues(alpha: isDark ? 0.36 : 0.12),
          borderRadius: BorderRadius.circular(16),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _SectionLabel(textOnly ? '文字颜色' : '描边颜色'),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: strokeSwatches.map((swatch) {
                      final active = _sameColor(style.strokeColor, swatch.hex);
                      return _ColorDot(
                        color: _parseHex(swatch.hex, colorScheme.onSurface),
                        tooltip: swatch.label,
                        isActive: active,
                        onTap: () => controller.applyStyleChange(
                          ElementStyle(strokeColor: swatch.hex),
                        ),
                      );
                    }).toList(growable: false),
                  ),

                  if (!textOnly && !style.hasLines) ...<Widget>[
                    const SizedBox(height: 12),
                    const _SectionLabel('背景填充'),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _bgSwatches.map((swatch) {
                        final active =
                            _sameColor(style.backgroundColor, swatch.hex);
                        return _ColorDot(
                          color: _parseHex(swatch.hex, Colors.transparent),
                          tooltip: swatch.label,
                          isTransparent: swatch.hex == 'transparent',
                          isActive: active,
                          onTap: () => controller.applyStyleChange(
                            ElementStyle(backgroundColor: swatch.hex),
                          ),
                        );
                      }).toList(growable: false),
                    ),
                  ],

                  if (!textOnly && !style.hasLines && hasBgFill) ...<Widget>[
                    const SizedBox(height: 12),
                    const _SectionLabel('填充样式'),
                    const SizedBox(height: 6),
                    M3EConnectedButtonGroup<FillStyle>(
                      items: FillStyle.values
                          .map(
                            (fill) => M3EConnectedButtonItem<FillStyle>(
                              value: fill,
                              tooltip: _fillStyleLabel(fill),
                              iconBuilder: (context, color) => CustomPaint(
                                size: const Size(18, 18),
                                painter: fill == FillStyle.zigzag
                                    ? _ZigZagFillStyleIconPainter(color: color)
                                    : FillStyleIcon(
                                        _fillStyleIconKey(fill),
                                        color: color,
                                      ),
                              ),
                            ),
                          )
                          .toList(growable: false),
                      selectedValue: style.fillStyle,
                      onSelected: (fill) => controller.applyStyleChange(
                        ElementStyle(fillStyle: fill),
                      ),
                    ),
                  ],

                  if (!textOnly) ...<Widget>[
                    const SizedBox(height: 12),
                    const _SectionLabel('描边粗细'),
                    const SizedBox(height: 6),
                    M3EConnectedButtonGroup<double>(
                      items: const <M3EConnectedButtonItem<double>>[
                        M3EConnectedButtonItem<double>(value: 1.0, label: '细'),
                        M3EConnectedButtonItem<double>(value: 2.0, label: '中'),
                        M3EConnectedButtonItem<double>(value: 4.0, label: '粗'),
                      ],
                      selectedValue: style.strokeWidth,
                      onSelected: (width) => controller.applyStyleChange(
                        ElementStyle(strokeWidth: width),
                      ),
                    ),

                    const SizedBox(height: 12),
                    const _SectionLabel('线条样式'),
                    const SizedBox(height: 6),
                    M3EConnectedButtonGroup<StrokeStyle>(
                      items: StrokeStyle.values
                          .map(
                            (st) => M3EConnectedButtonItem<StrokeStyle>(
                              value: st,
                              label: _strokeStyleLabel(st),
                            ),
                          )
                          .toList(growable: false),
                      selectedValue: style.strokeStyle,
                      onSelected: (st) => controller.applyStyleChange(
                        ElementStyle(strokeStyle: st),
                      ),
                    ),

                    const SizedBox(height: 12),
                    const _SectionLabel('手绘风格'),
                    const SizedBox(height: 6),
                    M3EConnectedButtonGroup<double>(
                      items: const <M3EConnectedButtonItem<double>>[
                        M3EConnectedButtonItem<double>(value: 0.0, label: '规整'),
                        M3EConnectedButtonItem<double>(value: 1.0, label: '手绘'),
                        M3EConnectedButtonItem<double>(value: 2.0, label: '粗犷'),
                      ],
                      selectedValue: style.roughness,
                      onSelected: (roughness) => controller.applyStyleChange(
                        ElementStyle(roughness: roughness),
                      ),
                    ),
                  ],

                  if (style.hasArrows) ...<Widget>[
                    const SizedBox(height: 12),
                    const _SectionLabel('箭头类型'),
                    const SizedBox(height: 6),
                    M3EConnectedButtonGroup<ArrowType>(
                      items: ArrowType.values
                          .map(
                            (arrowType) => M3EConnectedButtonItem<ArrowType>(
                              value: arrowType,
                              label: _arrowTypeLabel(arrowType),
                            ),
                          )
                          .toList(growable: false),
                      selectedValue: style.arrowType,
                      onSelected: (arrowType) => controller.applyStyleChange(
                        ElementStyle(
                          hasArrows: true,
                          arrowType: arrowType,
                        ),
                      ),
                    ),
                  ],

                  if (showTextProps) ...<Widget>[
                    const SizedBox(height: 12),
                    const _SectionLabel('字号'),
                    const SizedBox(height: 6),
                    M3EConnectedButtonGroup<double>(
                      items: const <M3EConnectedButtonItem<double>>[
                        M3EConnectedButtonItem<double>(value: 16.0, label: '小'),
                        M3EConnectedButtonItem<double>(value: 20.0, label: '中'),
                        M3EConnectedButtonItem<double>(value: 28.0, label: '大'),
                        M3EConnectedButtonItem<double>(value: 36.0, label: '特大'),
                      ],
                      selectedValue: style.fontSize,
                      onSelected: (fontSize) => controller.applyStyleChange(
                        ElementStyle(fontSize: fontSize),
                      ),
                    ),
                  ],

                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      const Expanded(child: _SectionLabel('不透明度')),
                      Text(
                        '${(currentOpacity * 100).round()}%',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      // ignore: deprecated_member_use
                      year2023: false,
                      trackHeight: 12,
                      trackGap: 5,
                      trackShape: const GappedSliderTrackShape(),
                      thumbShape: const HandleThumbShape(),
                      thumbSize: WidgetStateProperty.resolveWith<Size>(
                        (states) {
                          if (states.contains(WidgetState.pressed) ||
                              states.contains(WidgetState.dragged) ||
                              states.contains(WidgetState.focused)) {
                            return const Size(2.0, 26.0);
                          }
                          return const Size(4.0, 26.0);
                        },
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 14,
                      ),
                      tickMarkShape: const RoundSliderTickMarkShape(
                        tickMarkRadius: 1.5,
                      ),
                      activeTrackColor: colorScheme.primary,
                      inactiveTrackColor: isDark
                          ? colorScheme.surfaceContainerHighest
                          : colorScheme.secondaryContainer,
                      thumbColor: colorScheme.primary,
                      activeTickMarkColor:
                          colorScheme.onPrimary.withValues(alpha: 0.55),
                      inactiveTickMarkColor:
                          colorScheme.onSecondaryContainer.withValues(alpha: 0.4),
                    ),
                    child: Slider(
                      // ignore: deprecated_member_use
                      year2023: false,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 6,
                      ),
                      value: currentOpacity,
                      min: 0.1,
                      max: 1.0,
                      divisions: 9,
                      label: '${(currentOpacity * 100).round()}%',
                      onChanged: (value) => controller.applyStyleChange(
                        ElementStyle(opacity: value),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
    );
  }
}

class _ZigZagFillStyleIconPainter extends CustomPainter {
  const _ZigZagFillStyleIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 18.0;
    final sy = size.height / 18.0;

    canvas.save();
    canvas.scale(sx, sy);

    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.05
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Subtle hand-drawn outer box matching the 12x12 inner frame (3..15)
    final boxPath = Path()
      ..moveTo(3.1, 3.2)
      ..quadraticBezierTo(9.0, 2.9, 14.9, 3.1)
      ..quadraticBezierTo(15.1, 9.0, 14.8, 14.9)
      ..quadraticBezierTo(9.0, 15.1, 3.1, 14.8)
      ..quadraticBezierTo(2.9, 9.0, 3.1, 3.2)
      ..close();
    canvas.drawPath(boxPath, strokePaint);

    // Continuous diagonal hand-drawn zigzag stroke clipped inside the box
    canvas.save();
    canvas.clipRect(const Rect.fromLTWH(3.2, 3.2, 11.6, 11.6));
    final zigzagPath = Path()
      ..moveTo(3.8, 7.5)
      ..quadraticBezierTo(5.7, 5.5, 7.6, 3.8)
      ..quadraticBezierTo(5.8, 7.9, 4.0, 12.1)
      ..quadraticBezierTo(8.0, 8.1, 12.1, 3.9)
      ..quadraticBezierTo(9.6, 8.8, 7.0, 13.9)
      ..quadraticBezierTo(10.6, 10.7, 14.2, 7.6)
      ..quadraticBezierTo(12.8, 10.9, 11.4, 14.1);
    canvas.drawPath(zigzagPath, strokePaint);
    canvas.restore();

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ZigZagFillStyleIconPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}

class _ColorDot extends StatefulWidget {
  const _ColorDot({
    required this.color,
    required this.tooltip,
    required this.isActive,
    required this.onTap,
    this.isTransparent = false,
  });

  final Color color;
  final String tooltip;
  final bool isActive;
  final VoidCallback onTap;
  final bool isTransparent;

  @override
  State<_ColorDot> createState() => _ColorDotState();
}

class _ColorDotState extends State<_ColorDot> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final duration = SlateMotion.resolveDuration(
      context,
      duration: SlateMotion.fastDuration,
    );
    final fillColor = widget.isTransparent ? colorScheme.surface : widget.color;
    final isDarkSwatch = fillColor.computeLuminance() < 0.35;
    final stateLayerColor = isDarkSwatch ? Colors.white : colorScheme.onSurface;
    final borderColor = widget.isActive
        ? colorScheme.primary
        : (_hovered ? colorScheme.primary.withValues(alpha: 0.72) : colorScheme.outlineVariant);
    final borderWidth = widget.isActive ? 2.2 : (_hovered ? 1.6 : 1.0);

    return Tooltip(
      message: widget.tooltip,
      child: AnimatedScale(
        scale: _hovered ? 1.12 : 1.0,
        duration: duration,
        curve: SlateMotion.spatialCurve,
        child: Material(
          color: fillColor,
          animationDuration: duration,
          shape: CircleBorder(
            side: BorderSide(color: borderColor, width: borderWidth),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            onHover: (hovered) {
              if (_hovered != hovered) {
                setState(() => _hovered = hovered);
              }
            },
            mouseCursor: SystemMouseCursors.click,
            customBorder: const CircleBorder(),
            hoverColor: stateLayerColor.withValues(alpha: isDarkSwatch ? 0.18 : 0.10),
            highlightColor: stateLayerColor.withValues(alpha: isDarkSwatch ? 0.24 : 0.14),
            splashColor: stateLayerColor.withValues(alpha: isDarkSwatch ? 0.28 : 0.16),
            child: SizedBox(
              width: 24,
              height: 24,
              child: widget.isTransparent
                  ? Icon(
                      Icons.block_rounded,
                      size: 13,
                      color: colorScheme.onSurfaceVariant,
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
