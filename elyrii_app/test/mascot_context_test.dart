import 'package:elyrii_app/core/config/mascot_animations.dart';
import 'package:elyrii_app/core/widgets/mascot_with_accessories.dart';
import 'package:elyrii_app/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:elyrii_app/features/dashboard/presentation/widgets/mascot_peek.dart';
import 'package:elyrii_app/features/mascot/presentation/providers/mascot_provider.dart';
import 'package:elyrii_app/features/meditation/domain/models/breath_phase.dart';
import 'package:elyrii_app/features/meditation/presentation/controllers/meditation_controller.dart';
import 'package:elyrii_app/features/meditation/presentation/widgets/meditation_session_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget wrap(Widget child, MascotProvider mascot, {bool reduced = false}) {
  return MultiProvider(
    providers: [ChangeNotifierProvider.value(value: mascot)],
    child: MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'toucher, maintien et humeur difficile ont leurs gestes propres',
    (tester) async {
      final mascot = MascotProvider();
      await tester.pumpWidget(wrap(const MascotPeek(), mascot));
      MascotWithAccessories body() =>
          tester.widget(find.byType(MascotWithAccessories));
      expect(body().animation, MascotAnimations.greet);
      await tester.longPress(find.byType(MascotPeek));
      await tester.pump();
      expect(body().animation, MascotAnimations.nuzzle);
      await tester.pumpWidget(
        wrap(const MascotPeek(selectedMood: MoodType.sad), mascot),
      );
      expect(body().animation, MascotAnimations.reassure);
      final trigger = body().animationTrigger;
      await tester.pumpWidget(
        wrap(const MascotPeek(selectedMood: MoodType.verySad), mascot),
      );
      expect(body().animation, MascotAnimations.reassure);
      expect(body().animationTrigger, greaterThan(trigger));
      await tester.pumpWidget(wrap(const SizedBox(), mascot));
      await tester.pumpWidget(wrap(const MascotPeek(), mascot));
      expect(body().animation, MascotAnimations.idle); // No repeated arrival.
      await tester.pumpWidget(const SizedBox());
      mascot.dispose();
    },
  );

  testWidgets('une réussite reçue depuis un autre onglet arrive au dashboard', (
    tester,
  ) async {
    final mascot = MascotProvider();
    await tester.pumpWidget(wrap(const MascotPeek(), mascot));
    mascot.react(MascotAnimations.celebrate);
    await tester.pump();

    final body = tester.widget<MascotWithAccessories>(
      find.byType(MascotWithAccessories),
    );
    expect(body.animation, MascotAnimations.celebrate);
    expect(body.animationTrigger, 1);

    mascot.dispose();
  });

  testWidgets(
    'une fin de méditation prépare le geste settle pour le dashboard',
    (tester) async {
      final mascot = MascotProvider();
      await tester.pumpWidget(wrap(const MascotPeek(), mascot));
      mascot.react(MascotAnimations.settle);
      await tester.pump();
      final body = tester.widget<MascotWithAccessories>(
        find.byType(MascotWithAccessories),
      );
      expect(body.animation, MascotAnimations.settle);
      expect(body.animationTrigger, 1);
      mascot.dispose();
    },
  );

  for (final type in BreathingType.values) {
    testWidgets(
      '${type.name}: souffle synchronisé, pause exacte et rétention',
      (tester) async {
        tester.view.physicalSize = const Size(500, 1000);
        tester.view.devicePixelRatio = 1;
        final mascot = MascotProvider();
        final epoch = tester.binding.clock.now();
        final controller = MeditationController(
          elapsed: () => tester.binding.clock.now().difference(epoch),
        )..setBreathingType(type);
        await controller.startSession();
        await tester.pumpWidget(
          wrap(MeditationBreathingCircle(controller: controller), mascot),
        );
        final breath = tester
            .widget<MascotWithAccessories>(find.byType(MascotWithAccessories))
            .breathProgress!;
        await tester.pump(const Duration(milliseconds: 1500));
        expect(breath.value, greaterThan(0));
        expect(breath.value, lessThan(1));
        controller.pauseSession();
        final held = breath.value;
        await tester.pump(const Duration(seconds: 2));
        expect(breath.value, held);
        controller.resumeSession();
        await tester.pump(Duration(seconds: controller.phaseSecondsRemaining));
        await tester.pump();
        expect(controller.currentPhaseIndex, 1);
        expect(breath.value, 1);
        if (controller.currentPhase.action == BreathAction.hold) {
          await tester.pump(const Duration(seconds: 1));
          expect(breath.value, 1);
        }
        await tester.pumpWidget(
          wrap(
            MeditationBreathingCircle(controller: controller),
            mascot,
            reduced: true,
          ),
        );
        expect(breath.value, .5);
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
        mascot.dispose();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );
  }
}
