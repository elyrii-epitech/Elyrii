import 'package:flutter/material.dart';

class MascotContactShadow extends StatelessWidget {
  final double width;
  final double elevation;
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

    final spread = 1.0 + clamped * 0.35;
    final baseAlpha = (isDark ? .52 : .26) * (1.0 - clamped * .55);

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
