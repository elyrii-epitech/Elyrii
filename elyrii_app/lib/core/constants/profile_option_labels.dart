import '../localization/localization.dart';

import 'package:flutter/widgets.dart';

const profileGenders = [
  'Homme',
  'Femme',
  'Non binaire',
  'Autre',
  'Je préfère ne pas le dire',
];

String? normalizeProfileGender(String? value) => switch (value) {
  'Feminin' => 'Femme',
  'Masculin' => 'Homme',
  'Non-binaire' => 'Non binaire',
  'Je prefere ne pas le dire' => 'Je préfère ne pas le dire',
  final other => other,
};

/// Localize the displayed value only. The API still receives the saved key.
String profileOptionLabel(BuildContext context, String value) =>
    switch (value) {
      'Homme' || 'Masculin' => context.l10n.man,
      'Femme' || 'Feminin' => context.l10n.woman,
      'Non binaire' || 'Non-binaire' => context.l10n.nonbinary,
      'Autre' => context.l10n.otherGender,
      'Je préfère ne pas le dire' ||
      'Je prefere ne pas le dire' => context.l10n.notDisclosed,
      'Gerer mon stress' => context.l10n.stressGoal,
      'Ameliorer mon sommeil' => context.l10n.sleepGoal,
      'Cultiver ma mindfulness' => context.l10n.mindfulnessGoal,
      'Developper ma confiance' => context.l10n.confidenceGoal,
      'Prendre soin de moi' => context.l10n.selfCareGoal,
      'Retrouver du calme' => context.l10n.calmGoal,
      _ => value,
    };
