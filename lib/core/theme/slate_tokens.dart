import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// M3E + Tech Blue custom design tokens for Slate.
@immutable
class SlateDesignTokens extends ThemeExtension<SlateDesignTokens> {
  const SlateDesignTokens({
    required this.canvasBackground,
    required this.canvasBackgroundHex,
    required this.canvasGridColor,
    required this.floatingSurface,
    required this.subtleOutline,
    required this.pillRadius,
    required this.selectedMorphRadius,
    required this.floatingBarRadius,
  });

  final Color canvasBackground;
  final String canvasBackgroundHex;
  final Color canvasGridColor;
  final Color floatingSurface;
  final Color subtleOutline;
  final double pillRadius;
  final double selectedMorphRadius;
  final double floatingBarRadius;

  static const SlateDesignTokens light = SlateDesignTokens(
    canvasBackground: Color(0xFFFAFBFD),
    canvasBackgroundHex: '#fafbfd',
    canvasGridColor: Color(0xFFE5EAF2),
    floatingSurface: Color(0xFFE9EFF8),
    subtleOutline: Color(0xFFD8E1EE),
    pillRadius: 999.0,
    selectedMorphRadius: 12.0,
    floatingBarRadius: 28.0,
  );

  static const SlateDesignTokens dark = SlateDesignTokens(
    canvasBackground: Color(0xFF111622),
    canvasBackgroundHex: '#111622',
    canvasGridColor: Color(0xFF222B3E),
    floatingSurface: Color(0xFF1F2A3F),
    subtleOutline: Color(0xFF2A364F),
    pillRadius: 999.0,
    selectedMorphRadius: 12.0,
    floatingBarRadius: 28.0,
  );

  @override
  SlateDesignTokens copyWith({
    Color? canvasBackground,
    String? canvasBackgroundHex,
    Color? canvasGridColor,
    Color? floatingSurface,
    Color? subtleOutline,
    double? pillRadius,
    double? selectedMorphRadius,
    double? floatingBarRadius,
  }) {
    return SlateDesignTokens(
      canvasBackground: canvasBackground ?? this.canvasBackground,
      canvasBackgroundHex: canvasBackgroundHex ?? this.canvasBackgroundHex,
      canvasGridColor: canvasGridColor ?? this.canvasGridColor,
      floatingSurface: floatingSurface ?? this.floatingSurface,
      subtleOutline: subtleOutline ?? this.subtleOutline,
      pillRadius: pillRadius ?? this.pillRadius,
      selectedMorphRadius: selectedMorphRadius ?? this.selectedMorphRadius,
      floatingBarRadius: floatingBarRadius ?? this.floatingBarRadius,
    );
  }

  @override
  SlateDesignTokens lerp(ThemeExtension<SlateDesignTokens>? other, double t) {
    if (other is! SlateDesignTokens) return this;
    return SlateDesignTokens(
      canvasBackground:
          Color.lerp(canvasBackground, other.canvasBackground, t) ??
              canvasBackground,
      canvasBackgroundHex:
          t < 0.5 ? canvasBackgroundHex : other.canvasBackgroundHex,
      canvasGridColor:
          Color.lerp(canvasGridColor, other.canvasGridColor, t) ??
              canvasGridColor,
      floatingSurface:
          Color.lerp(floatingSurface, other.floatingSurface, t) ??
              floatingSurface,
      subtleOutline:
          Color.lerp(subtleOutline, other.subtleOutline, t) ?? subtleOutline,
      pillRadius: lerpDouble(pillRadius, other.pillRadius, t) ?? pillRadius,
      selectedMorphRadius:
          lerpDouble(selectedMorphRadius, other.selectedMorphRadius, t) ??
              selectedMorphRadius,
      floatingBarRadius:
          lerpDouble(floatingBarRadius, other.floatingBarRadius, t) ??
              floatingBarRadius,
    );
  }
}

extension SlateThemeContext on BuildContext {
  SlateDesignTokens get slateTokens =>
      Theme.of(this).extension<SlateDesignTokens>() ?? SlateDesignTokens.light;
}
