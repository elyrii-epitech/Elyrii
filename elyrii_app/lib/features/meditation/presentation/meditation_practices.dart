import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/localization/localization.dart';
import '../../../core/theme/app_colors.dart';
import '../domain/models/breath_phase.dart';
import '../domain/models/meditation_exercise.dart';
import '../domain/models/meditation_exercises.dart';

class MeditationPractice {
  final String id;
  final String title;
  final String subtitle;
  final String description;
  final IconData icon;
  final Color color;
  final List<int> durations;
  const MeditationPractice(
    this.id,
    this.title,
    this.subtitle,
    this.description,
    this.icon,
    this.color,
    this.durations,
  );

  String localizedTitle(BuildContext context) => switch (id) {
    'coherence' => context.l10n.practiceCoherence,
    'facile' => context.l10n.practiceFacile,
    'carree' => context.l10n.practiceCarree,
    'mindful-breathing' => context.l10n.practiceMindfulBreathing,
    'body-scan' => context.l10n.practiceBodyScan,
    'relaxation478' => context.l10n.practiceRelaxation478,
    'diaphragmatique' => context.l10n.practiceDiaphragmatique,
    'ujjayi' => context.l10n.practiceUjjayi,
    'expirationLongue' => context.l10n.practiceExpirationlongue,
    _ => title,
  };

  MeditationExercise get exercise =>
      MeditationExercises.all.firstWhere((exercise) => exercise.id == id);
  String get rhythm =>
      exercise.breathingType?.phases.map((phase) => phase.seconds).join('·') ??
      'Guidage écrit';

  static const durationsAvailable = [3, 5, 10, 15];
  static const all = [
    MeditationPractice(
      'coherence',
      'Cohérence cardiaque',
      'Un souffle régulier',
      'Un rythme régulier pour ralentir et te poser avant la nuit.',
      Symbols.favorite_rounded,
      AppColors.meditationTeal,
      [5, 10, 15],
    ),
    MeditationPractice(
      'facile',
      'Découverte',
      'Souffle doux 3–3',
      'Suis un rythme de trois secondes à l’inspiration et à l’expiration.',
      Symbols.eco_rounded,
      AppColors.meditationGreen,
      [3, 5, 10],
    ),
    MeditationPractice(
      'carree',
      'Respiration carrée',
      'Respiration carrée',
      'Quatre temps égaux pour ramener doucement ton attention ici.',
      Symbols.crop_square_rounded,
      AppColors.meditationViolet,
      [3, 5, 10, 15],
    ),
    MeditationPractice(
      'mindful-breathing',
      'Souffle conscient',
      'Observer, sans contrôler',
      'Observe ton souffle comme il vient, sans chercher à le changer.',
      Symbols.air_rounded,
      AppColors.meditationGreen,
      [3, 5, 10, 15],
    ),
    MeditationPractice(
      'body-scan',
      'Scan corporel',
      'Parcourir les sensations',
      "Porte ton attention sur les sensations, du visage jusqu'aux pieds.",
      Symbols.accessibility_new_rounded,
      AppColors.meditationPink,
      [5, 10, 15],
    ),
    MeditationPractice(
      'relaxation478',
      'Relaxation 4-7-8',
      'Quatre cycles, puis souffle libre',
      'Allonge ton expiration sans forcer. Après quatre cycles guidés, retrouve ton souffle naturel.',
      Symbols.bedtime_rounded,
      AppColors.meditationPink,
      [3, 5, 10],
    ),
    MeditationPractice(
      'diaphragmatique',
      'Respiration ventrale',
      'Respirer avec le ventre',
      'Observe le mouvement de ton ventre pendant la respiration.',
      Symbols.pulmonology_rounded,
      AppColors.meditationOrange,
      [3, 5, 10, 15],
    ),
    MeditationPractice(
      'ujjayi',
      'Respiration Ujjayi',
      'Un souffle comme une vague',
      'Laisse ton souffle retrouver un rythme doux, en gardant la gorge détendue.',
      Symbols.waves_rounded,
      AppColors.meditationViolet,
      [5, 10, 15],
    ),
    MeditationPractice(
      'expirationLongue',
      'Expiration longue',
      'Souffler plus longtemps',
      "Suis un rythme où l’expiration dure plus longtemps que l’inspiration.",
      Symbols.air_rounded,
      AppColors.meditationTeal,
      [3, 5, 10, 15],
    ),
  ];

  static MeditationPractice? forId(String id) {
    for (final practice in all) {
      if (practice.id == id) return practice;
    }
    return null;
  }

