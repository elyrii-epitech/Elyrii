import 'package:elyrii_app/features/gamification/domain/challenge_rewards.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChallengeRewards.between', () {
    test(
      '0 -> 1 unlocks Chapeau de diplômé and points to Béret sauge in 1 défi',
      () {
        final rewards = ChallengeRewards.between(0, 1);
        expect(rewards.hasUnlocks, isTrue);
        expect(rewards.clearingDecor, isFalse);
        expect(rewards.accessories.map((a) => a.name), ['Chapeau de diplômé']);
        expect(rewards.unlockedLabels, ['🎓 Chapeau de diplômé']);
        expect(rewards.nextLabel, '🎨 Béret sauge');
        expect(rewards.remainingForNext, 1);
        expect(
          rewards.nextHint,
          'Prochain cosmétique : 🎨 Béret sauge dans 1 défi.',
        );
      },
    );

    test('2 -> 3 unlocks both Bonnet douillet and Couronne de laurier', () {
      final rewards = ChallengeRewards.between(2, 3);
      expect(rewards.hasUnlocks, isTrue);
      expect(rewards.clearingDecor, isFalse);
      expect(rewards.accessories.map((a) => a.name), [
        'Bonnet douillet',
        'Couronne de laurier',
      ]);
      expect(rewards.unlockedLabels, [
        '🧶 Bonnet douillet',
        '🌿 Couronne de laurier',
      ]);
      expect(rewards.nextLabel, '✨ Éclat céleste');
      expect(rewards.remainingForNext, 1);
    });

    test(
      '8 -> 9 unlocks Broche lunaire and points to Décor Clairière in 1 défi',
      () {
        final rewards = ChallengeRewards.between(8, 9);
        expect(rewards.hasUnlocks, isTrue);
        expect(rewards.clearingDecor, isFalse);
        expect(rewards.accessories.map((a) => a.name), ['Broche lunaire']);
        expect(rewards.unlockedLabels, ['🌙 Broche lunaire']);
        expect(rewards.nextLabel, 'Décor Clairière');
        expect(rewards.remainingForNext, 1);
        expect(
          rewards.nextHint,
          'Prochain cosmétique : Décor Clairière dans 1 défi.',
        );
      },
    );

    test('9 -> 10 unlocks Décor Clairière', () {
      final rewards = ChallengeRewards.between(9, 10);
      expect(rewards.hasUnlocks, isTrue);
      expect(rewards.accessories, isEmpty);
      expect(rewards.clearingDecor, isTrue);
      expect(rewards.unlockedLabels, ['Décor Clairière']);
      expect(rewards.nextLabel, '👓 Lunettes rondes');
      expect(rewards.remainingForNext, 2);
      expect(
        rewards.nextHint,
        'Prochain cosmétique : 👓 Lunettes rondes dans 2 défis.',
      );
    });

    test('non-unlock transitions format singular and plural nextHint', () {
      final singular = ChallengeRewards.between(5, 6);
      expect(singular.hasUnlocks, isFalse);
      expect(singular.unlockedLabels, isEmpty);
      expect(singular.remainingForNext, 1);
      expect(
        singular.nextHint,
        'Prochain cosmétique : ⭐ Couronne d’étoiles dans 1 défi.',
      );

      final plural = ChallengeRewards.between(12, 13);
      expect(plural.hasUnlocks, isFalse);
      expect(plural.unlockedLabels, isEmpty);
      expect(plural.remainingForNext, 2);
      expect(
        plural.nextHint,
        'Prochain cosmétique : 🎧 Casque pastel dans 2 défis.',
      );
    });

    test('35 -> 36 unlocks Petit sac à dos with no remaining nextHint', () {
      final rewards = ChallengeRewards.between(35, 36);
      expect(rewards.hasUnlocks, isTrue);
      expect(rewards.accessories.map((a) => a.name), ['Petit sac à dos']);
      expect(rewards.nextLabel, isNull);
      expect(rewards.remainingForNext, 0);
      expect(rewards.nextHint, isNull);
    });

    test('36+ has no unlocks and null nextHint', () {
      final rewards = ChallengeRewards.between(36, 37);
      expect(rewards.hasUnlocks, isFalse);
      expect(rewards.accessories, isEmpty);
      expect(rewards.clearingDecor, isFalse);
      expect(rewards.unlockedLabels, isEmpty);
      expect(rewards.nextLabel, isNull);
      expect(rewards.remainingForNext, 0);
      expect(rewards.nextHint, isNull);
    });
  });
}
