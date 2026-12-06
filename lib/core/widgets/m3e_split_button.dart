import 'package:material_ui/material_ui.dart';

import '../theme/slate_motion.dart';
import 'slate_menu.dart';

/// Pure Flutter native Material 3 Expressive (M3E) Split Button:
/// - Two adjacent tonal halves separated by a 2dp gap (outer pill radius, inner 4dp radius)
/// - Hover & press corner shape morphing on both halves
/// - Trailing menu button morphs into a full circle with a smooth 180-degree
///   chevron flip animation when the menu is open
class M3ESplitButton<T> extends StatefulWidget {
  const M3ESplitButton({
    super.key,
    required this.icon,
    required this.label,
    required this.primaryTooltip,
    required this.menuTooltip,
    required this.onPrimaryPressed,
    required this.itemBuilder,
    required this.onSelected,
    this.emphasized = false,
  });

  final IconData icon;
  final String label;
  final String primaryTooltip;
  final String menuTooltip;
  final VoidCallback? onPrimaryPressed;
  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T> onSelected;
  final bool emphasized;

  @override
  State<M3ESplitButton<T>> createState() => _M3ESplitButtonState<T>();
}

class _M3ESplitButtonState<T> extends State<M3ESplitButton<T>> {
  static const double _height = 34.0;
  static const double _pillRadius = _height / 2; // 17.0 for smooth lerp
  static const double _innerRestRadius = 4.0;
  static const double _innerHoverRadius = 10.0;
  static const double _innerPressedRadius = 12.0;

  bool _isLeadingHovered = false;
  bool _isLeadingPressed = false;
  bool _isTrailingHovered = false;
  bool _isMenuOpen = false;

  bool get _primaryEnabled => widget.onPrimaryPressed != null;

  double get _leadingInnerRadius {
    if (!_primaryEnabled) return _innerRestRadius;
    if (_isLeadingPressed) return _innerPressedRadius;
    if (_isLeadingHovered) return _innerHoverRadius;
    return _innerRestRadius;
  }

  double get _trailingInnerRadius {
    if (_isMenuOpen) return _pillRadius;
    if (_isTrailingHovered) return _innerHoverRadius;
    return _innerRestRadius;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final morphDuration = SlateMotion.resolveDuration(
      context,
      duration: SlateMotion.fastDuration,
    );
    final flipDuration = SlateMotion.resolveDuration(
      context,
      duration: SlateMotion.standardDuration,
    );

    final baseBg = widget.emphasized && _primaryEnabled
        ? colorScheme.primaryContainer
        : colorScheme.surfaceContainerHigh;
    final baseFg = widget.emphasized && _primaryEnabled
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurface;
    final leadingFg = _primaryEnabled
        ? baseFg
        : colorScheme.onSurface.withValues(alpha: 0.38);

    final leadingBg = !_primaryEnabled
        ? colorScheme.surfaceContainerHigh.withValues(alpha: 0.65)
        : _isLeadingPressed
            ? Color.alphaBlend(
                colorScheme.primary.withValues(alpha: 0.14),
                baseBg,
              )
            : _isLeadingHovered
                ? Color.alphaBlend(
                    colorScheme.primary.withValues(alpha: 0.08),
                    baseBg,
                  )
                : baseBg;

    final trailingBg = _isMenuOpen
        ? colorScheme.primaryContainer
        : _isTrailingHovered
            ? Color.alphaBlend(
                colorScheme.primary.withValues(alpha: 0.08),
                baseBg,
              )
            : baseBg;

    final trailingFg = _isMenuOpen ? colorScheme.onPrimaryContainer : baseFg;

    final leadingRadius = BorderRadius.horizontal(
      left: const Radius.circular(_pillRadius),
      right: Radius.circular(_leadingInnerRadius),
    );

    final trailingRadius = BorderRadius.horizontal(
      left: Radius.circular(_trailingInnerRadius),
      right: const Radius.circular(_pillRadius),
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // Leading primary action half
        Tooltip(
          message: widget.primaryTooltip,
          child: MouseRegion(
            cursor: _primaryEnabled
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onEnter: _primaryEnabled
                ? (_) => setState(() => _isLeadingHovered = true)
                : null,
            onExit: (_) => setState(() {
              _isLeadingHovered = false;
              _isLeadingPressed = false;
            }),
            child: AnimatedContainer(
              duration: morphDuration,
              curve: SlateMotion.effectsCurve,
              height: _height,
              decoration: BoxDecoration(
                color: leadingBg,
                borderRadius: leadingRadius,
              ),
              clipBehavior: Clip.antiAlias,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: widget.onPrimaryPressed,
                  onHighlightChanged: _primaryEnabled
                      ? (pressed) {
                          if (_isLeadingPressed != pressed) {
                            setState(() => _isLeadingPressed = pressed);
                          }
                        }
                      : null,
                  hoverColor: Colors.transparent,
                  borderRadius: leadingRadius,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12, right: 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          widget.icon,
                          size: 15,
                          color: leadingFg,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          widget.label,
                          style:
                              Theme.of(context).textTheme.labelMedium?.copyWith(
                                    color: leadingFg,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),

        // Trailing menu half (morphs to full circle & rotates chevron 180° on open)
        MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _isTrailingHovered = true),
          onExit: (_) => setState(() => _isTrailingHovered = false),
          child: AnimatedContainer(
            duration: morphDuration,
            curve: SlateMotion.effectsCurve,
            width: _height,
            height: _height,
            decoration: BoxDecoration(
              color: trailingBg,
              borderRadius: trailingRadius,
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              child: PopupMenuButton<T>(
                tooltip: widget.menuTooltip,
                onOpened: () => setState(() => _isMenuOpen = true),
                onCanceled: () {
                  if (mounted) {
                    setState(() {
                      _isMenuOpen = false;
                      _isTrailingHovered = false;
                    });
                  }
                },
                onSelected: (value) {
                  if (mounted) {
                    setState(() {
                      _isMenuOpen = false;
                      _isTrailingHovered = false;
                    });
                  }
                  widget.onSelected(value);
                },
                itemBuilder: widget.itemBuilder,
                padding: EdgeInsets.zero,
                menuPadding: kSlateMenuPadding,
                constraints: kSlateMenuConstraints,
                position: PopupMenuPosition.under,
                offset: const Offset(0, 4),
                child: SizedBox.expand(
                  child: Center(
                    child: AnimatedRotation(
                      turns: _isMenuOpen ? 0.5 : 0.0,
                      duration: flipDuration,
                      curve: SlateMotion.spatialCurve,
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: trailingFg,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
