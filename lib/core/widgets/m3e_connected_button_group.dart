import 'package:material_ui/material_ui.dart';

import '../theme/slate_motion.dart';

/// Descriptor for a single item inside [M3EConnectedButtonGroup].
@immutable
class M3EConnectedButtonItem<T> {
  const M3EConnectedButtonItem({
    required this.value,
    this.label,
    this.icon,
    this.iconBuilder,
    this.tooltip,
  });

  final T value;
  final String? label;
  final IconData? icon;
  final Widget Function(BuildContext context, Color color)? iconBuilder;
  final String? tooltip;
}

/// Material 3 Expressive (M3E) Connected Button Group:
/// - Pure tonal surface containment with 2dp gaps (zero hairline borders)
/// - Asymmetric resting corners (outer full-pill, inner 4dp)
/// - Hover & press corner shape morphing on unselected items
/// - Selected item morphs smoothly into a full pill with tonal emphasis
class M3EConnectedButtonGroup<T> extends StatelessWidget {
  const M3EConnectedButtonGroup({
    super.key,
    required this.items,
    required this.selectedValue,
    required this.onSelected,
    this.expand = true,
    this.height = 32.0,
    this.unselectedColor,
    this.horizontalPadding,
  });

  final List<M3EConnectedButtonItem<T>> items;
  final T? selectedValue;
  final ValueChanged<T> onSelected;
  final bool expand;
  final double height;
  final Color? unselectedColor;
  final double? horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (int i = 0; i < items.length; i++) {
      if (i > 0) {
        children.add(const SizedBox(width: 2));
      }
      final item = items[i];
      final tile = _ConnectedSegmentButton<T>(
        item: item,
        isFirst: i == 0,
        isLast: i == items.length - 1,
        isSelected: selectedValue != null && item.value == selectedValue,
        expand: expand,
        height: height,
        unselectedColor: unselectedColor,
        horizontalPadding: horizontalPadding,
        onTap: () => onSelected(item.value),
      );
      children.add(expand ? Expanded(child: tile) : tile);
    }

    return Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      children: children,
    );
  }
}

class _ConnectedSegmentButton<T> extends StatefulWidget {
  const _ConnectedSegmentButton({
    required this.item,
    required this.isFirst,
    required this.isLast,
    required this.isSelected,
    required this.expand,
    required this.height,
    required this.unselectedColor,
    required this.horizontalPadding,
    required this.onTap,
  });

  final M3EConnectedButtonItem<T> item;
  final bool isFirst;
  final bool isLast;
  final bool isSelected;
  final bool expand;
  final double height;
  final Color? unselectedColor;
  final double? horizontalPadding;
  final VoidCallback onTap;

  @override
  State<_ConnectedSegmentButton<T>> createState() =>
      _ConnectedSegmentButtonState<T>();
}

