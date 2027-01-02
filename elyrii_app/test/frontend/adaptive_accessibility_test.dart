import 'package:elyrii_app/features/auth/presentation/pages/login_page.dart';
import 'package:elyrii_app/features/auth/presentation/pages/register_page.dart';
import 'package:elyrii_app/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:elyrii_app/features/journal/data/models/journal_entry_model.dart';
import 'package:elyrii_app/features/journal/presentation/pages/journal_entry_page.dart';
import 'package:elyrii_app/features/meditation/domain/models/breath_phase.dart';
import 'package:elyrii_app/features/meditation/presentation/controllers/meditation_controller.dart';
import 'package:elyrii_app/features/meditation/presentation/pages/meditation_session_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initializeAudit);

  Future<void> checkPage(
    WidgetTester tester,
    Widget page,
    Size size,
    double scale,
    Future<void> Function() check, {
    bool dark = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = (await tester.runAsync(fixture))!;
    app.theme.setThemeMode(
      dark ? ThemeMode.dark : ThemeMode.light,
      persist: false,
    );
    try {
      await tester.pumpWidget(host(app, page, GlobalKey(), dark, scale));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await loadVisibleImages(tester);
      await check();
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      visualJournals.remove(app)!.dispose();
      await tester.runAsync(() async {
        app.dispose();
        await app.chat.flushed;
        await app.history.close();
        await app.journalStore.close();
      });
    }
  }

  void expectComplete(WidgetTester tester, Finder text) {
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: text, matching: find.byType(RichText)),
    );
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(paragraph.size.height, greaterThan(0));
  }

  for (final (size, scale, dark) in [
    (const Size(390, 844), 1.0, false),
    (const Size(390, 844), 1.0, true),
    (const Size(320, 568), 2.0, false),
    (const Size(320, 568), 3.0, true),
    (const Size(568, 320), 2.0, false),
  ]) {
    testWidgets(
      'Séance active, consigne visible et contraste à $size × $scale, sombre=$dark',
      (tester) async {
        final controller = MeditationController()
          ..setBreathingType(BreathingType.coherence)
          ..setDuration(2);
        try {
          await controller.startSession();
          await checkPage(
            tester,
            MeditationSessionPage(controller: controller),
            size,
            scale,
            () async {
              expectComplete(tester, find.text('Cohérence cardiaque'));
              final phase = find.text('Inspire');
              expect(
                tester.getSemantics(phase).flagsCollection.isLiveRegion,
                isTrue,
              );
              final counter = find.textContaining(RegExp(r'^\d+ s$'));
              expect(
                tester.getSemantics(counter).flagsCollection.isLiveRegion,
                isFalse,
              );
              expect(
                tester.getRect(counter).bottom,
                lessThanOrEqualTo(size.height),
              );
              expect(
                tester.getRect(phase).top,
                greaterThanOrEqualTo(
                  tester.getRect(find.byTooltip('Mettre en pause')).bottom,
                ),
              );
              await expectLater(tester, meetsGuideline(textContrastGuideline));
              await tester.ensureVisible(find.text('Terminer la séance'));
              await tester.pump();
              expect(
                find.text('Terminer la séance').hitTestable(),
                findsOneWidget,
              );
              await expectLater(tester, meetsGuideline(textContrastGuideline));
              await expectLater(
                tester,
                meetsGuideline(labeledTapTargetGuideline),
              );
            },
            dark: dark,
          );
        } finally {
          controller.dispose();
        }
      },
    );
  }

  for (final (width, scale) in [(280.0, 2.0), (320.0, 3.0)]) {
    testWidgets(
      'La date reste entière et figure dans le nom du calendrier à $width × $scale',
      (tester) async {
        await checkPage(
          tester,
          const DashboardPage(),
          Size(width, 568),
          scale,
          () async {
            final date = find.descendant(
              of: find.bySemanticsLabel(RegExp(r' · Ouvrir le calendrier$')),
              matching: find.byType(Text),
            );
            expectComplete(tester, date);
            final visible = tester.widget<Text>(date).data!;
            expect(
              find.bySemanticsLabel('$visible · Ouvrir le calendrier'),
              findsOneWidget,
            );
            expect(
              tester.getRect(date).left,
              greaterThan(
                tester.getRect(find.bySemanticsLabel('Profil')).right,
              ),
            );
          },
        );
      },
    );
  }

  testWidgets('Date de note condensée et date complète pour le lecteur', (
    tester,
  ) async {
    final date = DateTime(2026, 10, 12);
    final entry = JournalEntryModel(
      id: 'note',
      userId: 'demo',
      title: 'Promenade',
      content: 'Au bord de la rivière.',
      createdAt: date,
      updatedAt: date,
    );
    await checkPage(
      tester,
      JournalEntryPage(entry: entry),
      const Size(320, 568),
      3,
      () async {
        expectComplete(tester, find.text('12/10'));
        expect(find.bySemanticsLabel('12 octobre 2026'), findsOneWidget);
      },
    );
  });

  for (final (page, label) in [
    (const LoginPage(initialEmail: 'a@example.org'), 'Mot de passe'),
    (const RegisterPage(), 'Confirmer le mot de passe'),
  ]) {
    testWidgets(
      'Clavier en paysage, libellé et saisie restent visibles pour $label',
      (tester) async {
        await checkPage(tester, page, const Size(568, 320), 2, () async {
          final field = find.byType(EditableText).last;
          await tester.showKeyboard(field);
          tester.view.viewInsets = const FakeViewPadding(bottom: 150);
          await tester.pump();
          await tester.enterText(field, 'Test');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump(const Duration(milliseconds: 500));
          final caption = find.text(label);
          expectComplete(tester, caption);
          expect(tester.getRect(caption).top, greaterThanOrEqualTo(0));
          expect(
            tester.getRect(caption).bottom,
            lessThanOrEqualTo(tester.getRect(field).top),
          );
          expect(tester.getRect(field).bottom, lessThanOrEqualTo(170));
          expect(
            tester.getSemantics(field).getSemanticsData().label,
            contains(label),
          );
          expect(tester.widget<EditableText>(field).obscureText, isTrue);
        }, dark: true);
      },
    );
  }
}
