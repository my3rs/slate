import 'package:material_ui/material_ui.dart';

import '../widgets/slate_menu.dart';
import 'slate_tokens.dart';

/// Material 3 Expressive (M3E) Tech Blue theme builder for Slate.
///
/// Uses an explicitly calibrated cool-slate surface ladder (`G >= R`, `B > G`)
/// anchored to Tech Blue `#2563EB` so the shell, sidebar, floating toolbars,
/// and canvas share one harmonious blue-gray hue without the lavender/reddish
/// cast produced by default `tonalSpot` seeding.
abstract final class SlateTheme {
  static const Color techBlueSeed = Color(0xFF2563EB);

  static const ColorScheme _lightColorScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF2563EB),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFDBEAFE),
    onPrimaryContainer: Color(0xFF1E3A8A),
    secondary: Color(0xFF475569),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFE2E8F0),
    onSecondaryContainer: Color(0xFF1E293B),
    tertiary: Color(0xFF0284C7),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFE0F2FE),
    onTertiaryContainer: Color(0xFF0C4A6E),
    error: Color(0xFFDC2626),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFEE2E2),
    onErrorContainer: Color(0xFF991B1B),
    surface: Color(0xFFFAFBFD),
    onSurface: Color(0xFF0F172A),
    onSurfaceVariant: Color(0xFF475569),
    surfaceDim: Color(0xFFDCE4F0),
    surfaceBright: Color(0xFFFFFFFF),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF2F6FB),
    surfaceContainer: Color(0xFFE9EFF8),
    surfaceContainerHigh: Color(0xFFE0E8F4),
    surfaceContainerHighest: Color(0xFFD6E0EF),
    outline: Color(0xFF94A3B8),
    outlineVariant: Color(0xFFCBD5E1),
    shadow: Color(0xFF0F172A),
    scrim: Color(0xFF0F172A),
    inverseSurface: Color(0xFF1E293B),
    onInverseSurface: Color(0xFFF8FAFC),
    inversePrimary: Color(0xFF93C5FD),
    surfaceTint: Colors.transparent,
  );

  static const ColorScheme _darkColorScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFF60A5FA),
    onPrimary: Color(0xFF0B1E40),
    primaryContainer: Color(0xFF1E3A5F),
    onPrimaryContainer: Color(0xFFDBEAFE),
    secondary: Color(0xFF94A3B8),
    onSecondary: Color(0xFF0F172A),
    secondaryContainer: Color(0xFF243044),
    onSecondaryContainer: Color(0xFFE2E8F0),
    tertiary: Color(0xFF38BDF8),
    onTertiary: Color(0xFF082F49),
    tertiaryContainer: Color(0xFF0C4A6E),
    onTertiaryContainer: Color(0xFFE0F2FE),
    error: Color(0xFFF87171),
    onError: Color(0xFF450A0A),
    errorContainer: Color(0xFF7F1D1D),
    onErrorContainer: Color(0xFFFEE2E2),
    surface: Color(0xFF111622),
    onSurface: Color(0xFFF1F5F9),
    onSurfaceVariant: Color(0xFF94A3B8),
    surfaceDim: Color(0xFF0B0F19),
    surfaceBright: Color(0xFF2B3750),
    surfaceContainerLowest: Color(0xFF0B0F19),
    surfaceContainerLow: Color(0xFF151C2B),
    surfaceContainer: Color(0xFF1B2436),
    surfaceContainerHigh: Color(0xFF222D43),
    surfaceContainerHighest: Color(0xFF2A3752),
    outline: Color(0xFF64748B),
    outlineVariant: Color(0xFF2C3A54),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFF1F5F9),
    onInverseSurface: Color(0xFF0F172A),
    inversePrimary: Color(0xFF2563EB),
    surfaceTint: Colors.transparent,
  );

  static final ThemeData _lightTheme = _build(
    Brightness.light,
    _lightColorScheme,
    SlateDesignTokens.light,
  );

  static final ThemeData _darkTheme = _build(
    Brightness.dark,
    _darkColorScheme,
    SlateDesignTokens.dark,
  );

  static ThemeData light() => _lightTheme;

  static ThemeData dark() => _darkTheme;

  static ThemeData _build(
    Brightness brightness,
    ColorScheme colorScheme,
    SlateDesignTokens tokens,
  ) {
    final baseTextTheme = ThemeData(
      useMaterial3: true,
      brightness: brightness,
    ).textTheme;

    final textTheme = baseTextTheme.copyWith(
      titleMedium: baseTextTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
      ),
      labelLarge: baseTextTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      labelMedium: baseTextTheme.labelMedium?.copyWith(
        fontWeight: FontWeight.w500,
      ),
    );

    final isDark = brightness == Brightness.dark;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: tokens.canvasBackground,
      dividerTheme: DividerThemeData(
        color: tokens.subtleOutline,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: colorScheme.surfaceContainerLow,
        foregroundColor: colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark
            ? colorScheme.surfaceContainerLow
            : colorScheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: tokens.floatingSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shadowColor: colorScheme.shadow.withValues(alpha: isDark ? 0.36 : 0.12),
        menuPadding: kSlateMenuPadding,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: tokens.subtleOutline, width: 1),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>((states) {
          final isDisabled = states.contains(WidgetState.disabled);
          return textTheme.bodySmall?.copyWith(
            fontSize: kSlateMenuFontSize,
            height: 1.2,
            color: isDisabled
                ? colorScheme.onSurface.withValues(alpha: 0.38)
                : colorScheme.onSurface,
          );
        }),
        textStyle: textTheme.bodySmall?.copyWith(
          fontSize: kSlateMenuFontSize,
          height: 1.2,
          color: colorScheme.onSurface,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.8),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.pillRadius),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: tokens.subtleOutline),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.pillRadius),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.selectedMorphRadius),
          ),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 450),
        decoration: BoxDecoration(
          color: colorScheme.inverseSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: textTheme.labelSmall?.copyWith(
          color: colorScheme.onInverseSurface,
        ),
      ),
      extensions: <ThemeExtension<dynamic>>[tokens],
    );
  }
}
