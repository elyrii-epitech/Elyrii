import 'dart:io';

import 'package:elyrii_app/features/meditation/domain/models/breath_phase.dart';
import 'package:elyrii_app/features/meditation/presentation/controllers/meditation_sound.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AudioMeditationSoundPlayer assets', () {
    test('every expand and contract phase across BreathingType maps to zen chime wav assets', () {
      for (final type in BreathingType.values) {
        for (final phase in type.phases) {
          if (phase.action != BreathAction.expand &&
              phase.action != BreathAction.contract) {
            continue;
          }
          final asset = AudioMeditationSoundPlayer.breathAssetFor(
            phase.action,
            phase.seconds,
          );
          final expected = phase.action == BreathAction.expand
              ? 'sounds/chime_inhale.wav'
              : 'sounds/chime_exhale.wav';
          expect(
            asset,
            equals(expected),
            reason:
                '${type.name} ${phase.action.name} ${phase.seconds}s should map to $expected',
          );
          expect(
            File('assets/$asset').existsSync(),
            isTrue,
            reason: 'Missing asset file assets/$asset',
          );
        }
      }
    });

    test('all zen sound assets exist on disk and all legacy wave files are removed', () {
      const expectedAssets = <String>[
        'assets/sounds/bell.wav',
        'assets/sounds/ambient_zen.wav',
        'assets/sounds/chime_inhale.wav',
        'assets/sounds/chime_exhale.wav',
      ];

      for (final path in expectedAssets) {
        expect(
          File(path).existsSync(),
          isTrue,
          reason: 'Expected sound asset $path to exist',
        );
      }

      const legacyAssets = <String>[
        'assets/sounds/ambient_waves.wav',
        'assets/sounds/wave_inhale.wav',
        'assets/sounds/wave_exhale.wav',
        'assets/sounds/breath_inhale_3s.wav',
        'assets/sounds/breath_inhale_4s.wav',
        'assets/sounds/breath_inhale_5s.wav',
        'assets/sounds/breath_inhale_6s.wav',
        'assets/sounds/breath_exhale_3s.wav',
        'assets/sounds/breath_exhale_4s.wav',
        'assets/sounds/breath_exhale_5s.wav',
        'assets/sounds/breath_exhale_6s.wav',
        'assets/sounds/breath_exhale_8s.wav',
      ];

      for (final path in legacyAssets) {
        expect(
          File(path).existsSync(),
          isFalse,
          reason: 'Legacy sound asset $path should be removed',
        );
      }

      final remainingFiles = Directory('assets/sounds')
          .listSync()
          .whereType<File>()
          .map((file) => file.uri.pathSegments.last)
          .toList();

      for (final name in remainingFiles) {
        expect(
          name.startsWith('breath_inhale_') ||
              name.startsWith('breath_exhale_'),
          isFalse,
          reason: 'Unexpected legacy breath wave file $name in assets/sounds',
        );
      }
    });
  });
}
