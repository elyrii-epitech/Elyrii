import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility_fixture.dart';

const auditDir = String.fromEnvironment(
  'AUDIT_OUTPUT',
  defaultValue: 'build/a11y-evidence',
);
final records = <Map<String, Object?>>[];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await initializeAudit();
    Directory('$auditDir/screenshots').createSync(recursive: true);
  });
  tearDownAll(
    () => File('$auditDir/layout.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(records)),
  );
  for (final cfg in [
    (name: 'mobile', size: const Size(390, 844), scale: 1.0, dark: false),
    (name: 'dark', size: const Size(390, 844), scale: 1.0, dark: true),
    (
      name: 'small-text300',
      size: const Size(320, 568),
      scale: 3.0,
      dark: false,
    ),
    (
      name: 'landscape-text200',
      size: const Size(568, 320),
      scale: 2.0,
      dark: false,
    ),
    (
      name: 'narrow-text200',
      size: const Size(280, 568),
      scale: 2.0,
      dark: false,
    ),
    (
      name: 'small-text200',
      size: const Size(320, 568),
      scale: 2.0,
      dark: false,
    ),
    (name: 'dark-text200', size: const Size(390, 844), scale: 2.0, dark: true),
    (
      name: 'tablet-landscape',
      size: const Size(1024, 768),
      scale: 1.0,
      dark: false,
    ),
  ]) {
    for (final page in auditPages.entries) {
      testWidgets('${page.key} ${cfg.name}', (tester) async {
        tester.view.physicalSize = cfg.size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final app = await tester.runAsync(fixture);
        app!.theme.setThemeMode(
          cfg.dark ? ThemeMode.dark : ThemeMode.light,
          persist: false,
        );
        final errors = <String>[];
        final previous = FlutterError.onError;
        final diagnostics = <String>[];
        FlutterError.onError = (details) {
          errors.add(details.exceptionAsString());
          diagnostics.add(details.toString());
        };
        final key = GlobalKey();
        try {
          await tester.pumpWidget(
            host(app, page.value, key, cfg.dark, cfg.scale),
          );
          await tester.pump();
          await tester.pump(const Duration(seconds: 2));
          await tester.runAsync(() async {
            await app.chat.ready;
            await app.mascot.flushed;
          });
          await tester.pump();
          await loadVisibleImages(tester);
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final png = await tester.runAsync(() async {
            final picture = await boundary.toImage(pixelRatio: 1);
            final bytes = await picture.toByteData(
              format: ui.ImageByteFormat.png,
            );
            picture.dispose();
            return bytes!.buffer.asUint8List();
          });
          File('$auditDir/screenshots/${page.key}-${cfg.name}.png')
              .writeAsBytesSync(png!);
          records.add({
            'page': page.key,
            'configuration': cfg.name,
            'width': cfg.size.width,
            'height': cfg.size.height,
            'textScale': cfg.scale,
            'errors': errors.toList(),
            'diagnostics': diagnostics,
          });
          expect(
            errors,
            isEmpty,
            reason: '${page.key} ${cfg.name}: ${diagnostics.join('\n')}',
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          FlutterError.onError = previous;
          visualJournals.remove(app)!.dispose();
          await tester.runAsync(() async {
            app.dispose();
            await app.chat.flushed;
            await app.history.close();
            await app.journalStore.close();
          });
        }
      });
    }
  }
}
