import 'dart:ui' show ImageFilter;

// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy_material
    show Material, MaterialType;
import 'package:markdraw/markdraw.dart' as md show TextAlign;
import 'package:markdraw/markdraw.dart' hide TextAlign;
import 'package:material_ui/material_ui.dart' hide Element, SelectionOverlay;

import '../../../core/theme/slate_motion.dart';
import '../../../core/theme/slate_tokens.dart';
import '../../../core/utils/platform_utils.dart';
import '../../../core/widgets/m3e_connected_button_group.dart';
import '../slate_markdraw_controller.dart';
import 'whiteboard_group_icons.dart';

/// Native Chinese M3E floating property panel for the whiteboard canvas.
/// Replaces `markdraw`'s hardcoded English `PropertyPanel` with full feature
/// parity: colors + custom picker/eyedropper, fill/stroke/roughness/edges,
/// arrow types + start/end arrowheads, font family/size/alignment, opacity,
/// layer order, alignment/distribution, and element actions.
class WhiteboardPropertyPanel extends StatelessWidget {
  const WhiteboardPropertyPanel({
    super.key,
    required this.controller,
    this.canvasSize,
  });

  final SlateMarkdrawController controller;
  final Size? canvasSize;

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
    return switch (type) {
      ArrowType.sharp => '直线',
      ArrowType.round => '曲线',
      ArrowType.sharpElbow => '直角折线',
      ArrowType.roundElbow => '圆角折线',
    };
  }

  static String _arrowTypeIconKey(ArrowType type) {
    return switch (type) {
      ArrowType.sharp => 'sharp',
      ArrowType.round => 'round',
      ArrowType.sharpElbow => 'elbow',
      ArrowType.roundElbow => 'round-elbow',
    };
  }

  static String _arrowheadLabel(Arrowhead? arrowhead) {
    if (arrowhead == null) return '无';
    return switch (arrowhead) {
      Arrowhead.arrow => '箭头',
      Arrowhead.bar => '竖线',
      Arrowhead.dot => '圆点',
      Arrowhead.triangle => '实心三角',
      Arrowhead.triangleOutline => '空心三角',
      Arrowhead.circle => '实心圆',
      Arrowhead.circleOutline => '空心圆',
      Arrowhead.diamond => '实心菱形',
      Arrowhead.diamondOutline => '空心菱形',
      Arrowhead.crowfootOne => '一对一',
      Arrowhead.crowfootMany => '一对多',
      Arrowhead.crowfootOneOrMany => '一或多',
    };
  }

  static bool _toolHasText(ToolType type) => type == ToolType.text;

  static bool _toolHasLines(ToolType type) =>
      type == ToolType.line || type == ToolType.arrow;

  static bool _toolHasArrows(ToolType type) => type == ToolType.arrow;

  static bool _toolHasRoundness(ToolType type) =>
      type == ToolType.rectangle ||
      type == ToolType.diamond ||
      type == ToolType.line;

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
        startArrowheadNone: ds.startArrowhead == null,
        endArrowheadNone: ds.endArrowhead == null,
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

    final isLocked = style.locked == true;
    final imageOnly =
        elements.isNotEmpty && elements.every((e) => e is ImageElement);
    final textOnly = elements.isNotEmpty
        ? elements.every((e) => e is TextElement)
        : style.hasText;
    final showFullTextProps = elements.isNotEmpty
        ? style.hasText &&
            (!style.hasArrowBoundText ||
                style.hasShapeBoundText ||
                elements.whereType<TextElement>().isNotEmpty)
        : style.hasText;

    const panelRadius = BorderRadius.all(Radius.circular(20));
    final panelFill = tokens.floatingSurface.withValues(
      alpha: isDark ? 0.76 : 0.80,
    );
    final panelBorder = colorScheme.outlineVariant.withValues(
      alpha: isDark ? 0.42 : 0.65,
    );

    return RepaintBoundary(
      child: TextFieldTapRegion(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 236),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: panelRadius,
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: colorScheme.shadow.withValues(
                    alpha: isDark ? 0.34 : 0.10,
                  ),
                  blurRadius: 16,
                  offset: Offset.zero,
                  blurStyle: BlurStyle.outer,
                ),
                BoxShadow(
                  color: colorScheme.shadow.withValues(
                    alpha: isDark ? 0.16 : 0.05,
                  ),
                  blurRadius: 4,
                  offset: Offset.zero,
                  blurStyle: BlurStyle.outer,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: panelRadius,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: DecoratedBox(
                decoration: BoxDecoration(
                  color: panelFill,
                  borderRadius: panelRadius,
                  border: Border.all(color: panelBorder, width: 1),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: isEditingText
                        ? _buildTextEditingContent(
                            context,
                            style: style,
                            strokeSwatches: strokeSwatches,
                            showFullTextProps: showFullTextProps,
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              IgnorePointer(
                                ignoring: isLocked,
                                child: Opacity(
                                  opacity: isLocked ? 0.4 : 1.0,
                                  child: _buildStyleContent(
                                    context,
                                    style: style,
                                    strokeSwatches: strokeSwatches,
                                    imageOnly: imageOnly,
                                    textOnly: textOnly,
                                    showFullTextProps: showFullTextProps,
                                  ),
                                ),
                              ),
                              if (elements.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 12),
                                Divider(
                                  height: 1,
                                  color: colorScheme.outlineVariant
                                      .withValues(alpha: 0.45),
                                ),
                                const SizedBox(height: 10),
                                const _SectionLabel('图层顺序'),
                                const SizedBox(height: 6),
                                _buildLayerOrderRow(context),
                                if (elements.length >= 2) ...<Widget>[
                                  const SizedBox(height: 10),
                                  const _SectionLabel('对齐'),
                                  const SizedBox(height: 6),
                                  _buildAlignmentRow(context),
                                ],
                                if (elements.length >= 3) ...<Widget>[
                                  const SizedBox(height: 10),
                                  const _SectionLabel('等距分布'),
                                  const SizedBox(height: 6),
                                  _buildDistributeRow(context),
                                ],
                                const SizedBox(height: 10),
                                const _SectionLabel('操作'),
                                const SizedBox(height: 6),
                                _buildActionsRow(context, elements, isLocked),
                              ],
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildTextEditingContent(
    BuildContext context, {
    required ElementStyle style,
    required List<({String hex, String label})> strokeSwatches,
    required bool showFullTextProps,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SectionLabel('文字颜色'),
        const SizedBox(height: 6),
        _buildColorRow(
          context,
          swatches: strokeSwatches,
          selected: style.strokeColor,
          target: ColorPickerTarget.stroke,
          onSelect: (hex) => controller.applyStyleChange(
            ElementStyle(strokeColor: hex),
          ),
        ),
        if (showFullTextProps) ...<Widget>[
          const SizedBox(height: 12),
          const _SectionLabel('字体'),
          const SizedBox(height: 6),
          _buildFontFamilyRow(context, style.fontFamily),
        ],
        if (style.hasText) ...<Widget>[
          const SizedBox(height: 12),
          const _SectionLabel('字号'),
          const SizedBox(height: 6),
          _buildFontSizeRow(context, style.fontSize),
        ],
        if (showFullTextProps) ...<Widget>[
          const SizedBox(height: 12),
          const _SectionLabel('文字对齐'),
          const SizedBox(height: 6),
          _buildTextAlignSection(context, style.textAlign, style.verticalAlign),
        ],
        const SizedBox(height: 12),
        _buildOpacitySection(context, style.opacity),
      ],
    );
  }

  Widget _buildStyleContent(
    BuildContext context, {
    required ElementStyle style,
    required List<({String hex, String label})> strokeSwatches,
    required bool imageOnly,
    required bool textOnly,
    required bool showFullTextProps,
  }) {
    if (imageOnly) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _buildOpacitySection(context, style.opacity),
        ],
      );
    }

    final hasBgFill = style.backgroundColor != null &&
        style.backgroundColor != 'transparent';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SectionLabel(textOnly ? '文字颜色' : '描边颜色'),
        const SizedBox(height: 6),
        _buildColorRow(
          context,
          swatches: strokeSwatches,
          selected: style.strokeColor,
          target: ColorPickerTarget.stroke,
          onSelect: (hex) => controller.applyStyleChange(
            ElementStyle(strokeColor: hex),
          ),
        ),
        if (!textOnly && !style.hasLines) ...<Widget>[
          const SizedBox(height: 12),
          const _SectionLabel('背景填充'),
          const SizedBox(height: 6),
          _buildColorRow(
            context,
            swatches: _bgSwatches,
            selected: style.backgroundColor,
            target: ColorPickerTarget.background,
            onSelect: (hex) => controller.applyStyleChange(
              ElementStyle(backgroundColor: hex),
            ),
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
              M3EConnectedButtonItem<double>(value: 6.0, label: '特粗'),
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
          if (style.hasRoundness || style.canBreakPolygon) ...<Widget>[
            const SizedBox(height: 12),
            const _SectionLabel('边角'),
            const SizedBox(height: 6),
            _buildEdgesRow(context, style),
          ],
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
                    tooltip: _arrowTypeLabel(arrowType),
                    iconBuilder: (context, color) => CustomPaint(
                      size: const Size(18, 18),
                      painter: ArrowTypeIcon(
                        _arrowTypeIconKey(arrowType),
                        color: color,
                      ),
                    ),
                  ),
                )
                .toList(growable: false),
            selectedValue: style.arrowType,
            onSelected: (arrowType) {
              controller.pushHistory();
              controller.applyStyleChange(
                ElementStyle(
                  hasArrows: true,
                  arrowType: arrowType,
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          const _SectionLabel('起点箭头'),
          const SizedBox(height: 6),
          _buildArrowheadPicker(
            context,
            isStart: true,
            current: style.startArrowhead,
            isNone: style.startArrowheadNone,
            onSelect: (ah) {
              if (ah == null) {
                controller.applyStyleChange(
                  const ElementStyle(hasLines: true, startArrowheadNone: true),
                );
              } else {
                controller.applyStyleChange(
                  ElementStyle(hasLines: true, startArrowhead: ah),
                );
              }
            },
          ),
          const SizedBox(height: 10),
          const _SectionLabel('终点箭头'),
          const SizedBox(height: 6),
          _buildArrowheadPicker(
            context,
            isStart: false,
            current: style.endArrowhead,
            isNone: style.endArrowheadNone,
            onSelect: (ah) {
              if (ah == null) {
                controller.applyStyleChange(
                  const ElementStyle(hasLines: true, endArrowheadNone: true),
                );
              } else {
                controller.applyStyleChange(
                  ElementStyle(hasLines: true, endArrowhead: ah),
                );
              }
            },
          ),
        ],
        if (showFullTextProps) ...<Widget>[
          const SizedBox(height: 12),
          const _SectionLabel('字体'),
          const SizedBox(height: 6),
          _buildFontFamilyRow(context, style.fontFamily),
        ],
        if (style.hasText) ...<Widget>[
          const SizedBox(height: 12),
          const _SectionLabel('字号'),
          const SizedBox(height: 6),
          _buildFontSizeRow(context, style.fontSize),
        ],
        if (showFullTextProps) ...<Widget>[
          const SizedBox(height: 12),
          const _SectionLabel('文字对齐'),
          const SizedBox(height: 6),
          _buildTextAlignSection(context, style.textAlign, style.verticalAlign),
        ],
        const SizedBox(height: 12),
        _buildOpacitySection(context, style.opacity),
      ],
    );
  }

  Widget _buildColorRow(
    BuildContext context, {
    required List<({String hex, String label})> swatches,
    required String? selected,
    required ColorPickerTarget target,
    required ValueChanged<String> onSelect,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final isQuickPick =
        swatches.any((swatch) => _sameColor(selected, swatch.hex));
    final shouldAutoOpen = controller.pendingColorPicker == target;
    final hasValidCanvas =
        canvasSize != null && canvasSize!.width > 0 && canvasSize!.height > 0;

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        for (final swatch in swatches)
          _ColorDot(
            color: _parseHex(
              swatch.hex,
              swatch.hex == 'transparent'
                  ? Colors.transparent
                  : colorScheme.onSurface,
            ),
            tooltip: swatch.label,
            isTransparent: swatch.hex == 'transparent',
            isActive: _sameColor(selected, swatch.hex),
            onTap: () => onSelect(swatch.hex),
          ),
        Container(
          width: 1,
          height: 18,
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
        Tooltip(
          message: '自定义颜色',
          child: legacy_material.Material(
            type: legacy_material.MaterialType.transparency,
            child: ColorPickerButton(
              color: selected ?? '#1e1e1e',
              isActive: selected != null && !isQuickPick,
              onColorSelected: onSelect,
              onRenderScene:
                  hasValidCanvas ? controller.renderSceneImage : null,
              onSampleColor: controller.sampleColorFromImage,
              canvasSize: hasValidCanvas ? canvasSize : null,
              autoOpen: shouldAutoOpen,
              onAutoOpened: controller.clearPendingColorPicker,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEdgesRow(BuildContext context, ElementStyle style) {
    final isRound = style.roundness != null;
    final colorScheme = Theme.of(context).colorScheme;

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: <Widget>[
        if (style.hasRoundness) ...<Widget>[
          _PanelActionChip(
            isSelected: !isRound,
            tooltip: '直角',
            onTap: () => controller.applyStyleChange(
              const ElementStyle(hasRoundness: true),
            ),
            child: CustomPaint(
              size: const Size(18, 18),
              painter: RoundnessIcon(
                false,
                color: !isRound
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.onSurface,
              ),
            ),
          ),
          _PanelActionChip(
            isSelected: isRound,
            tooltip: '圆角',
            onTap: () {
              final elems = controller.selectedElements;
              if (elems.isNotEmpty) {
                controller.pushHistory();
                final results = <ToolResult>[];
                for (final e in elems) {
                  final r = (e is DiamondElement || e is LineElement)
                      ? const Roundness.proportional(value: 0)
                      : const Roundness.adaptive(value: 0);
                  results.add(UpdateElementResult(e.copyWith(roundness: r)));
                }
                controller.applyResult(
                  results.length == 1
                      ? results.first
                      : CompoundResult(results),
                );
              } else {
                controller.applyStyleChange(
                  const ElementStyle(
                    roundness: Roundness.adaptive(value: 0),
                    hasRoundness: true,
                  ),
                );
              }
            },
            child: CustomPaint(
              size: const Size(18, 18),
              painter: RoundnessIcon(
                true,
                color: isRound
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.onSurface,
              ),
            ),
          ),
        ],
        if (style.canBreakPolygon)
          _PanelActionChip(
            isSelected: true,
            tooltip: '拆分多边形',
            onTap: () {
              final elems = controller.selectedElements;
              if (elems.isEmpty) return;
              controller.pushHistory();
              final result = PropertyPanelState.applyStyle(
                elems,
                const ElementStyle(canBreakPolygon: true),
              );
              controller.applyResult(result);
            },
            child: const Icon(Icons.hexagon_outlined, size: 17),
          ),
      ],
    );
  }

  Widget _buildArrowheadPicker(
    BuildContext context, {
    required bool isStart,
    required Arrowhead? current,
    required bool isNone,
    required ValueChanged<Arrowhead?> onSelect,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: <Widget>[
        _PanelActionChip(
          isSelected: isNone,
          tooltip: _arrowheadLabel(null),
          onTap: () => onSelect(null),
          child: CustomPaint(
            size: const Size(18, 18),
            painter: ArrowheadIcon(
              null,
              isStart: isStart,
              color: isNone
                  ? colorScheme.onPrimaryContainer
                  : colorScheme.onSurface,
            ),
          ),
        ),
        for (final ah in Arrowhead.values)
          _PanelActionChip(
            isSelected: current == ah,
            tooltip: _arrowheadLabel(ah),
            onTap: () => onSelect(ah),
            child: CustomPaint(
              size: const Size(18, 18),
              painter: ArrowheadIcon(
                ah,
                isStart: isStart,
                color: current == ah
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.onSurface,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildFontFamilyRow(BuildContext context, String? current) {
    final currentCategory = FontResolver.categoryOf(
      current ?? FontResolver.defaultFontFamily,
    );
    final colorScheme = Theme.of(context).colorScheme;

    return Builder(
      builder: (innerContext) => _AutoOpenFontPicker(
        controller: controller,
        onAutoOpen: () => _showFontPickerOverlay(innerContext, current),
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            _PanelActionChip(
              isSelected: categoryMatches(
                currentCategory,
                FontCategory.handDrawn,
              ),
              tooltip: '手写体',
              onTap: () => controller.applyStyleChange(
                ElementStyle(
                  hasText: true,
                  fontFamily:
                      FontResolver.defaultForCategory[FontCategory.handDrawn],
                ),
              ),
              child: Text(
                'A',
                style: FontResolver.resolve(
                  'Excalifont',
                  baseStyle: const TextStyle(fontSize: 15),
                ),
              ),
            ),
            _PanelActionChip(
              isSelected: categoryMatches(currentCategory, FontCategory.normal),
              tooltip: '标准体',
              onTap: () => controller.applyStyleChange(
                ElementStyle(
                  hasText: true,
                  fontFamily:
                      FontResolver.defaultForCategory[FontCategory.normal],
                ),
              ),
              child: const Text('Aa', style: TextStyle(fontSize: 12)),
            ),
            _PanelActionChip(
              isSelected: categoryMatches(currentCategory, FontCategory.code),
              tooltip: '等宽代码体',
              onTap: () => controller.applyStyleChange(
                ElementStyle(
                  hasText: true,
                  fontFamily:
                      FontResolver.defaultForCategory[FontCategory.code],
                ),
              ),
              child: const Text(
                '{}',
                style: TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
            ),
            Container(
              width: 1,
              height: 18,
              color: colorScheme.outlineVariant.withValues(alpha: 0.6),
            ),
            _PanelActionChip(
              isSelected: controller.fontPickerOpen,
              tooltip: '更多字体 (⇧+F)',
              onTap: () => _showFontPickerOverlay(innerContext, current),
              child: const Icon(Icons.more_horiz_rounded, size: 17),
            ),
          ],
        ),
      ),
    );
  }

  bool categoryMatches(FontCategory current, FontCategory target) =>
      current == target && !controller.fontPickerOpen;

  void _showFontPickerOverlay(BuildContext context, String? current) {
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    final offset = renderBox.localToGlobal(Offset.zero);
    final overlay = Overlay.of(context);

    final wasEditing = controller.editingTextElementId != null;
    final savedSelection = wasEditing
        ? controller.editableTextKey.currentState?.textEditingValue.selection
        : null;
    if (wasEditing) controller.suppressFocusCommit = true;

    controller.fontPickerOpen = true;

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => FontPickerOverlay(
        anchor: offset,
        currentFont: current ?? FontResolver.defaultFontFamily,
        sceneFonts: controller.getSceneFontFamilies(),
        onSelect: (font) {
          entry.remove();
          controller.fontPickerOpen = false;
          controller.applyStyleChange(
            ElementStyle(hasText: true, fontFamily: font),
          );
          controller.restoreTextFocus(wasEditing, savedSelection);
        },
        onDismiss: () {
          entry.remove();
          controller.fontPickerOpen = false;
          controller.restoreTextFocus(wasEditing, savedSelection);
        },
      ),
    );
    overlay.insert(entry);
  }

  Widget _buildFontSizeRow(BuildContext context, double? current) {
    const presetSizes = <double>[16.0, 20.0, 28.0, 36.0];
    final isPreset = current != null && presetSizes.contains(current);
    final displaySize = current != null ? '${current.round()}' : '自定义';

    return Row(
      children: <Widget>[
        Expanded(
          child: M3EConnectedButtonGroup<double>(
            items: const <M3EConnectedButtonItem<double>>[
              M3EConnectedButtonItem<double>(value: 16.0, label: '小'),
              M3EConnectedButtonItem<double>(value: 20.0, label: '中'),
              M3EConnectedButtonItem<double>(value: 28.0, label: '大'),
              M3EConnectedButtonItem<double>(value: 36.0, label: '特大'),
            ],
            selectedValue: current,
            onSelected: (fontSize) => controller.applyStyleChange(
              ElementStyle(hasText: true, fontSize: fontSize),
            ),
          ),
        ),
        const SizedBox(width: 6),
        _PanelActionChip(
          isSelected: current != null && !isPreset,
          tooltip: '自定义字号 (4–200)',
          width: 38,
          onTap: () => _showCustomFontSizeDialog(context, current),
          child: Text(
            displaySize,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  void _showCustomFontSizeDialog(BuildContext context, double? current) {
    final wasEditing = controller.editingTextElementId != null;
    final savedSelection = wasEditing
        ? controller.editableTextKey.currentState?.textEditingValue.selection
        : null;
    if (wasEditing) controller.suppressFocusCommit = true;

    final sizeController = TextEditingController(
      text: current != null ? current.round().toString() : '',
    );

    void submit(BuildContext dialogContext, String raw) {
      final parsed = double.tryParse(raw.trim());
      if (parsed != null) {
        controller.applyStyleChange(
          ElementStyle(hasText: true, fontSize: parsed.clamp(4.0, 200.0)),
        );
      }
      Navigator.of(dialogContext).pop();
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('自定义字号'),
        content: TextField(
          controller: sizeController,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '字号',
            hintText: '4 – 200',
            isDense: true,
          ),
          onSubmitted: (value) => submit(ctx, value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => submit(ctx, sizeController.text),
            child: const Text('应用'),
          ),
        ],
      ),
    ).then((_) {
      sizeController.dispose();
      controller.restoreTextFocus(wasEditing, savedSelection);
    });
  }

  Widget _buildTextAlignSection(
    BuildContext context,
    md.TextAlign? hCurrent,
    VerticalAlign? vCurrent,
  ) {
    const hItems = <(md.TextAlign, IconData, String)>[
      (md.TextAlign.left, Icons.format_align_left_rounded, '左对齐'),
      (md.TextAlign.center, Icons.format_align_center_rounded, '水平居中'),
      (md.TextAlign.right, Icons.format_align_right_rounded, '右对齐'),
    ];
    const vItems = <(VerticalAlign, IconData, String)>[
      (VerticalAlign.top, Icons.vertical_align_top_rounded, '顶部对齐'),
      (VerticalAlign.middle, Icons.vertical_align_center_rounded, '垂直居中'),
      (VerticalAlign.bottom, Icons.vertical_align_bottom_rounded, '底部对齐'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 6,
          children: <Widget>[
            for (final (align, icon, tip) in hItems)
              _PanelActionChip(
                isSelected: hCurrent == align,
                tooltip: tip,
                onTap: () => controller.applyStyleChange(
                  ElementStyle(hasText: true, textAlign: align),
                ),
                child: Icon(icon, size: 17),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: <Widget>[
            for (final (align, icon, tip) in vItems)
              _PanelActionChip(
                isSelected: vCurrent == align,
                tooltip: tip,
                onTap: () => controller.applyStyleChange(
                  ElementStyle(hasText: true, verticalAlign: align),
                ),
                child: Icon(icon, size: 17),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildOpacitySection(BuildContext context, double? opacity) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentOpacity = (opacity ?? 1.0).clamp(0.1, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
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
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            tickMarkShape: const RoundSliderTickMarkShape(tickMarkRadius: 1.5),
            activeTrackColor: colorScheme.primary,
            inactiveTrackColor: isDark
                ? colorScheme.surfaceContainerHighest
                : colorScheme.secondaryContainer,
            thumbColor: colorScheme.primary,
            activeTickMarkColor: colorScheme.onPrimary.withValues(alpha: 0.55),
            inactiveTickMarkColor:
                colorScheme.onSecondaryContainer.withValues(alpha: 0.4),
          ),
          child: Slider(
            // ignore: deprecated_member_use
            year2023: false,
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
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
    );
  }

  Widget _buildLayerOrderRow(BuildContext context) {
    final mod = PlatformUtils.primaryModifierLabel;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: <Widget>[
        _PanelActionChip(
          tooltip: '置于底层 ($mod+⇧+[)',
          onTap: controller.sendToBackSelected,
          child: const Icon(Icons.vertical_align_bottom_rounded, size: 17),
        ),
        _PanelActionChip(
          tooltip: '下移一层 ($mod+[)',
          onTap: controller.sendBackwardSelected,
          child: const Icon(Icons.arrow_downward_rounded, size: 17),
        ),
        _PanelActionChip(
          tooltip: '上移一层 ($mod+])',
          onTap: controller.bringForwardSelected,
          child: const Icon(Icons.arrow_upward_rounded, size: 17),
        ),
        _PanelActionChip(
          tooltip: '置于顶层 ($mod+⇧+])',
          onTap: controller.bringToFrontSelected,
          child: const Icon(Icons.vertical_align_top_rounded, size: 17),
        ),
      ],
    );
  }

  Widget _buildAlignmentRow(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: <Widget>[
        _PanelActionChip(
          tooltip: '左对齐',
          onTap: () => controller.alignSelected(AlignmentUtils.alignLeft),
          child: const Icon(Icons.align_horizontal_left_rounded, size: 17),
        ),
        _PanelActionChip(
          tooltip: '水平居中',
          onTap: () => controller.alignSelected(AlignmentUtils.alignCenterH),
          child: const Icon(Icons.align_horizontal_center_rounded, size: 17),
        ),
        _PanelActionChip(
          tooltip: '右对齐',
          onTap: () => controller.alignSelected(AlignmentUtils.alignRight),
          child: const Icon(Icons.align_horizontal_right_rounded, size: 17),
        ),
        _PanelActionChip(
          tooltip: '顶对齐',
          onTap: () => controller.alignSelected(AlignmentUtils.alignTop),
          child: const Icon(Icons.align_vertical_top_rounded, size: 17),
        ),
        _PanelActionChip(
          tooltip: '垂直居中',
          onTap: () => controller.alignSelected(AlignmentUtils.alignCenterV),
          child: const Icon(Icons.align_vertical_center_rounded, size: 17),
        ),
        _PanelActionChip(
          tooltip: '底对齐',
          onTap: () => controller.alignSelected(AlignmentUtils.alignBottom),
          child: const Icon(Icons.align_vertical_bottom_rounded, size: 17),
        ),
      ],
    );
  }

  Widget _buildDistributeRow(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: <Widget>[
        _PanelActionChip(
          tooltip: '水平等距分布',
          onTap: () => controller.alignSelected(AlignmentUtils.distributeH),
          child: const Icon(Icons.horizontal_distribute_rounded, size: 17),
        ),
        _PanelActionChip(
          tooltip: '垂直等距分布',
          onTap: () => controller.alignSelected(AlignmentUtils.distributeV),
          child: const Icon(Icons.vertical_distribute_rounded, size: 17),
        ),
      ],
    );
  }

  Widget _buildActionsRow(
    BuildContext context,
    List<Element> elements,
    bool isLocked,
  ) {
    final mod = PlatformUtils.primaryModifierLabel;
    final hasGroup = elements.any((e) => e.groupIds.isNotEmpty);
    final isSingle = elements.length == 1;
    final canEditLinear = controller.canEditLinearSelected;
    final colorScheme = Theme.of(context).colorScheme;

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: <Widget>[
        _PanelActionChip(
          tooltip: '复制副本 ($mod+D)',
          onTap: controller.duplicateSelected,
          child: const Icon(Icons.copy_rounded, size: 17),
        ),
        if (elements.length >= 2)
          _PanelActionChip(
            tooltip: '编组 ($mod+G)',
            onTap: controller.groupSelected,
            child: const WhiteboardGroupIcon(size: 17),
          ),
        if (hasGroup)
          _PanelActionChip(
            tooltip: '取消编组 ($mod+⇧+G)',
            onTap: controller.ungroupSelected,
            child: const WhiteboardUngroupIcon(size: 17),
          ),
        if (isSingle)
          _PanelActionChip(
            isSelected: elements.first.link != null,
            tooltip: '编辑超链接 ($mod+K)',
            onTap: controller.openLinkEditor,
            child: const Icon(Icons.link_rounded, size: 17),
          ),
        if (canEditLinear)
          _PanelActionChip(
            isSelected: controller.isEditingLinear,
            tooltip: elements.first is ArrowElement ? '编辑箭头路径' : '编辑线条路径',
            onTap: () {
              controller.isEditingLinear = !controller.isEditingLinear;
            },
            child: const Icon(Icons.timeline_rounded, size: 17),
          ),
        _PanelActionChip(
          isSelected: isLocked,
          tooltip: isLocked ? '解锁 ($mod+⇧+L)' : '锁定 ($mod+⇧+L)',
          onTap: controller.toggleLockSelected,
          child: Icon(
            isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
            size: 17,
          ),
        ),
        _PanelActionChip(
          tooltip: '删除 (Delete)',
          onTap: controller.deleteSelected,
          foregroundColor: colorScheme.error,
          child: Icon(
            Icons.delete_outline_rounded,
            size: 17,
            color: colorScheme.error,
          ),
        ),
      ],
    );
  }
}

class _AutoOpenFontPicker extends StatefulWidget {
  const _AutoOpenFontPicker({
    required this.controller,
    required this.onAutoOpen,
    required this.child,
  });

  final MarkdrawController controller;
  final VoidCallback onAutoOpen;
  final Widget child;

  @override
  State<_AutoOpenFontPicker> createState() => _AutoOpenFontPickerState();
}

class _AutoOpenFontPickerState extends State<_AutoOpenFontPicker> {
  @override
  void initState() {
    super.initState();
    _maybeAutoOpen();
  }

  @override
  void didUpdateWidget(_AutoOpenFontPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeAutoOpen();
  }

  void _maybeAutoOpen() {
    if (widget.controller.pendingColorPicker == ColorPickerTarget.font &&
        !widget.controller.fontPickerOpen) {
      widget.controller.clearPendingColorPicker();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onAutoOpen();
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _PanelActionChip extends StatelessWidget {
  const _PanelActionChip({
    required this.tooltip,
    required this.onTap,
    required this.child,
    this.isSelected = false,
    this.width = 30,
    this.foregroundColor,
  });

  final String tooltip;
  final VoidCallback onTap;
  final Widget child;
  final bool isSelected;
  final double width;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bg = isSelected
        ? colorScheme.primaryContainer
        : colorScheme.surfaceContainerHighest.withValues(alpha: 0.55);
    final fg = foregroundColor ??
        (isSelected ? colorScheme.onPrimaryContainer : colorScheme.onSurface);

    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: width,
            height: 30,
            child: IconTheme(
              data: IconThemeData(color: fg, size: 17),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: fg),
                child: Center(child: child),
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
        : (_hovered
            ? colorScheme.primary.withValues(alpha: 0.72)
            : colorScheme.outlineVariant);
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
            hoverColor:
                stateLayerColor.withValues(alpha: isDarkSwatch ? 0.18 : 0.10),
            highlightColor:
                stateLayerColor.withValues(alpha: isDarkSwatch ? 0.24 : 0.14),
            splashColor:
                stateLayerColor.withValues(alpha: isDarkSwatch ? 0.28 : 0.16),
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
