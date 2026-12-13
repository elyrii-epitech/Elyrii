import 'package:flutter/foundation.dart';

@immutable
class MascotAccessory {
  final String id;
  final String name;
  final String emoji;
  final String category;
  final int requiredChallenges;
  const MascotAccessory({
    required this.id,
    required this.name,
    required this.emoji,
    required this.category,
    required this.requiredChallenges,
  });

  bool isUnlocked(int completedChallenges) =>
      completedChallenges >= requiredChallenges;

  int remainingChallenges(int completedChallenges) =>
      (requiredChallenges - completedChallenges).clamp(0, requiredChallenges);
}

abstract final class MascotAccessories {
  static const legacyIds = {
    'custom1': 'graduate_cap',
    'crown_laurel': 'laurel_crown',
    'flower_mouth': 'cheek_sparkle',
    'scarf_cozy': 'cozy_scarf',
    'bowtie_chic': 'bow_tie',
    'zen_necklace': 'leaf_pendant',
    'glasses_round': 'round_glasses',
    'headphones_zen': 'headphones',
  };

  static const all = <MascotAccessory>[
    MascotAccessory(
      id: 'beret',
      name: 'Béret sauge',
      emoji: '🎨',
      category: 'Tête',
      requiredChallenges: 2,
    ),
    MascotAccessory(
      id: 'beanie',
      name: 'Bonnet douillet',
      emoji: '🧶',
      category: 'Tête',
      requiredChallenges: 3,
    ),
    MascotAccessory(
      id: 'flower_crown',
      name: 'Couronne de fleurs',
      emoji: '🌸',
      category: 'Tête',
      requiredChallenges: 5,
    ),
    MascotAccessory(
      id: 'star_crown',
      name: 'Couronne d’étoiles',
      emoji: '⭐',
      category: 'Tête',
      requiredChallenges: 7,
    ),
    MascotAccessory(
      id: 'moon_pin',
      name: 'Broche lunaire',
      emoji: '🌙',
      category: 'Tête',
      requiredChallenges: 9,
    ),
    MascotAccessory(
      id: 'graduate_cap',
      name: 'Chapeau de diplômé',
      emoji: '🎓',
      category: 'Tête',
      requiredChallenges: 1,
    ),
    MascotAccessory(
      id: 'laurel_crown',
      name: 'Couronne de laurier',
      emoji: '🌿',
      category: 'Tête',
      requiredChallenges: 3,
    ),
    MascotAccessory(
      id: 'round_glasses',
      name: 'Lunettes rondes',
      emoji: '👓',
      category: 'Visage',
      requiredChallenges: 12,
    ),
    MascotAccessory(
      id: 'headphones',
      name: 'Casque pastel',
      emoji: '🎧',
      category: 'Visage',
      requiredChallenges: 15,
    ),
    MascotAccessory(
      id: 'sleep_mask',
      name: 'Masque de repos',
      emoji: '💤',
      category: 'Visage',
      requiredChallenges: 18,
    ),
    MascotAccessory(
      id: 'cheek_sparkle',
      name: 'Éclat céleste',
      emoji: '✨',
      category: 'Visage',
      requiredChallenges: 4,
    ),
    MascotAccessory(
      id: 'cozy_scarf',
      name: 'Écharpe cocon',
      emoji: '🧣',
      category: 'Cou',
      requiredChallenges: 22,
    ),
    MascotAccessory(
      id: 'bow_tie',
      name: 'Nœud papillon',
      emoji: '🎀',
      category: 'Cou',
      requiredChallenges: 26,
    ),
    MascotAccessory(
      id: 'leaf_pendant',
      name: 'Pendentif feuille',
      emoji: '🍃',
      category: 'Cou',
      requiredChallenges: 30,
    ),
    MascotAccessory(
      id: 'mini_backpack',
      name: 'Petit sac à dos',
      emoji: '🎒',
      category: 'Dos',
      requiredChallenges: 36,
    ),
  ];

  static MascotAccessory? byId(String id) {
    id = legacyIds[id] ?? id;
    for (final accessory in all) {
      if (accessory.id == id) return accessory;
    }
    return null;
  }

  static List<String> sanitizeSelection(Iterable<String> ids) {
    final slots = <String, String>{};
    for (final id in ids) {
      final accessory = byId(id);
      if (accessory != null) slots[accessory.category] = accessory.id;
    }
    return List<String>.unmodifiable(
      all
          .where((accessory) => slots[accessory.category] == accessory.id)
          .map((accessory) => accessory.id),
    );
  }

  static List<MascotAccessory> get progression {
    final pieces = List<MascotAccessory>.from(all);
    pieces.sort((a, b) {
      final threshold = a.requiredChallenges.compareTo(b.requiredChallenges);
      return threshold == 0
          ? all.indexOf(a).compareTo(all.indexOf(b))
          : threshold;
    });
    return List.unmodifiable(pieces);
  }

  static int get maxRequiredChallenges => progression.last.requiredChallenges;

  static String? variantFor(Iterable<String> ids) {
    final selection = sanitizeSelection(ids);
    return selection.isEmpty ? null : selection.join('+');
  }
}