  static const curation =
      <int, ({String featured, List<List<String>> shelves})>{
        3: (
          featured: 'expirationLongue',
          shelves: [
            ['relaxation478', 'expirationLongue'],
            ['facile', 'mindful-breathing', 'diaphragmatique'],
            ['carree', 'mindful-breathing'],
          ],
        ),
        5: (
          featured: 'coherence',
          shelves: [
            ['relaxation478', 'coherence', 'body-scan'],
            ['expirationLongue', 'facile', 'diaphragmatique'],
            ['carree', 'mindful-breathing', 'ujjayi'],
          ],
        ),
        10: (
          featured: 'body-scan',
          shelves: [
            ['body-scan', 'relaxation478', 'coherence'],
            ['expirationLongue', 'diaphragmatique', 'facile'],
            ['mindful-breathing', 'carree', 'ujjayi'],
          ],
        ),
        15: (
          featured: 'coherence',
          shelves: [
            ['coherence', 'body-scan'],
            ['diaphragmatique', 'expirationLongue'],
            ['mindful-breathing', 'carree', 'ujjayi'],
          ],
        ),
      };
}

String meditationPhaseLabel(
  BuildContext context,
  List<BreathPhase> phases,
  int index,
) {
  final strings = context.l10n;
  if (index < 0) return strings.freeBreathing;
  return switch (phases[index].action) {
    BreathAction.expand => strings.inhale,
    BreathAction.contract => strings.exhale,
    BreathAction.hold =>
      index > 0 && phases[index - 1].action == BreathAction.contract
          ? strings.breathPause
          : strings.hold,
  };
}

extension LocalizedGuidance on MeditationStep {
  ({String title, String instruction}) localized(AppLocalizations strings) =>
      switch (this) {
        MeditationStep.sit => (
          title: strings.guideSitTitle,
          instruction: strings.guideSitInstruction,
        ),
        MeditationStep.findBreath => (
          title: strings.guideFindBreathTitle,
          instruction: strings.guideFindBreathInstruction,
        ),
        MeditationStep.followBreath => (
          title: strings.guideFollowBreathTitle,
          instruction: strings.guideFollowBreathInstruction,
        ),
        MeditationStep.returnToBreath => (
          title: strings.guideReturnToBreathTitle,
          instruction: strings.guideReturnToBreathInstruction,
        ),
        MeditationStep.finishBreathing => (
          title: strings.guideFinishBreathingTitle,
          instruction: strings.guideFinishBreathingInstruction,
        ),
        MeditationStep.settle => (
          title: strings.guideSettleTitle,
          instruction: strings.guideSettleInstruction,
        ),
        MeditationStep.legs => (
          title: strings.guideLegsTitle,
          instruction: strings.guideLegsInstruction,
        ),
        MeditationStep.belly => (
          title: strings.guideBellyTitle,
          instruction: strings.guideBellyInstruction,
        ),
        MeditationStep.chest => (
          title: strings.guideChestTitle,
          instruction: strings.guideChestInstruction,
        ),
        MeditationStep.hands => (
          title: strings.guideHandsTitle,
          instruction: strings.guideHandsInstruction,
        ),
        MeditationStep.face => (
          title: strings.guideFaceTitle,
          instruction: strings.guideFaceInstruction,
        ),
        MeditationStep.finishScan => (
          title: strings.guideFinishScanTitle,
          instruction: strings.guideFinishScanInstruction,
        ),
        MeditationStep.ground => (
          title: strings.guideGroundTitle,
          instruction: strings.guideGroundInstruction,
        ),
        MeditationStep.listen => (
          title: strings.guideListenTitle,
          instruction: strings.guideListenInstruction,
        ),
        MeditationStep.trackSound => (
          title: strings.guideTrackSoundTitle,
          instruction: strings.guideTrackSoundInstruction,
        ),
        MeditationStep.listenAgain => (
          title: strings.guideListenAgainTitle,
          instruction: strings.guideListenAgainInstruction,
        ),
        MeditationStep.finishListening => (
          title: strings.guideFinishListeningTitle,
          instruction: strings.guideFinishListeningInstruction,
        ),
        MeditationStep.rest => (
          title: strings.guideRestTitle,
          instruction: strings.guideRestInstruction,
        ),
        MeditationStep.kindSelf => (
          title: strings.guideKindSelfTitle,
          instruction: strings.guideKindSelfInstruction,
        ),
        MeditationStep.kindOther => (
          title: strings.guideKindOtherTitle,
          instruction: strings.guideKindOtherInstruction,
        ),
        MeditationStep.allow => (
          title: strings.guideAllowTitle,
          instruction: strings.guideAllowInstruction,
        ),
        MeditationStep.finishKindness => (
          title: strings.guideFinishKindnessTitle,
          instruction: strings.guideFinishKindnessInstruction,
        ),
        MeditationStep.anchor => (
          title: strings.guideAnchorTitle,
          instruction: strings.guideAnchorInstruction,
        ),
        MeditationStep.recognize => (
          title: strings.guideRecognizeTitle,
          instruction: strings.guideRecognizeInstruction,
        ),
        MeditationStep.human => (
          title: strings.guideHumanTitle,
          instruction: strings.guideHumanInstruction,
        ),
        MeditationStep.support => (
          title: strings.guideSupportTitle,
          instruction: strings.guideSupportInstruction,
        ),
        MeditationStep.finishSupport => (
          title: strings.guideFinishSupportTitle,
          instruction: strings.guideFinishSupportInstruction,
        ),
      };
}
