import 'package:elyrii_app/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:elyrii_app/features/dashboard/presentation/widgets/mascot_peek.dart';
import 'package:elyrii_app/features/mascot/presentation/providers/mascot_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

double _hopOf(WidgetTester tester) => tester
    .widgetList<Transform>(
      find.descendant(
        of: find.byType(MascotPeek),
        matching: find.byType(Transform),
      ),
    )
    .first
    .transform
    .storage[13];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MascotPeek', () {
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
