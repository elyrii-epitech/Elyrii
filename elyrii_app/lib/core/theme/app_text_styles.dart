import 'package:flutter/material.dart';

class AppTextStyles {
  AppTextStyles._();
  static TextStyle bold(TextStyle style) =>
      style.copyWith(fontWeight: FontWeight.bold);

  static const TextStyle _baseStyle = TextStyle(fontFamily: 'Poppins');

  static TextStyle _role(
    double size,
    FontWeight weight,
    double? height,
    double letterSpacing,
    Color? color,
  ) => _baseStyle.copyWith(
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
    letterSpacing: letterSpacing,
  );

  static TextStyle wordmark({Color? color}) =>
      _role(28, FontWeight.w500, 1.2, 3, color);

  static TextStyle pageTitle({Color? color}) =>
      _role(28, FontWeight.w700, 1.1, -0.6, color);

  static TextStyle headlineMedium({Color? color}) =>
      _role(28, FontWeight.w700, 1.25, -0.5, color);

  static TextStyle streakHeadline({Color? color}) =>
      _role(28, FontWeight.w700, 1.1, -0.5, color);

  static TextStyle headlineSmall({Color? color}) =>
      _role(24, FontWeight.w700, 1.2, -0.3, color);

  static TextStyle titleLarge({Color? color}) =>
      _role(20, FontWeight.w600, 1.3, -0.2, color);

  static TextStyle titleMedium({Color? color}) =>
      _role(17, FontWeight.w700, 1.35, -0.2, color);

  static TextStyle navTitle({Color? color}) =>
      _role(17, FontWeight.w600, 1.35, -0.1, color);

  static TextStyle sheetTitle({Color? color}) =>
      _role(17, FontWeight.w600, null, 0, color);

  static TextStyle titleSmall({Color? color}) =>
      _role(15, FontWeight.w600, 1.4, 0, color);

  static TextStyle bodyLarge({Color? color}) =>
      _role(16, FontWeight.w400, 1.5, 0, color);

  static TextStyle bodyMedium({Color? color}) =>
      _role(14, FontWeight.w400, 1.45, 0, color);

  static TextStyle bodySmall({Color? color}) =>
      _role(12, FontWeight.w500, 1.35, 0, color);
  static TextStyle profileFootnote({Color? color}) =>
      _role(12, FontWeight.w400, 1.45, 0, color);

  static TextStyle journalLine({Color? color}) =>
      _role(14, FontWeight.w400, 1.5, 0, color);

  static TextStyle readingBody({Color? color}) =>
      _role(16, FontWeight.w400, 1.7, 0, color);

  static TextStyle writingBody({Color? color}) =>
      _role(16, FontWeight.w400, 1.75, 0, color);

  static TextStyle editorDate({Color? color}) =>
      _role(14, FontWeight.w600, null, 0, color);

  static TextStyle pillLabel({Color? color}) =>
      _role(12, FontWeight.w600, null, 0, color);

  static TextStyle promptChip({Color? color}) =>
      _role(12, FontWeight.w500, 1.5, 0, color);

  static TextStyle labelLarge({Color? color}) =>
      _role(15, FontWeight.w600, null, 0.2, color);

  static TextStyle buttonSmall({Color? color}) =>
      _role(13, FontWeight.w600, null, 0.2, color);

  static TextStyle dialogAction({Color? color}) =>
      _role(15, FontWeight.w400, null, 0.2, color);

  static TextStyle labelMedium({Color? color}) =>
      _role(13, FontWeight.w600, null, 0, color);

  static TextStyle overline({Color? color}) =>
      _role(13, FontWeight.w700, 1.2, 0.6, color);

  static TextStyle navDate({Color? color}) =>
      _role(15, FontWeight.w600, null, 0, color);

  static TextStyle capsuleValue({Color? color}) =>
      _role(14, FontWeight.w600, null, 0, color);

  static TextStyle capsuleSuffix({Color? color}) =>
      _role(14, FontWeight.w500, null, 0, color);

  static TextStyle moodLabel({Color? color}) =>
      _role(11, FontWeight.w600, null, 0, color);

  static TextStyle moodLabelSelected({Color? color}) =>
      _role(11, FontWeight.w700, null, 0, color);

  static TextStyle ritualDetail({Color? color}) =>
      _role(11, FontWeight.w500, null, 0, color);

  static TextStyle labelSmall({Color? color}) =>
      _role(11, FontWeight.w500, null, 0.4, color);

  static TextStyle dockLabel({Color? color}) =>
      _role(11, FontWeight.w500, null, 0, color);

  static TextStyle code({Color? color}) => TextStyle(
    fontFamily: 'monospace',
    fontSize: 12,
    height: 1.4,
    color: color,
  );

  static TextTheme textTheme(Color primary, Color secondary) => TextTheme(
    headlineMedium: headlineMedium(color: primary),
    headlineSmall: headlineSmall(color: primary),
    titleLarge: titleLarge(color: primary),
    titleMedium: titleMedium(color: primary),
    titleSmall: titleSmall(color: primary),
    bodyLarge: bodyLarge(color: primary),
    bodyMedium: bodyMedium(color: primary),
    bodySmall: bodySmall(color: secondary),
    labelLarge: labelLarge(color: primary),
    labelMedium: labelMedium(color: primary),
    labelSmall: labelSmall(color: secondary),
  );
}
