import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/slate_motion.dart';
import '../theme/slate_tokens.dart';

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
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.isActive = false,
    this.rotation = 0,
    this.iconSize = 19,
  });

  final IconData icon;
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

    Widget iconWidget = Icon(
      icon,
      size: iconSize,
      color: onPressed == null
          ? colorScheme.onSurface.withValues(alpha: 0.32)
          : isActive
              ? colorScheme.onPrimaryContainer
              : colorScheme.onSurface,
    );
    if (rotation != 0) {
      iconWidget = Transform.rotate(angle: rotation, child: iconWidget);
    }

    return Tooltip(
      message: tooltip,
      child: AnimatedContainer(
        duration: SlateMotion.resolveDuration(context),
        curve: SlateMotion.effectsCurve,
        margin: const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(
          color: isActive ? colorScheme.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: IconButton(
          icon: iconWidget,
          visualDensity: VisualDensity.compact,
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
