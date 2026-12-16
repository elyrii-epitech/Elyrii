import 'package:flutter/foundation.dart';

import '../../dashboard/data/accueil_activities.dart';
import '../../mascot/data/models/mascot_accessory.dart';

/// Cosmetic rewards unlocked by crossing challenge completion thresholds, along
/// with the next upcoming locked cosmetic reward.
@immutable
class ChallengeRewards {
  final List<MascotAccessory> accessories;
  final bool clearingDecor;
  final String? nextLabel;
  final int remainingForNext;

  ChallengeRewards({
    required List<MascotAccessory> accessories,
    required this.clearingDecor,
    required this.nextLabel,
    required this.remainingForNext,
  }) : accessories = List<MascotAccessory>.unmodifiable(accessories);

  factory ChallengeRewards.between(int before, int after) {
    final unlocked = <MascotAccessory>[
      for (final accessory in MascotAccessories.progression)
        if (accessory.requiredChallenges > before &&
            accessory.requiredChallenges <= after)
          accessory,
    ];
    final clearingUnlocked =
        MascotDecorRules.clearingChallenges > before &&
        MascotDecorRules.clearingChallenges <= after;

    String? nextLabel;
    int? nextThreshold;
    for (final accessory in MascotAccessories.progression) {
      if (accessory.requiredChallenges > after) {
        nextLabel = '${accessory.emoji} ${accessory.name}';
        nextThreshold = accessory.requiredChallenges;
        break;
      }
    }
    if (MascotDecorRules.clearingChallenges > after &&
        (nextThreshold == null ||
            MascotDecorRules.clearingChallenges < nextThreshold)) {
      nextLabel = 'Décor ${MascotDecorRules.labelOf(MascotDecor.clearing)}';
      nextThreshold = MascotDecorRules.clearingChallenges;
    }

    return ChallengeRewards(
      accessories: unlocked,
      clearingDecor: clearingUnlocked,
      nextLabel: nextLabel,
      remainingForNext: nextThreshold == null ? 0 : nextThreshold - after,
    );
  }

  bool get hasUnlocks => accessories.isNotEmpty || clearingDecor;

  List<String> get unlockedLabels => List<String>.unmodifiable([
    for (final accessory in accessories) '${accessory.emoji} ${accessory.name}',
    if (clearingDecor)
      'Décor ${MascotDecorRules.labelOf(MascotDecor.clearing)}',
  ]);

  String? get nextHint {
    final label = nextLabel;
    if (label == null) return null;
    final unit = remainingForNext == 1 ? 'défi' : 'défis';
    return 'Prochain cosmétique : $label dans $remainingForNext $unit.';
  }
}
