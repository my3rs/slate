import 'package:material_ui/material_ui.dart';
import 'package:mind_map_flutter/mind_map_flutter.dart';

import '../../../core/theme/slate_motion.dart';
import '../../../core/theme/slate_tokens.dart';

/// Curated MindMap theme presets for Slate.
class MindMapStylePresets {
  const MindMapStylePresets._();

  static final MindMapTheme techBlue = MindMapTheme(
    name: 'tech_blue',
    palette: const <Color>[
      Color(0xFF2563EB),
      Color(0xFF0284C7),
      Color(0xFF0D9488),
      Color(0xFF4F46E5),
      Color(0xFF7C3AED),
      Color(0xFF0891B2),
    ],
    variables: const ThemeVariables(
      nodeGapX: 30.0,
      nodeGapY: 10.0,
      mainGapX: 65.0,
      mainGapY: 45.0,
      mainColor: Color(0xFF0F172A),
      mainBgColor: Color(0xFFEFF6FF),
      color: Color(0xFF1E293B),
      bgColor: Color(0xFFFAFBFD),
      selectedColor: Color(0xFF2563EB),
      accentColor: Color(0xFF0284C7),
      rootColor: Color(0xFFFFFFFF),
      rootBgColor: Color(0xFF2563EB),
      rootBorderColor: Color(0xFF1D4ED8),
      rootRadius: 16.0,
      mainRadius: 16.0,
      topicPadding: EdgeInsets.all(3.0),
      panelColor: Color(0xFF0F172A),
      panelBgColor: Color(0xFFFFFFFF),
      panelBorderColor: Color(0xFFDCE3EE),
      mapPadding: EdgeInsets.all(50.0),
    ),
  );

  static final MindMapTheme forestMint = MindMapTheme(
    name: 'forest_mint',
    palette: const <Color>[
      Color(0xFF047857),
      Color(0xFF0D9488),
      Color(0xFF16A34A),
      Color(0xFF65A30D),
      Color(0xFF0F766E),
      Color(0xFF059669),
    ],
    variables: const ThemeVariables(
      nodeGapX: 30.0,
      nodeGapY: 10.0,
      mainGapX: 65.0,
      mainGapY: 45.0,
      mainColor: Color(0xFF064E3B),
      mainBgColor: Color(0xFFECFDF5),
      color: Color(0xFF1E293B),
      bgColor: Color(0xFFF6FBF8),
      selectedColor: Color(0xFF059669),
      accentColor: Color(0xFF0D9488),
      rootColor: Color(0xFFFFFFFF),
      rootBgColor: Color(0xFF047857),
      rootBorderColor: Color(0xFF065F46),
      rootRadius: 16.0,
      mainRadius: 16.0,
      topicPadding: EdgeInsets.all(3.0),
      panelColor: Color(0xFF064E3B),
      panelBgColor: Color(0xFFFFFFFF),
      panelBorderColor: Color(0xFFD1FAE5),
      mapPadding: EdgeInsets.all(50.0),
    ),
  );

  static final MindMapTheme warmAmber = MindMapTheme(
    name: 'warm_amber',
    palette: const <Color>[
      Color(0xFFD97706),
      Color(0xFFEA580C),
      Color(0xFFCA8A04),
      Color(0xFFE11D48),
      Color(0xFFB45309),
      Color(0xFFDC2626),
    ],
    variables: const ThemeVariables(
      nodeGapX: 30.0,
      nodeGapY: 10.0,
      mainGapX: 65.0,
      mainGapY: 45.0,
      mainColor: Color(0xFF451A03),
      mainBgColor: Color(0xFFFEF3C7),
      color: Color(0xFF292524),
      bgColor: Color(0xFFFEF9EC),
      selectedColor: Color(0xFFD97706),
      accentColor: Color(0xFFEA580C),
      rootColor: Color(0xFFFFFFFF),
      rootBgColor: Color(0xFFB45309),
      rootBorderColor: Color(0xFF92400E),
      rootRadius: 16.0,
      mainRadius: 16.0,
      topicPadding: EdgeInsets.all(3.0),
      panelColor: Color(0xFF451A03),
      panelBgColor: Color(0xFFFFFBEB),
      panelBorderColor: Color(0xFFFDE68A),
      mapPadding: EdgeInsets.all(50.0),
    ),
  );

