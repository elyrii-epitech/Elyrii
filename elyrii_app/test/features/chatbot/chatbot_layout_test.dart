import 'dart:async';

import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/features/chatbot/data/entities/chat_message.dart';
import 'package:elyrii_app/features/chatbot/data/entities/chat_session.dart';
import 'package:elyrii_app/core/theme/app_theme.dart';
import 'package:elyrii_app/core/widgets/elyrii_page_header.dart';
import 'package:elyrii_app/core/widgets/mascot_3d_viewer.dart';
import 'package:elyrii_app/features/mascot/presentation/providers/mascot_provider.dart';
import 'package:elyrii_app/features/chatbot/presentation/pages/chatbot_page.dart';
import 'package:elyrii_app/features/chatbot/presentation/providers/chatbot_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/empty_chat_history.dart';

class _WritableHistory extends EmptyChatHistory {
  @override
  Future<void> append(
    String owner,
    ChatSession session,
    ChatMessage message,
  ) async {}

  @override
  Future<void> updateDelivery(
    String owner,
    String id,
    MessageDelivery delivery,
  ) async {}
}

Future<void> _showChat(
  WidgetTester tester,
  ChatbotProvider provider,
  Size size,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  addTearDown(provider.dispose);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: provider,
      child: MaterialApp(theme: AppTheme.lightTheme, home: const ChatbotPage()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final fonts = FontLoader('Poppins')
      ..addFont(rootBundle.load('assets/fonts/Poppins-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Poppins-Medium.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Poppins-SemiBold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Poppins-Bold.ttf'));
    await fonts.load();
  });

  for (final dark in [false, true]) {
    testWidgets(
      'compact chat keeps a single input surface and clears keyboard (${dark ? "dark" : "light"})',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        addTearDown(tester.view.resetPadding);
        final provider = ChatbotProvider(
          storage: SecureStorageService(),
          history: EmptyChatHistory(),
        );
        addTearDown(provider.dispose);
        final mascot = MascotProvider();
        addTearDown(mascot.dispose);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: provider),
              ChangeNotifierProvider.value(value: mascot),
            ],
            child: MaterialApp(
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              home: const ChatbotPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(ElyriiHeaderBar), findsOneWidget);
        final surface = find.byKey(const ValueKey('chat-surface'));
        final composer = find.byKey(const ValueKey('chat-composer'));
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        final welcomeNotice = find.text(
          'Elyrii est une IA et ne remplace pas un professionnel de santé.',
        );
        final noticeGap =
            tester.getTopLeft(composer).dy -
            tester.getBottomLeft(welcomeNotice).dy;
        expect(noticeGap, inInclusiveRange(0, 32));
        tester.view.physicalSize = const Size(320, 568);
        await tester.pumpAndSettle();
        final expandedTop = tester.getTopLeft(surface).dy;
        final viewer = find.byType(Mascot3DViewer);
        expect(expandedTop, greaterThan(ElyriiHeaderBar.rowExtent));
        expect(
          tester.widget<Mascot3DViewer>(viewer).config.assetPath,
          'assets/optimized/mascot_wardrobe.glb',
        );
        final input = find.byType(TextField);
        final decoration = tester.widget<TextField>(input).decoration!;
        expect(decoration.filled, isFalse);
        final hintLuminance = decoration.hintStyle!.color!.computeLuminance();
        final background =
            (tester.widget<Container>(composer).decoration! as BoxDecoration)
                .color!
                .computeLuminance();
        final contrast = dark
            ? (hintLuminance + .05) / (background + .05)
            : (background + .05) / (hintLuminance + .05);
        expect(contrast, greaterThanOrEqualTo(4.5));
        expect(decoration.enabledBorder, InputBorder.none);
        expect(decoration.focusedBorder, InputBorder.none);
        final singleLineHeight = tester.getSize(composer).height;
        expect(singleLineHeight, lessThanOrEqualTo(96));

        final field = tester.widget<TextField>(input);
        final editable = tester.state<EditableTextState>(
          find.byType(EditableText),
        );
        tester.testTextInput.log.clear();
        if (dark) {
          await tester.tap(input);
        } else {
          await tester.tap(find.text('Ma journée'));
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        final transitionTop = tester.getTopLeft(surface).dy;
        expect(transitionTop, lessThan(expandedTop));
        expect(viewer, findsOneWidget);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(surface).dy, lessThan(transitionTop));
        expect(viewer, findsNothing);
        expect(
          tester.state<EditableTextState>(find.byType(EditableText)),
          same(editable),
        );
        expect(
          tester.testTextInput.log.map((call) => call.method),
          isNot(contains(anyOf('TextInput.hide', 'TextInput.clearClient'))),
        );
        expect(find.text('Ma journée'), findsNothing);
        expect(find.text('Discuter avec Elyrii'), findsNothing);
        expect(find.text('De quoi veux-tu parler ?'), findsOneWidget);
        expect(field.focusNode!.hasFocus, isTrue);
        expect(
          tester.widget<TextField>(input).controller,
          same(field.controller),
        );
        final compactTop = tester.getTopLeft(surface).dy;
        expect(compactTop, lessThan(expandedTop * .5));
        expect(provider.messages, isEmpty);
        expect(
          tester.widget<TextField>(input).controller!.text,
          dark ? '' : 'J’aimerais parler de ma journée',
        );

        // AppShell reserves the dock while closed and drops it on the first IME frame.
        tester.view.padding = const FakeViewPadding(bottom: 68);
        await tester.pump();
        final restingBottom = tester.getBottomRight(composer).dy;
        tester.view.resetPadding();
        for (final inset in [32.0, 120.0, 260.0]) {
          tester.view.viewInsets = FakeViewPadding(bottom: inset);
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.getTopLeft(surface).dy, closeTo(compactTop, 1));
          expect(
            tester.getBottomRight(composer).dy,
            closeTo(inset == 32 ? restingBottom : 568 - inset - 8, 1),
          );
          expect(field.focusNode!.hasFocus, isTrue);
        }
        await tester.enterText(
          input,
          'Une première ligne\nUne deuxième ligne\nUne troisième ligne',
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getSize(composer).height, greaterThan(singleLineHeight));
        expect(tester.getBottomRight(composer).dy, closeTo(568 - 260 - 8, 1));
        expect(find.text('Ma journée'), findsNothing);
        await tester.enterText(
          input,
          'Test du mot suicide\nLigne 2\nLigne 3\nLigne 4\nLigne 5',
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getBottomRight(composer).dy, closeTo(568 - 260 - 8, 1));
        await tester.enterText(input, '');
        tester.view.resetViewInsets();
        tester.widget<TextField>(input).focusNode!.unfocus();
        await tester.pumpAndSettle();
        expect(viewer, findsNothing);
        await provider.startNewConversation();
        await tester.pumpAndSettle();
        expect(viewer, findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('a multiline composer stays above the landscape keyboard', (
    tester,
  ) async {
    final provider = ChatbotProvider(
      storage: SecureStorageService(),
      history: EmptyChatHistory(),
      initialOwner: 'fixture',
    );
    await _showChat(tester, provider, const Size(844, 390));
    final input = find.byType(TextField);
    await tester.enterText(input, 'Bonjour\nUne ligne\nEncore une ligne');
    tester.view.viewInsets = const FakeViewPadding(bottom: 230);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester.getBottomRight(find.byKey(const ValueKey('chat-composer'))).dy,
      lessThanOrEqualTo(152),
    );
    expect(
      tester.widget<TextField>(input).controller!.text,
      endsWith('Encore une ligne'),
    );
    expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
  });

  testWidgets(
    'a completed send leaves the identical draft in a new chat untouched',
    (tester) async {
      final connecting = Completer<void>();
      final provider = ChatbotProvider(
        storage: SecureStorageService(),
        history: _WritableHistory(),
        initialOwner: 'fixture',
        authorizeConnection: () => connecting.future,
        connector: (uri, {token}) async => throw StateError('offline'),
      );
      await _showChat(tester, provider, const Size(390, 844));
      final input = find.byType(TextField);
      final send = find.byTooltip('Envoyer le message');
      await tester.enterText(input, 'Bonjour');
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pump();
      final oldId = provider.activeSessionId;
      await tester.tap(find.byTooltip('Actions de conversation'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nouvelle conversation'));
      await tester.pumpAndSettle();

      await tester.enterText(input, 'Bonjour');
      await tester.pumpAndSettle();
      expect(provider.activeSessionId, isNot(oldId));
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.arrow_upward_rounded),
            )
            .onPressed,
        isNotNull,
      );
      connecting.complete();
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(input).controller!.text, 'Bonjour');
      expect(provider.messages, isEmpty);
      expect(provider.error, isNull);
    },
  );

  testWidgets(
    'dismiss keyboard header button and tapping conversation area unfocus chat input',
    (tester) async {
      final provider = ChatbotProvider(
        storage: SecureStorageService(),
        history: EmptyChatHistory(),
        initialOwner: 'fixture',
      );
      await _showChat(tester, provider, const Size(390, 844));

      final input = find.byType(TextField);
      final dismissButton = find.byTooltip('Fermer le clavier');

      expect(dismissButton, findsNothing);
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isFalse);

      // Focus input and open keyboard: header dismiss button appears.
      await tester.tap(input);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      expect(dismissButton, findsOneWidget);

      // Tapping header dismiss button unfocuses input and hides the button once keyboard closes.
      await tester.tap(dismissButton);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isFalse);
      expect(dismissButton, findsNothing);

      // Focus input again (without keyboard inset) and tap the conversation area above ChatComposer.
      await tester.tap(input);
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      expect(dismissButton, findsOneWidget);

      await tester.tap(find.text('De quoi veux-tu parler ?'));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isFalse);
      expect(dismissButton, findsNothing);
    },
  );
}
