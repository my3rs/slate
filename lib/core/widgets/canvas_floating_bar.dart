import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/slate_motion.dart';
import '../theme/slate_tokens.dart';
import '../utils/platform_utils.dart';

/// Unified M3E tonal floating pill container shared by canvas toolbars
/// (creation bar, history bar, view control bar).
class CanvasFloatingBar extends StatelessWidget {
  const CanvasFloatingBar({
    super.key,
    required this.children,
    this.scrollable = false,
    this.preventFocus = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
  });

  final List<Widget> children;
  final bool scrollable;
  final bool preventFocus;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget row = Row(
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
    if (scrollable) {
      row = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: row,
      );
    }

    Widget bar = Material(
      color: tokens.floatingSurface,
      elevation: 3,
      shadowColor: colorScheme.shadow.withValues(alpha: isDark ? 0.36 : 0.12),
      borderRadius: BorderRadius.circular(tokens.floatingBarRadius),
      child: Padding(
        padding: padding,
        child: row,
      ),
    );

    if (preventFocus) {
      bar = Focus(
        canRequestFocus: false,
        descendantsAreFocusable: false,
        child: bar,
      );
    }
    return bar;
  }
}

/// Unified M3E icon button with active pill-to-rounded-square shape morphing.
class CanvasToolIconButton extends StatelessWidget {
  const CanvasToolIconButton({
    super.key,
    this.icon,
    this.iconWidget,
    required this.tooltip,
    required this.onPressed,
    this.isActive = false,
    this.rotation = 0,
    this.iconSize = 19,
  }) : assert(icon != null || iconWidget != null,
            'Either icon or iconWidget must be provided.');

  final IconData? icon;
  final Widget? iconWidget;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool isActive;
  final double rotation;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final radius = isActive ? tokens.selectedMorphRadius : tokens.pillRadius;
    final resolvedColor = onPressed == null
        ? colorScheme.onSurface.withValues(alpha: 0.32)
        : isActive
            ? colorScheme.onPrimaryContainer
            : colorScheme.onSurface;

    Widget resolvedIcon = iconWidget != null
        ? IconTheme(
            data: IconThemeData(color: resolvedColor, size: iconSize),
            child: iconWidget!,
          )
        : Icon(
            icon,
            size: iconSize,
            color: resolvedColor,
          );
    if (rotation != 0) {
      resolvedIcon = Transform.rotate(angle: rotation, child: resolvedIcon);
    }

    return Tooltip(
      message: tooltip,
      child: AnimatedContainer(
        duration: SlateMotion.resolveDuration(context),
        curve: SlateMotion.effectsCurve,
        margin: const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(
          color: isActive
              ? colorScheme.primaryContainer
              : colorScheme.primaryContainer.withValues(alpha: 0),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: IconButton(
          icon: resolvedIcon,
          visualDensity: VisualDensity.compact,
          style: ButtonStyle(
            splashFactory: NoSplash.splashFactory,
            overlayColor: WidgetStateProperty.resolveWith<Color?>((states) {
              if (states.contains(WidgetState.disabled)) {
                return Colors.transparent;
              }
              if (states.contains(WidgetState.hovered) && !isActive) {
                return colorScheme.onSurface.withValues(alpha: 0.06);
              }
              return Colors.transparent;
            }),
          ),
          onPressed: onPressed,
        ),
      ),
    );
  }
}

/// Shared bottom-left history floating bar (Undo / Redo) for both canvases.
class CanvasHistoryBar extends StatelessWidget {
  const CanvasHistoryBar({
    super.key,
    required this.onUndo,
    required this.onRedo,
    this.preventFocus = true,
  });

  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final bool preventFocus;

  @override
  Widget build(BuildContext context) {
    return CanvasFloatingBar(
      preventFocus: preventFocus,
      children: <Widget>[
        CanvasToolIconButton(
          icon: Icons.undo_rounded,
          tooltip: '撤销',
          onPressed: onUndo,
        ),
        CanvasToolIconButton(
          icon: Icons.redo_rounded,
          tooltip: '重做',
          onPressed: onRedo,
        ),
      ],
    );
  }
}

/// Subtle vertical divider separating control groups inside a [CanvasFloatingBar].
class CanvasBarDivider extends StatelessWidget {
  const CanvasBarDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final dividerColor =
        Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6);
    return Container(
      width: 1,
      height: 20,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: dividerColor,
    );
  }
}