  static const MindMapTheme techBlueDark = MindMapTheme(
    name: 'tech_blue_dark',
    palette: <Color>[
      Color(0xFF60A5FA),
      Color(0xFF38BDF8),
      Color(0xFF2DD4BF),
      Color(0xFF818CF8),
      Color(0xFFA78BFA),
      Color(0xFF22D3EE),
    ],
    variables: ThemeVariables(
      nodeGapX: 30.0,
      nodeGapY: 10.0,
      mainGapX: 65.0,
      mainGapY: 45.0,
      mainColor: Color(0xFFF1F5F9),
      mainBgColor: Color(0xFF1E2B44),
      color: Color(0xFFE2E8F0),
      bgColor: Color(0xFF111622),
      selectedColor: Color(0xFF60A5FA),
      accentColor: Color(0xFF38BDF8),
      rootColor: Color(0xFFFFFFFF),
      rootBgColor: Color(0xFF2563EB),
      rootBorderColor: Color(0xFF60A5FA),
      rootRadius: 16.0,
      mainRadius: 16.0,
      topicPadding: EdgeInsets.all(3.0),
      panelColor: Color(0xFFF1F5F9),
      panelBgColor: Color(0xFF1E273B),
      panelBorderColor: Color(0xFF2A364F),
      mapPadding: EdgeInsets.all(50.0),
    ),
  );

  static final List<({String id, String label, MindMapTheme theme})> presets =
      <({String id, String label, MindMapTheme theme})>[
    (id: 'tech_blue', label: '科技蓝', theme: techBlue),
    (id: 'light', label: '经典浅色', theme: MindMapTheme.light),
    (id: 'forest_mint', label: '森林薄荷', theme: forestMint),
    (id: 'warm_amber', label: '暖阳护眼', theme: warmAmber),
    (id: 'tech_blue_dark', label: '深色夜幕', theme: techBlueDark),
  ];

  static const List<({Color color, String label})> canvasBackgrounds =
      <({Color color, String label})>[
    (color: Color(0xFFFAFBFD), label: '柔和白'),
    (color: Color(0xFFFFFFFF), label: '纯白'),
    (color: Color(0xFFFEF9EC), label: '护眼米黄'),
    (color: Color(0xFFEFF6FF), label: '淡蓝纸张'),
    (color: Color(0xFFF1F5F9), label: '极简浅灰'),
    (color: Color(0xFF111622), label: '深色夜幕'),
  ];

  static ThemeVariables cloneVariables(
    ThemeVariables v, {
    Color? bgColor,
    double? rootRadius,
    double? mainRadius,
    double? nodeGapX,
    double? nodeGapY,
    double? mainGapX,
    double? mainGapY,
  }) {
    return ThemeVariables(
      nodeGapX: nodeGapX ?? v.nodeGapX,
      nodeGapY: nodeGapY ?? v.nodeGapY,
      mainGapX: mainGapX ?? v.mainGapX,
      mainGapY: mainGapY ?? v.mainGapY,
      mainColor: v.mainColor,
      mainBgColor: v.mainBgColor,
      color: v.color,
      bgColor: bgColor ?? v.bgColor,
      selectedColor: v.selectedColor,
      accentColor: v.accentColor,
      rootColor: v.rootColor,
      rootBgColor: v.rootBgColor,
      rootBorderColor: v.rootBorderColor,
      rootRadius: rootRadius ?? v.rootRadius,
      mainRadius: mainRadius ?? v.mainRadius,
      topicPadding: v.topicPadding,
      panelColor: v.panelColor,
      panelBgColor: v.panelBgColor,
      panelBorderColor: v.panelBorderColor,
      mapPadding: v.mapPadding,
    );
  }
}

/// M3E floating canvas style panel for MindMap: layout direction, theme style,
/// canvas background color, node corner radius, and layout spacing density.
class MindMapCanvasStylePanel extends StatelessWidget {
  const MindMapCanvasStylePanel({
    super.key,
    required this.currentDirection,
    required this.currentTheme,
    required this.onSelectDirection,
    required this.onSelectTheme,
    required this.onSelectBackground,
    required this.onSelectRadius,
    required this.onSelectSpacing,
    required this.onClose,
  });

