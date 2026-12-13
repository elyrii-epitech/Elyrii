import 'package:elyrii_app/features/launch/launch_splash.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a tap cannot dismiss the splash or reach the underlying page', (
    tester,
  ) async {
    var ready = false;
    var finished = false;
    var taps = 0;
    var decoded = 0;
    final page = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => taps++,
    );
    await tester.pumpWidget(page);
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/brand/launcher_bear.png'),
        tester.element(find.byWidget(page)),
      ),
    );
    late StateSetter update;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          update = setState;
          return Stack(
            textDirection: TextDirection.ltr,
            fit: StackFit.expand,
            children: [
              if (ready) page,
              if (!finished)
                LaunchSplash(
                  key: const ValueKey('launch'),
                  ready: ready,
                  onArtworkReady: () => decoded++,
                  onDismissed: () => setState(() => finished = true),
                ),
            ],
          );
        },
      ),
    );
    await tester.pump();
    expect(decoded, 1);
    await tester.pump(const Duration(seconds: 4));
    expect(finished, isFalse);
    update(() => ready = true);
    await tester.pump();
    await tester.tapAt(const Offset(20, 20));
    await tester.pump(const Duration(milliseconds: 250));
    expect(taps, 0);
    expect(finished, isFalse);
    expect(decoded, 1);
    expect(find.byType(TextButton), findsNothing);
    await tester.pump(const Duration(milliseconds: 600));
    expect(finished, isTrue);
    expect(find.byType(LaunchSplash), findsNothing);
    await tester.tapAt(const Offset(20, 20));
    expect(taps, 1);
  });

  for (final reduced in [true, false]) {
    testWidgets('automatic opening with reduced motion = $reduced', (
      tester,
    ) async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/brand/launcher_bear.png'),
          tester.element(find.byType(SizedBox)),
        ),
      );
      var finished = 0;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: LaunchSplash(
            ready: true,
            onArtworkReady: () {},
            onDismissed: () => finished++,
          ),
        ),
      );
      await tester.pump();
      expect(finished, reduced ? 1 : 0);
      // Skip the exact transition frame to simulate a busy launch.
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pump(const Duration(milliseconds: 899));
      expect(finished, reduced ? 1 : 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(finished, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
