import 'package:flutter/services.dart';
import 'package:elyrii_app/core/config/mascot_animations.dart';
import 'package:elyrii_app/core/widgets/mascot_with_accessories.dart';
import 'package:elyrii_app/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:elyrii_app/features/dashboard/presentation/widgets/mascot_peek.dart';
import 'package:elyrii_app/features/mascot/presentation/providers/mascot_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

double _hopOf(WidgetTester tester) => tester
    .widget<Transform>(find.byKey(const ValueKey('mascot-hop')))
    .transform
    .storage[13];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MascotPeek', () {
    for (final cuddle in [false, true]) {
      testWidgets('activation de la mascotte au clavier, câlin=$cuddle', (
        tester,
      ) async {
        await tester.pumpWidget(
          ChangeNotifierProvider(
            create: (_) => MascotProvider(),
            child: const MaterialApp(home: Scaffold(body: MascotPeek())),
          ),
        );
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final target = find.bySemanticsLabel('Elyrii, ta mascotte');
        expect(
          tester.getSemantics(target).flagsCollection.isFocused.toBoolOrNull(),
          isTrue,
        );
        if (cuddle) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        if (cuddle) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(
          tester
              .widget<MascotWithAccessories>(find.byType(MascotWithAccessories))
              .animation,
          cuddle ? MascotAnimations.nuzzle : MascotAnimations.acknowledge,
        );
        expect(_hopOf(tester), lessThan(0));
        await tester.pumpAndSettle();
      });
    }
    testWidgets('tap sur la mascotte déclenche le rebond', (tester) async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => MascotProvider(),
          child: const MaterialApp(home: Scaffold(body: MascotPeek())),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byType(MascotPeek));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      expect(_hopOf(tester), lessThan(0));
      await tester.pumpAndSettle();
      expect(_hopOf(tester), moreOrLessEquals(0));
    });

    testWidgets('sélection d\'humeur déclenche le rebond', (tester) async {
      final mood = ValueNotifier<MoodType?>(null);
      addTearDown(mood.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => MascotProvider(),
          child: MaterialApp(
            home: Scaffold(
              body: ValueListenableBuilder<MoodType?>(
                valueListenable: mood,
                builder: (context, value, _) => MascotPeek(selectedMood: value),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      mood.value = MoodType.happy;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      expect(_hopOf(tester), lessThan(0));
      await tester.pumpAndSettle();
      expect(_hopOf(tester), moreOrLessEquals(0));
    });
  });
}
