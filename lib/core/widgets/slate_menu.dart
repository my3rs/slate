import 'package:material_ui/material_ui.dart';

/// Compact desktop menu dimensions calibrated for pointer interaction rather
/// than 48dp touch targets.
const double kSlateMenuItemHeight = 30.0;
const double kSlateMenuDividerHeight = 9.0;
const double kSlateMenuIconSize = 15.0;
const double kSlateMenuFontSize = 13.0;
const double kSlateMenuShortcutFontSize = 11.5;
const EdgeInsets kSlateMenuPadding = EdgeInsets.symmetric(vertical: 6);
const EdgeInsets kSlateMenuItemPadding = EdgeInsets.symmetric(horizontal: 10);
const BoxConstraints kSlateMenuConstraints = BoxConstraints(
  minWidth: 132,
  maxWidth: 232,
);

const PopupMenuDivider kSlateMenuDivider = PopupMenuDivider(
  height: kSlateMenuDividerHeight,
);

/// Builds a compact desktop-styled [PopupMenuItem] with optional leading icon
/// and trailing shortcut hint.
PopupMenuItem<T> slatePopupMenuItem<T>({
  required T value,
  required String label,
  IconData? icon,
  Widget? iconWidget,
  String? shortcut,
  bool enabled = true,
  Color? foregroundColor,
}) {
  return PopupMenuItem<T>(
    value: value,
    enabled: enabled,
    height: kSlateMenuItemHeight,
    padding: kSlateMenuItemPadding,
    child: SlateMenuItemRow(
      icon: icon,
      iconWidget: iconWidget,
      label: label,
      shortcut: shortcut,
      enabled: enabled,
      foregroundColor: foregroundColor,
    ),
  );
}

class SlateMenuItemRow extends StatelessWidget {
  const SlateMenuItemRow({
    super.key,
    this.icon,
    this.iconWidget,
    required this.label,
    this.shortcut,
    this.enabled = true,
    this.foregroundColor,
  });

  final IconData? icon;
  final Widget? iconWidget;
  final String label;
  final String? shortcut;
  final bool enabled;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final activeFg = foregroundColor ?? colorScheme.onSurface;
    final fg =
        enabled ? activeFg : colorScheme.onSurface.withValues(alpha: 0.38);
    final iconFg = enabled
        ? (foregroundColor ?? colorScheme.onSurfaceVariant)
        : colorScheme.onSurface.withValues(alpha: 0.38);
    final hintColor = enabled
        ? colorScheme.onSurfaceVariant
        : colorScheme.onSurface.withValues(alpha: 0.28);

    return Row(
      children: <Widget>[
        if (iconWidget != null) ...<Widget>[
          IconTheme(
            data: IconThemeData(color: iconFg, size: kSlateMenuIconSize),
            child: iconWidget!,
          ),
          const SizedBox(width: 8),
        ] else if (icon != null) ...<Widget>[
          Icon(icon, size: kSlateMenuIconSize, color: iconFg),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: kSlateMenuFontSize,
              height: 1.2,
              fontWeight: FontWeight.w400,
              color: fg,
            ),
          ),
        ),
        if (shortcut != null && shortcut!.isNotEmpty) ...<Widget>[
          const SizedBox(width: 14),
          Text(
            shortcut!,
            style: TextStyle(
              fontSize: kSlateMenuShortcutFontSize,
              height: 1.2,
              color: hintColor,
            ),
          ),
        ],
      ],
    );
  }
}
