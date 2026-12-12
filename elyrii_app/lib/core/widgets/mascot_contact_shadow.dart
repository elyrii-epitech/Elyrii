import 'package:flutter/material.dart';

/// Ground contact shadow beneath the mascot, providing soft ambient occlusion.
/// A black/charcoal-to-transparent radial ellipse changes with elevation: it
/// widens and fades as the mascot rises, then tightens and darkens as it
/// descends, following Apple-style spatial behavior without a circular
/// enclosure.
class MascotContactShadow extends StatelessWidget {
  /// Maximum ground-shadow width when the mascot is closest to the ground.
  final double width;

  /// Normalized character elevation: 0 is resting, 1 is the highest point.
  final double elevation;

  /// Darkens the shadow in dark mode to preserve visible grounding.
  final bool isDark;

  const MascotContactShadow({
    super.key,
    required this.width,
    required this.elevation,
    this.isDark = false,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = elevation.clamp(0.0, 1.0);

    // Élevée -> ombre large et faible ; posée -> ombre serrée et marquée.
    final spread = 1.0 + clamped * 0.35;
    final baseAlpha = (isDark ? .52 : .26) * (1.0 - clamped * .55);

    // Paint the gradient on a square before flattening it into an ellipse.
    final diameter = width * spread;
    return SizedBox(
      width: diameter,
      height: width * .18,
      child: FittedBox(
        fit: BoxFit.fill,
        child: Container(
          width: diameter,
          height: diameter,
          decoration: BoxDecoration(
            gradient: RadialGradient(
              colors: [
                Colors.black.withValues(alpha: baseAlpha),
                Colors.black.withValues(alpha: baseAlpha * 0.45),
                Colors.transparent,
              ],
              stops: const [0.0, 0.55, 1.0],
            ),
          ),
        ),
      ),
    );
  }
}
