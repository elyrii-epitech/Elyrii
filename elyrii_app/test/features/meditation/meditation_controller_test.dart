import 'package:elyrii_app/features/meditation/domain/models/meditation_exercise.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:elyrii_app/features/meditation/domain/models/breath_phase.dart';
import 'package:elyrii_app/features/meditation/domain/models/meditation_exercises.dart';
import 'package:elyrii_app/features/meditation/presentation/controllers/meditation_controller.dart';
import 'package:elyrii_app/features/meditation/presentation/controllers/meditation_sound.dart';

class _FakeMeditationSoundPlayer implements MeditationSoundPlayer {
  @override
  bool enabled = true;
  bool disposed = false;
  final List<String> events = [];
  final List<bool> setEnabledCalls = [];

  @override
  Future<void> setEnabled(bool value) async {
    enabled = value;
    setEnabledCalls.add(value);
    events.add('enabled:$value');
  }

  @override
  Future<void> playBell() async {
    if (enabled) events.add('bell');
  }

  @override
  Future<void> startAmbient({bool subtle = false}) async {
    events.add(subtle ? 'ambient:subtle' : 'ambient:full');
  }

  @override
  Future<void> playBreathPhase(BreathAction action, int durationSeconds) async {
    events.add('breath:${action.name}:$durationSeconds');
  }

  @override
  Future<void> pause() async {
    events.add('pause');
  }

  @override
  Future<void> resume() async {
    events.add('resume');
  }

  @override
  Future<void> stop() async {
    events.add('stop');
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'les fractions de seconde survivent aux pauses sans compter la pause',
    () async {
      var elapsed = Duration.zero;
      final controller = MeditationController(elapsed: () => elapsed)
        ..setDuration(1)
        ..setBreathingType(BreathingType.carree);
      addTearDown(controller.dispose);
      await controller.startSession();
      elapsed += const Duration(milliseconds: 850);
      controller.pauseSession();
      elapsed += const Duration(milliseconds: 90150);
      controller.resumeSession();
      elapsed += const Duration(milliseconds: 150);
      controller.synchronizeClock();
      expect(controller.remainingSeconds, 59);
      elapsed += const Duration(seconds: 59);
      controller.synchronizeClock();
      expect(controller.isFinished, isTrue);
    },
  );

