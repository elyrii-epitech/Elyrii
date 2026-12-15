import 'package:flutter/material.dart';
import 'package:material_symbols_icons/material_symbols_icons.dart';

import '../../../../core/theme/app_colors.dart';

enum MoodType { verySad, sad, neutral, happy, veryHappy }

extension MoodTypeExtension on MoodType {
  IconData get icon {
    switch (this) {
      case MoodType.verySad:
        return Symbols.sentiment_stressed_rounded;
      case MoodType.sad:
        return Symbols.sentiment_sad_rounded;
      case MoodType.neutral:
        return Symbols.sentiment_calm_rounded;
      case MoodType.happy:
        return Symbols.sentiment_satisfied_rounded;
      case MoodType.veryHappy:
        return Symbols.sentiment_excited_rounded;
    }
  }

  Color colorFor(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    switch (this) {
      case MoodType.verySad:
        return AppColors.pink(isDark);
      case MoodType.sad:
        return AppColors.orange(isDark);
      case MoodType.neutral:
        return AppColors.teal(isDark);
      case MoodType.happy:
        return AppColors.green(isDark);
      case MoodType.veryHappy:
        return AppColors.yellow(isDark);
    }
  }

  String get label {
    switch (this) {
      case MoodType.verySad:
        return 'Très mal';
      case MoodType.sad:
        return 'Mal';
      case MoodType.neutral:
        return 'Bof';
      case MoodType.happy:
        return 'Bien';
      case MoodType.veryHappy:
        return 'Très bien';
    }
  }
}