/// Reusable zoom-out / percentage-reset / zoom-in control cluster shared by
/// bottom-right view toolbars across both canvases.
class CanvasZoomControls extends StatelessWidget {
  const CanvasZoomControls({
    super.key,
    required this.zoom,
    required this.onZoomOut,
    required this.onZoomIn,
    required this.onResetZoom,
  });

  final double zoom;
  final VoidCallback? onZoomOut;
  final VoidCallback? onZoomIn;
  final VoidCallback onResetZoom;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final mod = PlatformUtils.primaryModifierLabel;
    final percentText = '${(zoom * 100).round()}%';

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        CanvasToolIconButton(
          icon: Icons.remove_rounded,
          tooltip: '缩小 ($mod+-)',
          onPressed: onZoomOut,
        ),
        Tooltip(
          message: '重置缩放 (100% · $mod+0)',
          child: InkWell(
            onTap: onResetZoom,
            borderRadius: BorderRadius.circular(tokens.pillRadius),
            splashFactory: NoSplash.splashFactory,
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            focusColor: Colors.transparent,
            hoverColor: colorScheme.onSurface.withValues(alpha: 0.06),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: 44,
                minHeight: 32,
                maxHeight: 32,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    percentText,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                  ),
                ),
              ),
            ),
          ),
        ),
        CanvasToolIconButton(
          icon: Icons.add_rounded,
          tooltip: '放大 ($mod++)',
          onPressed: onZoomIn,
        ),
      ],
    );
  }
}

enum _DockSlot { leading, center, trailing }

/// Three-zone bottom dock for canvas floating bars:
/// - [leading]: bottom-left (history)
/// - [center]: bottom-center (drawing / node creation tools)
/// - [trailing]: bottom-right (view & canvas controls)
///
/// Keeps [center] geometrically centered whenever space allows, and smoothly
/// clamps it between [leading] and [trailing] without overlap on narrow widths.
class CanvasBottomBarDock extends StatelessWidget {
  const CanvasBottomBarDock({
    super.key,
    this.leading,
    this.center,
    this.trailing,
    this.gap = 12,
    this.height = 56,
  });

  final Widget? leading;
  final Widget? center;
  final Widget? trailing;
  final double gap;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: CustomMultiChildLayout(
        delegate: _CanvasBottomBarDockDelegate(gap: gap),
        children: <Widget>[
          if (leading != null)
            LayoutId(id: _DockSlot.leading, child: leading!),
          if (center != null) LayoutId(id: _DockSlot.center, child: center!),
          if (trailing != null)
            LayoutId(id: _DockSlot.trailing, child: trailing!),
        ],
      ),
    );
  }
}

class _CanvasBottomBarDockDelegate extends MultiChildLayoutDelegate {
  _CanvasBottomBarDockDelegate({required this.gap});

  final double gap;

  @override
  void performLayout(Size size) {
    final loose = BoxConstraints.loose(size);

    var leadingSize = Size.zero;
    if (hasChild(_DockSlot.leading)) {
      leadingSize = layoutChild(_DockSlot.leading, loose);
      positionChild(
        _DockSlot.leading,
        Offset(0, math.max(0, size.height - leadingSize.height)),
      );
    }

    var trailingSize = Size.zero;
    if (hasChild(_DockSlot.trailing)) {
      trailingSize = layoutChild(_DockSlot.trailing, loose);
      positionChild(
        _DockSlot.trailing,
        Offset(
          math.max(0, size.width - trailingSize.width),
          math.max(0, size.height - trailingSize.height),
        ),
      );
    }

    if (hasChild(_DockSlot.center)) {
      final leftEdge = leadingSize.width > 0 ? leadingSize.width + gap : 0.0;
      final rightEdge = trailingSize.width > 0 ? trailingSize.width + gap : 0.0;
      final maxCenterWidth = math.max(0.0, size.width - leftEdge - rightEdge);

      final centerSize = layoutChild(
        _DockSlot.center,
        BoxConstraints(maxWidth: maxCenterWidth, maxHeight: size.height),
      );

      final idealX = (size.width - centerSize.width) / 2;
      final minX = leftEdge;
      final maxX = math.max(minX, size.width - rightEdge - centerSize.width);
      final centerX = idealX.clamp(minX, maxX);

      positionChild(
        _DockSlot.center,
        Offset(centerX, math.max(0, size.height - centerSize.height)),
      );
    }
  }

  @override
  bool shouldRelayout(covariant _CanvasBottomBarDockDelegate oldDelegate) {
    return oldDelegate.gap != gap;
  }
}
