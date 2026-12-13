import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FlutterView;

import 'package:elyrii_app/core/widgets/elyrii_page_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility_fixture.dart';

final results = <Map<String, Object?>>[];

class _ScrolledTapTargetGuideline extends MinimumTapTargetGuideline {
  const _ScrolledTapTargetGuideline({required super.size, required super.link});

  static bool _containsHeader(SemanticsNode node) {
    if (node.flagsCollection.isHeader) return true;
    var found = false;
    node.visitChildren((child) {
      if (_containsHeader(child)) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  static double _pinnedHeaderBottom(
    SemanticsNode container,
    SemanticsNode? exclude,
    Rect viewport,
  ) {
    var bottom = viewport.top;
    container.visitChildren((sibling) {
      if (identical(sibling, exclude)) return true;
      final siblingRect = sibling.transform == null
          ? sibling.rect
          : MatrixUtils.transformRect(sibling.transform!, sibling.rect);
      if (siblingRect.top <= viewport.top + .001 &&
          siblingRect.bottom > bottom &&
          siblingRect.bottom < viewport.bottom - .001 &&
          _containsHeader(sibling)) {
        bottom = math.max(bottom, siblingRect.bottom);
      }
      return true;
    });
    return bottom;
  }

  @override
  bool shouldSkipNode(SemanticsNode node) {
    if (super.shouldSkipNode(node)) return true;
    var bounds = node.rect;
    SemanticsNode? current = node;
    SemanticsNode? branch;
    while (current != null) {
      if (current.flagsCollection.hasImplicitScrolling) {
        final viewport = current.rect;
        final topBoundary = _pinnedHeaderBottom(current, branch, viewport);
        if (current.parent case final parent?) {
          final parentViewport = current.transform == null
              ? viewport
              : MatrixUtils.transformRect(current.transform!, viewport);
          final parentBounds = current.transform == null
              ? bounds
              : MatrixUtils.transformRect(current.transform!, bounds);
          final pinnedBottom = _pinnedHeaderBottom(
            parent,
            current,
            parentViewport,
          );
          if (parentBounds.top <= pinnedBottom + .001) {
            return true;
          }
        }
        if (bounds.top <= topBoundary + .001 ||
            bounds.bottom >= viewport.bottom - .001 ||
            bounds.left <= viewport.left + .001 ||
            bounds.right >= viewport.right - .001) {
          return true;
        }
      }
      if (current.transform case final transform?) {
        bounds = MatrixUtils.transformRect(transform, bounds);
      }
      branch = current;
      current = current.parent;
    }
    return false;
  }
}

class _UnoccludedTextContrastGuideline extends MinimumTextContrastGuideline {
  const _UnoccludedTextContrastGuideline();
  @override
  bool isNodeOffScreen(Rect paintBounds, FlutterView window) =>
      super.isNodeOffScreen(paintBounds, window) ||
      paintBounds.top <
          window.padding.top / window.devicePixelRatio +
              ElyriiHeaderBar.rowExtent;
}

void main() {
  testWidgets(
    'scrolled guideline still rejects a fully visible 44 px Android control inside a translated scroll viewport',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SafeArea(
                minimum: const EdgeInsets.all(24),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      const SizedBox(height: 100),
                      Center(
                        child: Semantics(
                          container: true,
                          label: 'Small fixture target',
                          button: true,
                          onTap: () {},
                          child: const SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(Icons.add),
                          ),
                        ),
                      ),
                      const SizedBox(height: 1200),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        const guideline = _ScrolledTapTargetGuideline(
          size: Size(48, 48),
          link: 'https://developer.android.com/guide/topics/ui/accessibility/apps',
        );
        expect((await guideline.evaluate(tester)).passed, isFalse);
      } finally {
        semantics.dispose();
      }
    },
  );
  tearDownAll(() {
    final file = File(
      '${const String.fromEnvironment('AUDIT_OUTPUT', defaultValue: 'build/a11y-evidence')}/semantics.json',
    );
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  });
  setUpAll(initializeAudit);
  for (final dark in [false, true]) {
    for (final page in auditPages.entries) {
      testWidgets('${page.key} names, targets and contrast, dark=$dark', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final semantics = tester.ensureSemantics();
        final app = (await tester.runAsync(fixture))!;
        app.theme.setThemeMode(
          dark ? ThemeMode.dark : ThemeMode.light,
          persist: false,
        );
        try {
          await tester.pumpWidget(host(app, page.value, GlobalKey(), dark, 1));
          await tester.pump();
          await tester.pump(const Duration(seconds: 2));
          await tester.runAsync(() async {
            await app.chat.ready;
            await app.mascot.flushed;
          });
          await tester.pump();
          await loadVisibleImages(tester);
          expect(tester.takeException(), isNull);
          for (final viewport in ['top', 'bottom']) {
            if (viewport == 'bottom') {
              for (final scroll in tester.stateList<ScrollableState>(
                find.byType(Scrollable),
              )) {
                if (scroll.position.hasContentDimensions &&
                    scroll.position.maxScrollExtent.isFinite) {
                  scroll.position.jumpTo(scroll.position.maxScrollExtent);
                }
              }
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 400));
            }
            final checks = <Map<String, Object?>>[];
            for (final guideline in [
              labeledTapTargetGuideline,
              if (viewport == 'top')
                androidTapTargetGuideline
              else
                _ScrolledTapTargetGuideline(
                  size: (androidTapTargetGuideline as MinimumTapTargetGuideline)
                      .size,
                  link: (androidTapTargetGuideline as MinimumTapTargetGuideline)
                      .link,
                ),
              if (viewport == 'top')
                iOSTapTargetGuideline
              else
                _ScrolledTapTargetGuideline(
                  size:
                      (iOSTapTargetGuideline as MinimumTapTargetGuideline).size,
                  link:
                      (iOSTapTargetGuideline as MinimumTapTargetGuideline).link,
                ),
              if (viewport == 'top')
                textContrastGuideline
              else
                const _UnoccludedTextContrastGuideline(),
            ]) {
              final check = await guideline.evaluate(tester);
              checks.add({
                'guideline': guideline.runtimeType.toString(),
                'passed': check.passed,
                'reason': check.reason,
              });
            }
            results.add({
              'page': page.key,
              'dark': dark,
              'viewport': viewport,
              'checks': checks,
            });
            expect(
              checks.every((check) => check['passed'] == true),
              isTrue,
              reason: checks
                  .where((c) => c['passed'] != true)
                  .map((c) => '${c['guideline']}: ${c['reason']}')
                  .join('\n'),
            );
          }
        } finally {
          semantics.dispose();
          await tester.pumpWidget(const SizedBox.shrink());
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
