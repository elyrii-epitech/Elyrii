import 'dart:convert';
import 'dart:io';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:elyrii_app/core/localization/localization.dart';
import 'package:elyrii_app/features/chatbot/data/entities/chat_message.dart';
import 'package:elyrii_app/features/chatbot/presentation/widgets/chat_composer.dart';
import 'package:elyrii_app/features/chatbot/presentation/widgets/chat_message_bubble.dart';
import 'package:elyrii_app/features/chatbot/presentation/widgets/typing_indicator.dart';
import 'package:elyrii_app/features/dashboard/presentation/widgets/mascot_peek.dart';
import 'package:elyrii_app/features/meditation/domain/models/meditation_exercise.dart';
import 'package:elyrii_app/features/meditation/presentation/meditation_practices.dart';
import 'package:elyrii_app/features/settings/pages/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initializeAudit);

  test('every supported locale has a complete catalog and regional codes resolve safely', () {
    expect(appLocale(null), const Locale('fr'));
    expect(appLocale('de'), const Locale('fr'));
    expect(appLocale(' FR-ca '), const Locale('fr'));
    expect(appLocale('EN_us'), const Locale('en'));
    Set<String> keys(String code) {
      final file = File('lib/core/localization/app_$code.arb');
      final catalog =
          jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final messages = catalog.keys
          .where((key) => !key.startsWith('@'))
          .toSet();
      for (final key in messages) {
        expect(
          (catalog[key] as String).trim(),
          isNotEmpty,
          reason: '$code.$key',
        );
      }
      return messages;
    }

    final template = keys('fr');
    for (final locale in AppLocalizations.supportedLocales) {
      expect(keys(locale.languageCode), template);
    }
  });

  testWidgets(
    'typing variants rotate once per turn, remain live and stable during animation and locale changes',
    (tester) async {
      Future<void> show(
        String language,
        int turn, {
        bool reduced = false,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Scaffold(body: TypingIndicator(turn: turn)),
            ),
          ),
        );
        await tester.pump();
      }

      String announcement() {
        final status = find.bySemanticsLabel(RegExp('^Elyrii '));
        expect(status, findsOneWidget);
        final node = tester.getSemantics(status);
        expect(node.flagsCollection.isLiveRegion, isTrue);
        return node.getSemanticsData().label;
      }

      final french = <String>[];
      final english = <String>[];
      for (var turn = 0; turn < 4; turn++) {
        await show('fr', turn);
        final state = tester.state(find.byType(TypingIndicator));
        french.add(announcement());
        await tester.pump(const Duration(milliseconds: 1550));
        expect(announcement(), french.last);
        await show('en', turn);
        expect(tester.state(find.byType(TypingIndicator)), same(state));
        english.add(announcement());
        await show('en', turn, reduced: true);
        expect(announcement(), english.last);
        await show('fr', turn, reduced: true);
        expect(announcement(), french.last);
      }
      expect(french.first, 'Elyrii prépare une réponse.');
      expect(english.first, 'Elyrii is preparing a reply.');
      for (final variants in [english, french]) {
        expect(variants.take(3).toSet(), hasLength(3));
        expect(variants.last, variants.first);
      }
      expect(french.toSet().intersection(english.toSet()), isEmpty);
    },
  );

  testWidgets(
    'pending messages do not compete with the typing live region and errors remain live',
    (tester) async {
      for (final delivery in [
        MessageDelivery.pending,
        MessageDelivery.failed,
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: ChatMessageBubble(
                message: 'Hello',
                isUser: true,
                delivery: delivery,
              ),
            ),
          ),
        );
        await tester.pump();
        final failed = delivery == MessageDelivery.failed;
        final status = find.text(
          failed ? 'No reply received' : 'Waiting for a reply…',
        );
        expect(
          tester.getSemantics(status).flagsCollection.isLiveRegion,
          failed,
        );
      }
    },
  );

  testWidgets(
    'changing the account language updates the composer, mascot and live region without losing the draft',
    (tester) async {
      final app = (await tester.runAsync(fixture))!;
      final controller = TextEditingController(text: 'Mon brouillon');
      final focus = FocusNode();
      tester.view.physicalSize = const Size(430, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      try {
        await tester.pumpWidget(
          host(
            app,
            Scaffold(
              body: Column(
                children: [
                  const Expanded(child: SettingsPage()),
                  const SizedBox(height: 180, width: 180, child: MascotPeek()),
                  const TypingIndicator(),
                  ChatComposer(
                    controller: controller,
                    focusNode: focus,
                    onSend: () {},
                    bottomClearance: 0,
                    availableHeight: 140,
                    keyboardOpen: false,
                  ),
                ],
              ),
            ),
            GlobalKey(),
            false,
            1,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.bySemanticsLabel('Elyrii prépare une réponse.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Anglais'));
        await tester.pumpAndSettle();
        expect(app.user.settings?.language, 'en');
        expect(find.text('Announcement language'), findsOneWidget);
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('English'))
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );
        final mascot = tester
            .getSemantics(find.bySemanticsLabel('Elyrii, your mascot'))
            .getSemanticsData();
        expect(mascot.hint, contains('Shift and Enter'));
        expect(mascot.hasAction(SemanticsAction.tap), isTrue);
        expect(mascot.hasAction(SemanticsAction.longPress), isTrue);
        expect(
          find.bySemanticsLabel('Elyrii is preparing a reply.'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp('Write a message to Elyrii')),
          findsOneWidget,
        );
        expect(find.byTooltip('Send message'), findsOneWidget);
        final strings = tester.element(find.byType(ChatComposer)).l10n;
        expect(
          strings.gardenFlower(
            'Mon défi',
            strings.fullDate(DateTime(2026, 10, 12)),
          ),
          'Flower: Mon défi · 12 October 2026',
        );
        expect(strings.dayCount(1), '1 day');
        expect(strings.flowerCount(3), '3 flowers');
        expect(MeditationStep.settle.localized(strings).title, 'Settle in');
        focus.requestFocus();
        await tester.pump();
        await tester.tap(find.text('French'));
        await tester.pumpAndSettle();
        expect(app.user.settings?.language, 'fr');
        expect(find.bySemanticsLabel('Elyrii, ta mascotte'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Elyrii prépare une réponse.'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp('Écrire un message à Elyrii')),
          findsOneWidget,
        );
        expect(find.byTooltip('Envoyer le message'), findsOneWidget);
        expect(controller.text, 'Mon brouillon');
        expect(focus.hasFocus, isTrue);
        expect(
          MeditationStep.settle
              .localized(tester.element(find.byType(ChatComposer)).l10n)
              .title,
          'S’installer',
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
        focus.dispose();
        visualJournals.remove(app)!.dispose();
        await tester.runAsync(() async {
          app.dispose();
          await app.chat.flushed;
          await app.history.close();
          await app.journalStore.close();
        });
      }
    },
  );
}