class _ConnectedSegmentButtonState<T>
    extends State<_ConnectedSegmentButton<T>> {
  static const double _innerRestRadius = 4.0;
  static const double _innerHoverRadius = 10.0;
  static const double _innerPressedRadius = 12.0;

  bool _isHovered = false;
  bool _isPressed = false;

  double get _pillRadius => widget.height / 2;

  double get _innerRadius {
    if (widget.isSelected) return _pillRadius;
    if (_isPressed) return _innerPressedRadius;
    if (_isHovered) return _innerHoverRadius;
    return _innerRestRadius;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final duration = SlateMotion.resolveDuration(
      context,
      duration: SlateMotion.fastDuration,
    );

    final leftRadius = Radius.circular(
      (widget.isFirst || widget.isSelected) ? _pillRadius : _innerRadius,
    );
    final rightRadius = Radius.circular(
      (widget.isLast || widget.isSelected) ? _pillRadius : _innerRadius,
    );
    final borderRadius = BorderRadius.horizontal(
      left: leftRadius,
      right: rightRadius,
    );

    final defaultUnselected = isDark
        ? colorScheme.surfaceContainerHighest
        : colorScheme.surfaceContainerLowest;
    final baseBg = widget.isSelected
        ? colorScheme.primaryContainer
        : (widget.unselectedColor ?? defaultUnselected);

    final bgColor = widget.isSelected
        ? baseBg
        : _isPressed
            ? Color.alphaBlend(
                colorScheme.primary.withValues(alpha: 0.14),
                baseBg,
              )
            : _isHovered
                ? Color.alphaBlend(
                    colorScheme.primary.withValues(alpha: 0.08),
                    baseBg,
                  )
                : baseBg;

    final fgColor = widget.isSelected
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurface;

    final hasIcon =
        widget.item.icon != null || widget.item.iconBuilder != null;
    final hasLabel =
        widget.item.label != null && widget.item.label!.isNotEmpty;

    Widget button = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() {
        _isHovered = false;
        _isPressed = false;
      }),
      child: AnimatedContainer(
        duration: duration,
        curve: SlateMotion.effectsCurve,
        height: widget.height,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: borderRadius,
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            onHighlightChanged: (pressed) {
              if (_isPressed != pressed) {
                setState(() => _isPressed = pressed);
              }
            },
            hoverColor: Colors.transparent,
            borderRadius: borderRadius,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: widget.horizontalPadding ??
                    (widget.expand ? 4 : (hasLabel ? 10 : 6)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  if (widget.item.iconBuilder != null)
                    widget.item.iconBuilder!(context, fgColor)
                  else if (widget.item.icon != null)
                    Icon(
                      widget.item.icon,
                      size: 15,
                      color: fgColor,
                    ),
                  if (hasIcon && hasLabel) const SizedBox(width: 5),
                  if (hasLabel)
                    Flexible(
                      child: Text(
                        widget.item.label!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              fontSize: 12,
                              color: fgColor,
                              fontWeight: widget.isSelected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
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

    if (widget.item.tooltip != null && widget.item.tooltip!.isNotEmpty) {
      button = Tooltip(
        message: widget.item.tooltip!,
        child: button,
      );
    }

    return button;
  }
}

/// Descriptor for a single action button inside [M3EConnectedActionGroup].
@immutable
class M3EConnectedAction {
  const M3EConnectedAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.iconSize = 18.0,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double iconSize;
}

/// Material 3 Expressive (M3E) Connected Action Group for stateless toolbar
/// action pairs such as Undo/Redo and Reset Zoom/Fit Screen.
class M3EConnectedActionGroup extends StatelessWidget {
  const M3EConnectedActionGroup({
    super.key,
    required this.actions,
    this.height = 34.0,
    this.buttonWidth = 34.0,
  });

  final List<M3EConnectedAction> actions;
  final double height;
  final double buttonWidth;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (int i = 0; i < actions.length; i++) {
      if (i > 0) {
        children.add(const SizedBox(width: 2));
      }
      children.add(
        _ConnectedActionButton(
          action: actions[i],
          isFirst: i == 0,
          isLast: i == actions.length - 1,
          height: height,
          width: buttonWidth,
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}

class _ConnectedActionButton extends StatefulWidget {
  const _ConnectedActionButton({
    required this.action,
    required this.isFirst,
    required this.isLast,
    required this.height,
    required this.width,
  });

  final M3EConnectedAction action;
  final bool isFirst;
  final bool isLast;
  final double height;
  final double width;

  @override
  State<_ConnectedActionButton> createState() => _ConnectedActionButtonState();
}

class _ConnectedActionButtonState extends State<_ConnectedActionButton> {
  static const double _innerRestRadius = 4.0;
  static const double _innerHoverRadius = 10.0;
  static const double _innerPressedRadius = 12.0;

  bool _isHovered = false;
  bool _isPressed = false;

  double get _pillRadius => widget.height / 2;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.action.onPressed != null;
    final duration = SlateMotion.resolveDuration(
      context,
      duration: SlateMotion.fastDuration,
    );

    final innerRadius = !enabled
        ? _innerRestRadius
        : _isPressed
            ? _innerPressedRadius
            : _isHovered
                ? _innerHoverRadius
                : _innerRestRadius;

    final borderRadius = BorderRadius.horizontal(
      left: Radius.circular(widget.isFirst ? _pillRadius : innerRadius),
      right: Radius.circular(widget.isLast ? _pillRadius : innerRadius),
    );

    final baseBg = isDark
        ? colorScheme.surfaceContainerHighest
        : colorScheme.surfaceContainerLowest;
    final bgColor = !enabled
        ? baseBg.withValues(alpha: 0.55)
        : _isPressed
            ? Color.alphaBlend(
                colorScheme.primary.withValues(alpha: 0.14),
                baseBg,
              )
            : _isHovered
                ? Color.alphaBlend(
                    colorScheme.primary.withValues(alpha: 0.08),
                    baseBg,
                  )
                : baseBg;

    return Tooltip(
      message: widget.action.tooltip,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) {
          if (enabled) setState(() => _isHovered = true);
        },
        onExit: (_) => setState(() {
          _isHovered = false;
          _isPressed = false;
        }),
        child: AnimatedContainer(
          duration: duration,
          curve: SlateMotion.effectsCurve,
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: borderRadius,
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.action.onPressed,
              onHighlightChanged: (pressed) {
                if (enabled && _isPressed != pressed) {
                  setState(() => _isPressed = pressed);
                }
              },
              hoverColor: Colors.transparent,
              borderRadius: borderRadius,
              child: Center(
                child: Icon(
                  widget.action.icon,
                  size: widget.action.iconSize,
                  color: enabled
                      ? colorScheme.onSurface
                      : colorScheme.onSurface.withValues(alpha: 0.32),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
