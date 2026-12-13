import 'dart:math' as math;

import 'package:flutter/animation.dart';

abstract final class AppMotion {
  static const Cubic accueilEase = Cubic(0.25, 0.1, 0.25, 1);
  static const Cubic accueilRise = Cubic(0.22, 0.8, 0.24, 1);
  static const Cubic accueilPop = Cubic(0.3, 1.4, 0.5, 1);
  static const Cubic meditationBreath = Cubic(.42, 0, .58, 1);
  static const Duration bandFade = Duration(milliseconds: 200);
  static const Duration dockPress = Duration(milliseconds: 180);
  static const Duration dockBubblePress = Duration(milliseconds: 100);
  static const Curve dockPressCurve = Curves.easeOutCubic;
  static const Duration gardenTodayScroll = Duration(milliseconds: 445);
  static const Duration journalToast = Duration(seconds: 3);
  static const Duration profileToast = Duration(milliseconds: 3200);
  static const Duration profileSegment = Duration(milliseconds: 150);
  static const Duration profileToggle = Duration(milliseconds: 200);
  static const Duration capsuleCompact = Duration(milliseconds: 250);
  static const Duration capsuleLabelFade = Duration(milliseconds: 200);
  static const Duration entryRise = Duration(milliseconds: 550);
  static const Duration entryStagger = Duration(milliseconds: 70);
  static const Duration moodFaceTap = Duration(milliseconds: 150);
  static const Duration answerBackground = Duration(milliseconds: 300);
  static const Duration answerTextFade = Duration(milliseconds: 150);
  static const Duration answerSize = Duration(milliseconds: 200);
  static const Duration mascotHop = Duration(milliseconds: 420);
  static const Duration previewPop = Duration(milliseconds: 380);
  static const Duration presetRing = Duration(milliseconds: 150);
  static const Duration sheetEnter = Duration(milliseconds: 380);
  static const Duration sheetVeil = Duration(milliseconds: 250);
  static const Duration pageSlide = Duration(milliseconds: 500);
  static const Duration modalFade = Duration(milliseconds: 150);
  static const Duration calendarTransform = Duration(milliseconds: 280);
  static const Duration calendarFade = Duration(milliseconds: 200);
  static const Duration dateChevron = Duration(milliseconds: 250);
  static const Duration ritualCheck = Duration(milliseconds: 240);
  static const Duration flowerGrow = Duration(milliseconds: 420);
  static const Duration flowerRevealHold = Duration(milliseconds: 220);
  static const Duration flowerStagger = Duration(milliseconds: 60);
  static const Duration calendarRowRise = Duration(milliseconds: 220);
  static const Duration calendarRowStagger = Duration(milliseconds: 25);
  static const Duration countUp = Duration(milliseconds: 900);
  static const Duration weekDotStagger = Duration(milliseconds: 50);

  static double countUpProgress(double t) {
    final k = t.clamp(0.0, 1.0);
    return 1 - math.pow(1 - k, 3).toDouble();
  }
}
