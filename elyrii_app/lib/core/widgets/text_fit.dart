import 'package:flutter/material.dart';

import '../theme/app_text_styles.dart';

/// Measures short, single-line labels with the user's font settings.
/// Use before moving content out of a toolbar, never to shrink the text.
bool fitsOnOneLine(
  BuildContext context,
  String text,
  TextStyle style,
  double width, {
  double maxHeight = double.infinity,
}) {
  if (width <= 0) return false;
  final resolved = DefaultTextStyle.of(context).style.merge(style);
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: MediaQuery.boldTextOf(context)
          ? AppTextStyles.bold(resolved)
          : resolved,
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.maybeLocaleOf(context),
  )..layout();
  final fits = painter.width.ceil() <= width && painter.height <= maxHeight;
  painter.dispose();
  return fits;
}
