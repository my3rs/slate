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
/// (slight expressive overshoot for motion/layout) from critically damped
/// non-overshooting effect springs (for opacity, color, and morphs).
abstract final class SlateMotion {
  /// Fast spatial spring for floating toolbars, chevrons, and chips (~260ms).
  static const SpringDescription spatialFast = SpringDescription(
    mass: 1.0,
    stiffness: 800.0,
    damping: 40.0,
  );

  /// Default spatial spring for sidebar and larger panel transitions (~340ms).
  static const SpringDescription spatialDefault = SpringDescription(
    mass: 1.0,
    stiffness: 380.0,
    damping: 30.0,
  );

  /// Critically damped spring for color, opacity, and shape-morphing effects.
  static const SpringDescription effectsFast = SpringDescription(
    mass: 1.0,
    stiffness: 1200.0,
    damping: 70.0,
  );

  static const Duration fastDuration = Duration(milliseconds: 200);
  static const Duration standardDuration = Duration(milliseconds: 280);
  static const Duration panelDuration = Duration(milliseconds: 340);

  /// Expressive spatial spring curve for position, scale, and rotation.
  static final Curve spatialCurve = SlateSpringCurve(
    spatialFast,
    durationSeconds: 0.28,
  );

  /// Smooth default spatial spring curve for sidebar and larger panels
  /// (clamped to `[0, 1]` so width/height/borderRadius never become negative).
  static final Curve spatialDefaultCurve = SlateSpringCurve(
    spatialDefault,
    durationSeconds: 0.34,
    clamp: true,
  );

  /// Non-overshooting critically damped spring curve for opacity & color.
  static final Curve effectsCurve = SlateSpringCurve(
    effectsFast,
    durationSeconds: 0.20,
    clamp: true,
  );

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
