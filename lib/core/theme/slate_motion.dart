import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

/// A [Curve] backed by a real Flutter [SpringSimulation] so implicit animations
/// (`AnimatedContainer`, `AnimatedScale`, `AnimatedSlide`, etc.) use genuine
/// M3E spring physics while honoring [MediaQuery.disableAnimationsOf].
class SlateSpringCurve extends Curve {
  SlateSpringCurve(
    this.spring, {
    required this.durationSeconds,
    this.clamp = false,
  }) : _simulation = SpringSimulation(spring, 0.0, 1.0, 0.0);

  final SpringDescription spring;
  final double durationSeconds;
  final bool clamp;
  final SpringSimulation _simulation;

  @override
  double transformInternal(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;
    final value = _simulation.x(t * durationSeconds);
    return clamp ? value.clamp(0.0, 1.0) : value;
  }
}

/// Material 3 Expressive (M3E) motion presets distinguishing spatial springs
/// (slight expressive overshoot for motion/layout) from responsive decelerating
/// curves (for panel reveals, opacity, color, and shape morphs) without dead
/// clamped plateaus.
abstract final class SlateMotion {
  /// Fast spatial spring for floating toolbars, chevrons, and chips (~220ms).
  static const SpringDescription spatialFast = SpringDescription(
    mass: 1.0,
    stiffness: 900.0,
    damping: 42.0,
  );

  /// Default spatial spring for sidebar and larger panel transitions (~260ms).
  static const SpringDescription spatialDefault = SpringDescription(
    mass: 1.0,
    stiffness: 520.0,
    damping: 38.0,
  );

  /// Critically damped spring for color, opacity, and shape-morphing effects.
  static const SpringDescription effectsFast = SpringDescription(
    mass: 1.0,
    stiffness: 1400.0,
    damping: 75.0,
  );

  static const Duration fastDuration = Duration(milliseconds: 160);
  static const Duration standardDuration = Duration(milliseconds: 220);
  static const Duration panelDuration = Duration(milliseconds: 260);

  /// Expressive spatial spring curve for position, scale, and rotation.
  static final Curve spatialCurve = SlateSpringCurve(
    spatialFast,
    durationSeconds: 0.24,
  );

  /// Material 3 emphasized decelerate curve for sidebar, folder subtrees, and
  /// larger layout transitions: immediate initial velocity with a smooth
  /// deceleration tail and no clamped plateau.
  static const Curve spatialDefaultCurve = Cubic(0.05, 0.7, 0.1, 1.0);

  /// Material 3 standard curve for opacity, color, and shape-morphing effects.
  static const Curve effectsCurve = Cubic(0.2, 0.0, 0.0, 1.0);

  /// Returns [Duration.zero] when the OS requests reduced motion.
  static Duration resolveDuration(
    BuildContext context, {
    Duration duration = fastDuration,
  }) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return Duration.zero;
    }
    return duration;
  }
}