  group('MeditationController', () {
    late MeditationController controller;

    setUp(() {
      controller = MeditationController();
    });

    tearDown(() {
      controller.dispose();
    });

    test('état initial conforme par défaut', () {
      expect(controller.isSetup, isTrue);
      expect(controller.selectedDurationMinutes, equals(5));
      expect(controller.remainingSeconds, equals(300));
      expect(controller.selectedBreathingType, isNull);
      expect(controller.completedCycles, equals(0));
    });

    test('démarrage sans intention choisie est un no-op', () async {
      await controller.startSession();

      expect(controller.isSetup, isTrue);
      expect(controller.isRunning, isFalse);
    });

    test('changement de durée et de type en mode setup', () {
      controller.setDuration(10);
      expect(controller.selectedDurationMinutes, equals(10));
      expect(controller.remainingSeconds, equals(600));

      controller.setBreathingType(BreathingType.carree);
      expect(controller.selectedBreathingType, equals(BreathingType.carree));
    });

    test('durées libres valides et refus des valeurs hors limites', () {
      for (final minutes in [1, 7, 45, 181, 1439]) {
        controller.setDuration(minutes);
        expect(controller.remainingSeconds, minutes * 60);
      }
      for (final invalid in [0, -1, 1440]) {
        expect(() => controller.setDuration(invalid), throwsRangeError);
      }
      expect(controller.selectedDurationMinutes, 1439);
    });

    test('une durée native conserve les heures et chaque minute', () {
      controller.setSessionDuration(const Duration(hours: 3, minutes: 7));
      expect(controller.selectedDuration, const Duration(hours: 3, minutes: 7));
      expect(controller.selectedDurationMinutes, 187);
      expect(controller.selectedDurationLabel, '3 h 7 min');
      expect(controller.remainingSeconds, 11220);
      expect(controller.formattedRemainingTime, '3:07:00');

      controller.setSessionDuration(const Duration(hours: 2));
      expect(controller.selectedDurationLabel, '2 h');
      controller.setSessionDuration(const Duration(minutes: 7));
      expect(controller.selectedDurationLabel, '7 min');
      expect(controller.formattedRemainingTime, '07:00');
      expect(MeditationController.formatCountdown(3599), '59:59');
      expect(MeditationController.formatCountdown(3601), '1:00:01');
    });

    test(
      'le sélecteur refuse zéro, une journée et les minutes incomplètes',
      () {
        expect(
          () => controller.setSessionDuration(Duration.zero),
          throwsRangeError,
        );
        expect(
          () => controller.setSessionDuration(const Duration(days: 1)),
          throwsRangeError,
        );
        expect(
          () => controller.setSessionDuration(const Duration(seconds: 90)),
          throwsArgumentError,
        );
        expect(
          () => controller.setSessionDuration(
            const Duration(minutes: 1, milliseconds: 1),
          ),
          throwsArgumentError,
        );
        expect(controller.selectedDuration, const Duration(minutes: 5));
        expect(controller.remainingSeconds, 300);
      },
    );

    test(
      'le guidage respecte aussi une séance de plus de trois heures',
      () async {
        final exercise = MeditationExercises.all.firstWhere(
          (e) => e.id == 'body-scan',
        );
        controller.setExercise(exercise);
        controller.setSessionDuration(const Duration(hours: 3, minutes: 1));
        await controller.startSession();
        expect(controller.remainingSeconds, 10860);
        for (var second = 0; second < 5430; second++) {
          controller.tick();
        }
        expect(controller.progressRatio, 0.5);
        expect(controller.currentGuidanceStepIndex, greaterThan(0));
        controller.pauseSession();
        controller.setSessionDuration(const Duration(minutes: 7));
        controller.tick();
        expect(controller.selectedDurationMinutes, 181);
        expect(controller.remainingSeconds, 5430);
        controller.resumeSession();
        for (var second = 0; second < 5430; second++) {
          controller.tick();
        }
        expect(controller.isFinished, isTrue);
        expect(controller.remainingSeconds, 0);
        expect(controller.progressRatio, 1);
        expect(controller.currentGuidanceStepIndex, exercise.steps.length - 1);
        controller.resetToSetup();
        expect(controller.remainingSeconds, 10860);
      },
    );

    test('chaque exercice termine exactement à la durée choisie', () async {
      for (final exercise in MeditationExercises.all) {
        for (final minutes in [1, 7]) {
          controller.resetToSetup();
          controller.setExercise(exercise);
          controller.setDuration(minutes);
          await controller.startSession();
          for (var second = 0; second < minutes * 60 - 1; second++) {
            controller.tick();
          }
          expect(controller.isRunning, isTrue, reason: exercise.id);
          expect(controller.remainingSeconds, 1);
          controller.tick();
          expect(controller.isFinished, isTrue, reason: exercise.id);
          expect(controller.remainingSeconds, 0);
          if (!exercise.isBreathing) {
            expect(
              controller.currentGuidanceStepIndex,
              exercise.steps.length - 1,
            );
          }
        }
      }
    });

    test(
      'les étapes guidées évoluent et restent figées pendant une pause',
      () async {
        final exercise = MeditationExercises.all.firstWhere(
          (e) => e.id == 'body-scan',
        );
        controller.setExercise(exercise);
        controller.setDuration(7);
        await controller.startSession();
        expect(controller.currentGuidanceStep, MeditationStep.settle);
        for (var i = 0; i < 100; i++) {
          controller.tick();
        }
        expect(controller.currentGuidanceStepIndex, greaterThan(0));
        controller.pauseSession();
        final step = controller.currentGuidanceStepIndex;
        final remaining = controller.remainingSeconds;
        for (var i = 0; i < 100; i++) {
          controller.tick();
        }
        expect(controller.remainingSeconds, remaining);
        expect(controller.currentGuidanceStepIndex, step);
        controller.resumeSession();
        controller.tick();
        expect(controller.remainingSeconds, remaining - 1);
      },
    );

    test('le 4–7–8 rejoint le souffle libre après quatre cycles', () async {
      controller.setBreathingType(BreathingType.relaxation478);
      controller.setDuration(7);
      await controller.startSession();
      for (var i = 0; i < 76; i++) {
        controller.tick();
      }
      expect(controller.completedCycles, 4);
      expect(controller.isBreathingRecovery, isTrue);
      expect(controller.currentPhase.label, 'Souffle libre');
      for (var i = 0; i < 20; i++) {
        controller.tick();
      }
      expect(controller.completedCycles, 4);
      expect(controller.remainingSeconds, 324);
    });

    test('démarrage de session initialise la première phase', () async {
      controller.setBreathingType(BreathingType.relaxation478);
      await controller.startSession();

      expect(controller.isRunning, isTrue);
      expect(controller.currentPhaseIndex, equals(0));
      expect(controller.currentPhase.label, equals('Inspire'));
      expect(controller.phaseSecondsRemaining, equals(4));
    });

    test(
      'transition exacte des phases (4-7-8 : inspire -> retiens -> expire)',
      () async {
        controller.setBreathingType(BreathingType.relaxation478);
        await controller.startSession();

        controller.tick();
        expect(controller.currentPhaseIndex, equals(0));
        expect(controller.phaseSecondsRemaining, equals(3));

        controller.tick();
        controller.tick();
        expect(controller.currentPhaseIndex, equals(0));

        controller.tick();
        expect(controller.currentPhaseIndex, equals(1));
        expect(controller.currentPhase.label, equals('Retiens'));
        expect(controller.phaseSecondsRemaining, equals(7));

        for (int i = 0; i < 6; i++) {
          controller.tick();
        }
        expect(controller.currentPhaseIndex, equals(1));

        controller.tick();
        expect(controller.currentPhaseIndex, equals(2));
        expect(controller.currentPhase.label, equals('Expire'));
        expect(controller.phaseSecondsRemaining, equals(8));
      },
    );

    test('complétion d\'un cycle incrémente completedCycles', () async {
      controller.setBreathingType(BreathingType.relaxation478);
      await controller.startSession();

      for (int i = 0; i < 19; i++) {
        controller.tick();
      }

      expect(controller.completedCycles, equals(1));
      expect(controller.currentPhaseIndex, equals(0));
    });

    test('mise en pause et reprise de la session', () async {
      controller.setBreathingType(BreathingType.relaxation478);
      await controller.startSession();
      expect(controller.isRunning, isTrue);

      controller.pauseSession();
      expect(controller.isPaused, isTrue);

      controller.resumeSession();
      expect(controller.isRunning, isTrue);
    });

    test('arrêt anticipé réinitialise vers setup', () async {
      controller.setBreathingType(BreathingType.relaxation478);
      await controller.startSession();
      await controller.stopSession(finished: false);

      expect(controller.isSetup, isTrue);
      expect(controller.remainingSeconds, equals(300));
    });

    test('un arrêt tardif ne peut pas annuler une séance terminée', () async {
      controller.setBreathingType(BreathingType.carree);
      await controller.startSession();
      await controller.stopSession(finished: true);
      await controller.stopSession();
      expect(controller.isFinished, isTrue);
    });

    test('fin de séance normale passe en finished', () async {
      controller.setBreathingType(BreathingType.relaxation478);
      await controller.startSession();
      await controller.stopSession(finished: true);

      expect(controller.isFinished, isTrue);
    });
  });

