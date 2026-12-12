import 'package:audioplayers/audioplayers.dart';
import 'package:elyrii_app/features/meditation/domain/models/breath_phase.dart';
import 'package:elyrii_app/features/meditation/presentation/controllers/meditation_controller.dart';
import 'package:elyrii_app/features/meditation/presentation/widgets/meditation_sound.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Player extends Fake implements AudioPlayer {
  final calls = <String>[];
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
  Future<void> dispose() async => calls.add('dispose');
}

void main() {
  testWidgets('Rivage is opt-in, follows pauses and releases on exit', (
    tester,
  ) async {
    final player = _Player();
    final controller = MeditationController()
      ..setBreathingType(BreathingType.coherence);
    addTearDown(controller.dispose);
    await controller.startSession();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MeditationSound(
            controller: controller,
            createPlayer: () => player,
          ),
        ),
      ),
    );
    expect(player.calls, isEmpty);
    await tester.tap(find.text('Rivage · Activer le son'));
    await tester.pump();
    expect(player.calls, ['loop', 'audio/rivage.mp3', 'resume']);
    controller.pauseSession();
    await tester.pump();
    expect(player.calls.last, 'pause');
    controller.resumeSession();
    await tester.pump();
    expect(player.calls.last, 'resume');
    await tester.tap(find.text('Rivage · Couper le son'));
    await tester.pump();
    controller.pauseSession();
    controller.resumeSession();
    await tester.pump();
    expect(player.calls.last, 'pause');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(player.calls.last, 'dispose');
    await controller.stopSession();
  });
}
