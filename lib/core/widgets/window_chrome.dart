import 'package:material_ui/material_ui.dart';

import '../utils/window_service.dart';

/// Height of the unified top chrome row across both sidebar and main column.
const double kSlateTopBarHeight = 52.0;

/// Horizontal inset reserved for native macOS traffic-light buttons
/// when the window is not in native fullscreen (18 + 20*2 + 12 = 70 + 12 gap).
const double kMacOSTrafficLightInset = 82.0;

/// Hit-test target that lets the user drag the frameless desktop window or
/// double-click to zoom/maximize while blocking pointer events from leaking
/// through the floating top bar onto the canvas underneath.
class WindowDragArea extends StatelessWidget {
  const WindowDragArea({
    super.key,
    this.child,
  });

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => WindowService.instance.startDragging(),
      onDoubleTap: () => WindowService.instance.handleTitleBarDoubleClick(),
      child: child,
    );
  }
}

/// Native-style Windows caption buttons (Minimize, Maximize/Restore, Close)
/// rendered inside the top-right corner of the frameless top bar.
class WindowsCaptionButtons extends StatelessWidget {
  const WindowsCaptionButtons({
    super.key,
    required this.isMaximized,
  });

  final bool isMaximized;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final iconColor = colorScheme.onSurfaceVariant;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _CaptionButton(
          tooltip: '最小化',
          hoverColor: colorScheme.onSurface.withValues(alpha: 0.08),
          iconColor: iconColor,
          hoverIconColor: colorScheme.onSurface,
          icon: Icons.remove_rounded,
          onPressed: () => WindowService.instance.minimize(),
        ),
        _CaptionButton(
          tooltip: isMaximized ? '还原' : '最大化',
          hoverColor: colorScheme.onSurface.withValues(alpha: 0.08),
          iconColor: iconColor,
          hoverIconColor: colorScheme.onSurface,
          icon: isMaximized
              ? Icons.filter_none_rounded
              : Icons.crop_square_rounded,
          iconSize: isMaximized ? 13 : 15,
          onPressed: () => WindowService.instance.toggleMaximize(),
        ),
        _CaptionButton(
          tooltip: '关闭',
          hoverColor: const Color(0xFFE81123),
          iconColor: iconColor,
          hoverIconColor: Colors.white,
          icon: Icons.close_rounded,
          onPressed: () => WindowService.instance.close(),
        ),
      ],
    );
  }
}

class _CaptionButton extends StatefulWidget {
  const _CaptionButton({
    required this.tooltip,
    required this.hoverColor,
    required this.iconColor,
    required this.hoverIconColor,
    required this.icon,
    required this.onPressed,
    this.iconSize = 16,
  });

  final String tooltip;
  final Color hoverColor;
  final Color iconColor;
  final Color hoverIconColor;
  final IconData icon;
  final VoidCallback onPressed;
  final double iconSize;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            width: 44,
            height: kSlateTopBarHeight,
            color: _hovered
                ? widget.hoverColor
                : widget.hoverColor.withValues(alpha: 0),
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: _hovered ? widget.hoverIconColor : widget.iconColor,
            ),
          ),
        ),
      ),
    );
  }
}