  final LayoutDirection currentDirection;
  final MindMapTheme currentTheme;
  final ValueChanged<LayoutDirection> onSelectDirection;
  final ValueChanged<MindMapTheme> onSelectTheme;
  final ValueChanged<Color> onSelectBackground;
  final ValueChanged<double> onSelectRadius;
  final void Function({
    required double nodeGapX,
    required double nodeGapY,
    required double mainGapX,
    required double mainGapY,
  }) onSelectSpacing;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final vars = currentTheme.variables;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 228),
      child: Material(
        color: tokens.floatingSurface,
        elevation: 3,
        shadowColor: colorScheme.shadow.withValues(alpha: isDark ? 0.36 : 0.12),
        borderRadius: BorderRadius.circular(16),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '画布样式',
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 16),
                      tooltip: '关闭',
                      visualDensity: VisualDensity.compact,
                      onPressed: onClose,
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Layout direction
                const _SectionLabel('布局方向'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: <(LayoutDirection, String)>[
                    (LayoutDirection.side, '双向平衡'),
                    (LayoutDirection.right, '向右'),
                    (LayoutDirection.left, '向左'),
                  ].map((entry) {
                    return _StyleChip(
                      label: entry.$2,
                      isActive: currentDirection == entry.$1,
                      onTap: () => onSelectDirection(entry.$1),
                    );
                  }).toList(growable: false),
                ),

                const SizedBox(height: 12),

                // Theme presets
                const _SectionLabel('主题风格'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: MindMapStylePresets.presets.map((preset) {
                    return _StyleChip(
                      label: preset.label,
                      swatchColor: preset.theme.variables.rootBgColor,
                      isActive: currentTheme.name == preset.id,
                      onTap: () => onSelectTheme(preset.theme),
                    );
                  }).toList(growable: false),
                ),

                const SizedBox(height: 12),

                // Canvas background
                const _SectionLabel('画布背景'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: MindMapStylePresets.canvasBackgrounds.map((bg) {
                    final active =
                        vars.bgColor.toARGB32() == bg.color.toARGB32();
                    return Tooltip(
                      message: bg.label,
                      child: InkWell(
                        onTap: () => onSelectBackground(bg.color),
                        borderRadius: BorderRadius.circular(99),
                        child: AnimatedContainer(
                          duration: SlateMotion.resolveDuration(context),
                          curve: SlateMotion.effectsCurve,
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: bg.color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: active
                                  ? colorScheme.primary
                                  : colorScheme.outlineVariant,
                              width: active ? 2.2 : 1.0,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(growable: false),
                ),

                const SizedBox(height: 12),

                // Node corner radius
                const _SectionLabel('节点圆角'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: <(double, String)>[
                    (6.0, '微圆'),
                    (16.0, '圆润'),
                    (24.0, '胶囊'),
                  ].map((entry) {
                    return _StyleChip(
                      label: entry.$2,
                      isActive: (vars.mainRadius - entry.$1).abs() < 1.0,
                      onTap: () => onSelectRadius(entry.$1),
                    );
                  }).toList(growable: false),
                ),

                const SizedBox(height: 12),

                // Spacing density
                const _SectionLabel('节点间距'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: <({
                    String label,
                    double nx,
                    double ny,
                    double mx,
                    double my,
                  })>[
                    (label: '紧凑', nx: 22.0, ny: 6.0, mx: 48.0, my: 32.0),
                    (label: '标准', nx: 30.0, ny: 10.0, mx: 65.0, my: 45.0),
                    (label: '宽松', nx: 42.0, ny: 16.0, mx: 84.0, my: 60.0),
                  ].map((entry) {
                    final active = (vars.nodeGapX - entry.nx).abs() < 2.0;
                    return _StyleChip(
                      label: entry.label,
                      isActive: active,
                      onTap: () => onSelectSpacing(
                        nodeGapX: entry.nx,
                        nodeGapY: entry.ny,
                        mainGapX: entry.mx,
                        mainGapY: entry.my,
                      ),
                    );
                  }).toList(growable: false),
                ),
              ],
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

class _StyleChip extends StatelessWidget {
  const _StyleChip({
    required this.label,
    required this.isActive,
    required this.onTap,
    this.swatchColor,
  });

  final String label;
  final bool isActive;
  final VoidCallback onTap;
  final Color? swatchColor;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = isActive ? tokens.selectedMorphRadius : tokens.pillRadius;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: AnimatedContainer(
          duration: SlateMotion.resolveDuration(context),
          curve: SlateMotion.effectsCurve,
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: isActive
                ? colorScheme.primaryContainer
                : (isDark
                    ? colorScheme.surfaceContainerHighest
                    : colorScheme.surfaceContainerLowest),
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (swatchColor != null) ...<Widget>[
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: swatchColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: isActive
                          ? colorScheme.onPrimaryContainer
                          : colorScheme.onSurface,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
