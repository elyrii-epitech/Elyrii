import 'package:audioplayers/audioplayers.dart';
import 'package:elyrii_app/features/meditation/domain/models/breath_phase.dart';
import 'package:elyrii_app/features/meditation/presentation/controllers/meditation_controller.dart';
import 'package:elyrii_app/features/meditation/presentation/widgets/meditation_sound.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Player extends Fake implements AudioPlayer {
  final calls = <String>[];
  @override
  Future<void> setAudioContext(AudioContext context) async {}
  @override
  Future<void> setSource(Source source) async =>
      calls.add((source as AssetSource).path);
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setReleaseMode(ReleaseMode mode) async => calls.add(mode.name);
  @override
  Future<void> resume() async => calls.add('resume');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> stop() async => calls.add('stop');
  @override
  Future<void> play(
    Source source, {
    double? volume,
    double? balance,
    AudioContext? ctx,
    Duration? position,
    PlayerMode? mode,
  }) async => calls.add((source as AssetSource).path);
  @override
  Future<void> dispose() async => calls.add('dispose');
}

void main() {
  late MeditationController controller;
  late List<_Player> players;

  Future<void> open(WidgetTester tester, BreathingType type) async {
    players = [];
    controller = MeditationController()..setBreathingType(type);
    addTearDown(controller.dispose);
    await controller.startSession();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MeditationSound(
            controller: controller,
            createPlayer: () {
              final player = _Player();
              players.add(player);
              return player;
            },
          ),
        ),
      ),
    );
    expect(players, isEmpty);
    await tester.tap(find.text('Zen · Activer le son'));
    await tester.pump();
  }

  testWidgets(
    'Zen is opt-in, follows pauses and releases both players on exit',
    (tester) async {
      await open(tester, BreathingType.coherence);
      final [ambient, cues] = players;
      expect(ambient.calls, ['loop', 'sounds/ambient_zen.wav', 'resume']);
      expect(cues.calls, ['sounds/chime_inhale.wav']);
      controller.tick();
      controller.pauseSession();
      await tester.pump();
      expect(ambient.calls.last, 'pause');
      expect(cues.calls.last, 'stop');
      controller.resumeSession();
      await tester.pump();
      expect(ambient.calls.last, 'resume');
      expect(cues.calls.last, 'stop');
      await tester.tap(find.text('Zen · Couper le son'));
      await tester.pump();
      controller.pauseSession();
      controller.resumeSession();
      await controller.stopSession(finished: true);
      await tester.pump(const Duration(milliseconds: 150));
      expect(ambient.calls.last, 'pause');
      expect(cues.calls, isNot(contains('sounds/bell.wav')));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      for (final player in players) {
        expect(player.calls.last, 'dispose');
      }
    },
  );

  testWidgets('chimes follow breaths, skip holds and ring once on completion', (
    tester,
  ) async {
    await open(tester, BreathingType.carree);
    final [ambient, cues] = players;
    for (var i = 0; i < 4; i++) {
      controller.tick();
    }
    await tester.pump();
    expect(cues.calls, ['sounds/chime_inhale.wav', 'stop']);
    for (var i = 0; i < 4; i++) {
      controller.tick();
    }
    await tester.pump();
    expect(cues.calls.last, 'sounds/chime_exhale.wav');
    expect(ambient.calls.where((call) => call == 'resume'), hasLength(1));
    await controller.stopSession(finished: true);
    await tester.pump(const Duration(milliseconds: 150));
    await controller.selectMood(2, 'neutral');
    await tester.pump();
    expect(ambient.calls.last, 'pause');
    expect(cues.calls.where((call) => call == 'sounds/bell.wav'), hasLength(1));
  });
}
