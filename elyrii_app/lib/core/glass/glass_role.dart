import '../theme/app_dimensions.dart';

enum GlassRole {
  navigation(blur: AppDimensions.navigationBlur, opacity: 0.66, refraction: 0),

  floatingControl(blur: 16.0, opacity: 0.75, refraction: 0.08);

  final double blur;
  final double opacity;
  final double refraction;
  const GlassRole({
    required this.blur,
    required this.opacity,
    required this.refraction,
  });
}
