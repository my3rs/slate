import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../theme/slate_motion.dart';
import '../theme/slate_tokens.dart';

/// Unified M3E top-right canvas toast notification with smooth spatial entrance
/// and exit transitions plus reduced-motion support.
/// Positioned below the 52dp top bar (`top: 64, right: 16`) so it never
/// obstructs the bottom floating toolbars.
class SlateToast {
  const SlateToast._();

  static OverlayEntry? _activeEntry;
  static GlobalKey<_SlateToastCardState>? _activeKey;
  static Timer? _dismissTimer;

  static void dismiss({bool immediate = false}) {
    _dismissTimer?.cancel();
    _dismissTimer = null;

    final entry = _activeEntry;
    final cardState = _activeKey?.currentState;
    if (entry == null) return;

    if (immediate || cardState == null) {
      _activeEntry = null;
      _activeKey = null;
      entry.remove();
      return;
    }

    _activeEntry = null;
    _activeKey = null;
    unawaited(
      cardState.animateOut().whenComplete(() {
        if (entry.mounted) {
          entry.remove();
        }
      }),
    );
  }

  static void show(
    BuildContext context,
    String message, {
    bool isError = false,
    Duration duration = const Duration(seconds: 3),
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    dismiss(immediate: true);

    final key = GlobalKey<_SlateToastCardState>();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayContext) {
        return Positioned(
          top: 64,
          right: 16,
          child: _SlateToastCard(
            key: key,
            message: message,
            isError: isError,
            onDismiss: () {
              if (_activeEntry == entry) {
                dismiss();
              }
            },
          ),
        );
      },
    );

    _activeEntry = entry;
    _activeKey = key;
    overlay.insert(entry);
    _dismissTimer = Timer(duration, () {
      if (_activeEntry == entry) {
        dismiss();
      }
    });
  }
}

class _SlateToastCard extends StatefulWidget {
  const _SlateToastCard({
    super.key,
    required this.message,
    required this.isError,
    required this.onDismiss,
  });

  final String message;
  final bool isError;
  final VoidCallback onDismiss;

  @override
  State<_SlateToastCard> createState() => _SlateToastCardState();
}

class _SlateToastCardState extends State<_SlateToastCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  bool _didStart = false;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: SlateMotion.standardDuration,
      reverseDuration: SlateMotion.fastDuration,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final forwardDuration = SlateMotion.resolveDuration(
      context,
      duration: SlateMotion.standardDuration,
    );
    final reverseDuration = SlateMotion.resolveDuration(
      context,
      duration: SlateMotion.fastDuration,
    );
    _anim.duration = forwardDuration;
    _anim.reverseDuration = reverseDuration;
    if (!_didStart) {
      _didStart = true;
      if (forwardDuration == Duration.zero) {
        _anim.value = 1.0;
      } else {
        unawaited(_anim.forward());
      }
    }
  }

  Future<void> animateOut() async {
    if (!mounted) return;
    if (_anim.reverseDuration == Duration.zero) {
      _anim.value = 0.0;
      return;
    }
    try {
      await _anim.reverse();
    } catch (_) {
      // Ignore if disposed mid-exit.
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor =
        widget.isError ? colorScheme.errorContainer : tokens.floatingSurface;
    final fgColor = widget.isError
        ? colorScheme.onErrorContainer
        : colorScheme.onSurface;
    final iconColor = widget.isError ? colorScheme.error : colorScheme.primary;

    final fadeCurve = CurvedAnimation(
      parent: _anim,
      curve: SlateMotion.effectsCurve,
    );
    final slideCurve = CurvedAnimation(
      parent: _anim,
      curve: SlateMotion.spatialCurve,
      reverseCurve: SlateMotion.effectsCurve,
    );

    return FadeTransition(
      opacity: fadeCurve,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -0.22),
          end: Offset.zero,
        ).animate(slideCurve),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Material(
            color: bgColor,
            elevation: 3,
            shadowColor:
                colorScheme.shadow.withValues(alpha: isDark ? 0.36 : 0.12),
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              onTap: widget.onDismiss,
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      widget.isError
                          ? Icons.error_outline_rounded
                          : Icons.check_circle_outline_rounded,
                      size: 18,
                      color: iconColor,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        widget.message,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: fgColor,
                              fontWeight: FontWeight.w500,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