  group('MeditationController sound cues', () {
    late _FakeMeditationSoundPlayer sound;
    late MeditationController controller;

    setUp(() {
      sound = _FakeMeditationSoundPlayer();
      controller = MeditationController(sound: sound);
    });

    tearDown(() {
      controller.dispose();
    });

    test(
      'breathing start plays bell, subtle ambient and initial inhale wave',
      () async {
        controller.setBreathingType(BreathingType.coherence);
        await controller.startSession();

        expect(
          sound.events,
          equals(['bell', 'ambient:subtle', 'breath:expand:5']),
        );
      },
    );

    test('breathing transitions emit synchronized breath phase waves and completion stops then plays bell', () async {
      controller
        ..setBreathingType(BreathingType.carree)
        ..setDuration(1);
      await controller.startSession();
      expect(
        sound.events,
        equals(['bell', 'ambient:subtle', 'breath:expand:4']),
      );

      sound.events.clear();
      // 4s expand -> 4s hold -> 4s contract -> 4s hold -> 4s expand (1 full 16s cycle)
      for (var i = 0; i < 4; i++) {
        controller.tick();
      }
      expect(sound.events, equals(['breath:hold:4']));

      for (var i = 0; i < 4; i++) {
        controller.tick();
      }
      expect(sound.events, equals(['breath:hold:4', 'breath:contract:4']));

      for (var i = 0; i < 4; i++) {
        controller.tick();
      }
      expect(
        sound.events,
        equals(['breath:hold:4', 'breath:contract:4', 'breath:hold:4']),
      );

      for (var i = 0; i < 4; i++) {
        controller.tick();
      }
      expect(
        sound.events,
        equals([
          'breath:hold:4',
          'breath:contract:4',
          'breath:hold:4',
          'breath:expand:4',
        ]),
      );

      // Advance to 1 second remaining (43 more ticks; total 59 elapsed)
      for (var i = 0; i < 43; i++) {
        controller.tick();
      }
      expect(controller.remainingSeconds, equals(1));

      sound.events.clear();
      // 60th second finishes the session: stop audio, then ring ending bell (no extra breath phase).
      controller.tick();
      expect(controller.isFinished, isTrue);
      expect(sound.events, equals(['stop', 'bell']));
    });

    test('entering 4-7-8 recovery silences breath wave and raises ambient ocean bed to full', () async {
      controller
        ..setBreathingType(BreathingType.relaxation478)
        ..setDuration(7);
      await controller.startSession();
      expect(
        sound.events,
        equals(['bell', 'ambient:subtle', 'breath:expand:4']),
      );

      // 4 cycles of 4-7-8 = 4 * 19 = 76 seconds; stop 1 second before recovery.
      for (var i = 0; i < 75; i++) {
        controller.tick();
      }
      expect(controller.isBreathingRecovery, isFalse);
      sound.events.clear();

      // 76th tick enters recovery.
      controller.tick();
      expect(controller.isBreathingRecovery, isTrue);
      expect(sound.events, equals(['breath:hold:0', 'ambient:full']));

      // Further ticks in recovery emit no additional audio cues.
      sound.events.clear();
      for (var i = 0; i < 20; i++) {
        controller.tick();
      }
      expect(sound.events, isEmpty);
    });

    test('guided practice starts bell and full ambient with no breath phase calls during steps', () async {
      final exercise = MeditationExercises.all.firstWhere(
        (e) => e.id == 'body-scan',
      );
      controller
        ..setExercise(exercise)
        ..setDuration(1);
      await controller.startSession();
      expect(sound.events, equals(['bell', 'ambient:full']));

      final initialStep = controller.currentGuidanceStepIndex;
      while (controller.currentGuidanceStepIndex == initialStep &&
          controller.remainingSeconds > 1) {
        controller.tick();
      }

      expect(controller.currentGuidanceStepIndex, greaterThan(initialStep));
      expect(sound.events, equals(['bell', 'ambient:full']));
    });

    test('pause and resume control playback', () async {
      controller.setBreathingType(BreathingType.coherence);
      await controller.startSession();
      sound.events.clear();

      controller.pauseSession();
      expect(sound.events, equals(['pause']));

      controller.resumeSession();
      expect(sound.events, equals(['pause', 'resume']));
    });

    test('stopSession(finished: true) stops audio then plays bell', () async {
      controller.setBreathingType(BreathingType.coherence);
      await controller.startSession();
      sound.events.clear();

      await controller.stopSession(finished: true);

      expect(sound.events, equals(['stop', 'bell']));
    });

    test('stopSession(finished: false) stops audio without bell', () async {
      controller.setBreathingType(BreathingType.coherence);
      await controller.startSession();
      sound.events.clear();

      await controller.stopSession(finished: false);

      expect(sound.events, equals(['stop']));
    });

    test('toggleSound toggles soundEnabled and forwards setEnabled', () async {
      controller
        ..setBreathingType(BreathingType.coherence)
        ..setDuration(1);
      await controller.startSession();
      sound.events.clear();
      expect(controller.soundEnabled, isTrue);

      await controller.toggleSound();
      expect(controller.soundEnabled, isFalse);
      expect(sound.setEnabledCalls, equals([false]));
      expect(sound.events, equals(['enabled:false']));

      await controller.toggleSound();
      expect(controller.soundEnabled, isTrue);
      expect(sound.setEnabledCalls, equals([false, true]));
      expect(sound.events, equals(['enabled:false', 'enabled:true']));
    });

    test('resetToSetup stops audio', () async {
      controller.setBreathingType(BreathingType.coherence);
      await controller.startSession();
      sound.events.clear();

      controller.resetToSetup();

      expect(sound.events, equals(['stop']));
    });

    test('dispose stops audio and disposes player', () async {
      final localSound = _FakeMeditationSoundPlayer();
      final localController = MeditationController(sound: localSound)
        ..setBreathingType(BreathingType.coherence);
      await localController.startSession();
      localSound.events.clear();

      localController.dispose();

      expect(localSound.events, equals(['stop']));
      expect(localSound.disposed, isTrue);
    });
  });
}
