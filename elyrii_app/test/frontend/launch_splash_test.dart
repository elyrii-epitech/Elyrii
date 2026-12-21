import 'dart:ui' as ui;

import 'package:elyrii_app/features/launch/launch_painter.dart';
import 'package:elyrii_app/features/launch/launch_splash.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the first frame keeps the margins around the bear pure white',
    () async {
      final data = await rootBundle.load('assets/brand/launcher_bear.png');
      final bear = await decodeImageFromList(Uint8List.sublistView(data));
      addTearDown(bear.dispose);
      final frame = ValueNotifier<LaunchFrame>((
        elapsed: Duration.zero,
        reveal: 0,
      ));
      addTearDown(frame.dispose);
      final recorder = ui.PictureRecorder();
      const size = Size.square(200);
      LaunchPainter(
        frame: frame,
        image: bear,
        dark: false,
      ).paint(Canvas(recorder), size);
      final picture = recorder.endRecording();
      addTearDown(picture.dispose);
      final image = await picture.toImage(200, 200);
      addTearDown(image.dispose);
      final pixels = (await image.toByteData())!;
      int pixel(int x, int y) => pixels.getUint32((y * image.width + x) * 4);
      expect(pixel(100, 100), isNot(0xFFFFFFFF));
      // The visible bear is 135 px wide inside a 167 px square texture.
      final margins = {
        for (var y = 0; y < image.height; y++)
          for (var x = 0; x < 28; x++) ...{
            pixel(x, y),
            pixel(image.width - 1 - x, y),
          },
      };
      expect(margins, {0xFFFFFFFF});
    },
  );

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
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pump(const Duration(milliseconds: 849));
      expect(finished, reduced ? 1 : 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(finished, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
