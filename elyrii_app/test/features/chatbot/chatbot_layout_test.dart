import 'dart:async';

import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/features/chatbot/data/entities/chat_message.dart';
import 'package:elyrii_app/features/chatbot/data/entities/chat_session.dart';
import 'package:elyrii_app/core/theme/app_theme.dart';
import 'package:elyrii_app/core/widgets/elyrii_page_header.dart';
import 'package:elyrii_app/core/widgets/mascot_3d_viewer.dart';
import 'package:elyrii_app/core/widgets/mascot_poster.dart';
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
  Size size, {
  double textScale = 1.0,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  addTearDown(provider.dispose);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: provider,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const ChatbotPage(),
      ),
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
        final poster = find.byType(MascotPoster);
        expect(expandedTop, greaterThan(ElyriiHeaderBar.rowExtent));
        expect(
          tester.widget<Mascot3DViewer>(viewer).config.assetPath,
          'assets/optimized/mascot_wardrobe.glb',
        );
        expect(
          find.ancestor(of: viewer, matching: find.byType(Opacity)),
          findsNothing,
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
        expect(viewer, findsNothing);
        expect(poster, findsOneWidget);
        final fadeOpacity = tester
            .widget<Opacity>(
              find.ancestor(of: poster, matching: find.byType(Opacity)).first,
            )
            .opacity;
        expect(fadeOpacity, inExclusiveRange(0.0, 1.0));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(surface).dy, lessThan(transitionTop));
        expect(viewer, findsNothing);
        expect(poster, findsNothing);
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
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 140));
        expect(viewer, findsNothing);
        expect(poster, findsOneWidget);
        await tester.pumpAndSettle();
        expect(viewer, findsOneWidget);
        expect(
          find.ancestor(of: viewer, matching: find.byType(Opacity)),
          findsNothing,
        );
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'undo new chat restores unsent text without replacing a newer draft',
    (tester) async {
      final provider = ChatbotProvider(
        storage: SecureStorageService(),
        history: EmptyChatHistory(),
        initialOwner: 'fixture',
      );
      await _showChat(tester, provider, const Size(390, 844));
      final input = find.byType(TextField);
      for (final replacement in ['', 'Plus récent']) {
        await tester.enterText(input, 'Brouillon');
        await tester.tap(find.byTooltip('Nouvelle conversation'));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(input).controller!.text, isEmpty);
        if (replacement.isNotEmpty) await tester.enterText(input, replacement);
        if (replacement.isEmpty) {
          await tester.tap(find.text('Annuler'));
        } else {
          await tester.pump();
          expect(find.text('Annuler'), findsNothing);
        }
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(input).controller!.text,
          replacement.isEmpty ? 'Brouillon' : replacement,
        );
      }
    },
  );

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
    final header = find.byType(ElyriiHeaderBar);
    final composer = find.byKey(const ValueKey('chat-composer'));
    expect(header, findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('chat-surface'))).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(header).dy),
    );
    expect(
      tester.getTopLeft(composer).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(header).dy),
    );
    expect(tester.getBottomRight(composer).dy, lessThanOrEqualTo(152));
    expect(
      tester.widget<TextField>(input).controller!.text,
      endsWith('Encore une ligne'),
    );
    expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
  });

  testWidgets(
    'tight landscape with status bar clears header and keeps composer interactive',
    (tester) async {
      final provider = ChatbotProvider(
        storage: SecureStorageService(),
        history: EmptyChatHistory(),
        initialOwner: 'fixture',
      );
      tester.view.padding = const FakeViewPadding(top: 24);
      await _showChat(tester, provider, const Size(844, 390));
      final input = find.byType(TextField);
      final editable = tester.state<EditableTextState>(
        find.byType(EditableText),
      );
      await tester.enterText(input, 'Bonjour\nLigne 2\nLigne 3');
      tester.view.viewInsets = const FakeViewPadding(bottom: 230);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final composer = find.byKey(const ValueKey('chat-composer'));
      expect(find.byType(ElyriiHeaderBar), findsNothing);
      expect(tester.getTopLeft(composer).dy, greaterThanOrEqualTo(24));
      expect(tester.getBottomRight(composer).dy, lessThanOrEqualTo(152));
      expect(
        tester.state<EditableTextState>(find.byType(EditableText)),
        same(editable),
      );
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);

      expect(
        find.byTooltip('Envoyer le message').hitTestable(),
        findsOneWidget,
      );
      await tester.tap(input);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);

      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.byType(ElyriiHeaderBar), findsOneWidget);
      await tester.tap(find.byTooltip('Nouvelle conversation'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(input).controller!.text,
        'Bonjour\nLigne 2\nLigne 3',
      );
    },
  );

  testWidgets(
    'enlarged text in landscape keeps full line height without clipping or overlap',
    (tester) async {
      final provider = ChatbotProvider(
        storage: SecureStorageService(),
        history: EmptyChatHistory(),
        initialOwner: 'fixture',
      );
      await _showChat(tester, provider, const Size(844, 390), textScale: 2.0);
      final input = find.byType(TextField);
      await tester.enterText(input, 'Bonjour Elyrii');
      tester.view.viewInsets = const FakeViewPadding(bottom: 230);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final header = find.byType(ElyriiHeaderBar);
      final composer = find.byKey(const ValueKey('chat-composer'));
      expect(header, findsOneWidget);
      expect(
        tester.getTopLeft(composer).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(header).dy),
      );
      expect(tester.getBottomRight(composer).dy, lessThanOrEqualTo(152));
      expect(
        tester.getSize(find.byType(EditableText)).height,
        greaterThanOrEqualTo(48),
      );

      await tester.enterText(
        input,
        'Bonjour Elyrii\nDeuxième ligne\nTroisième',
      );
      tester.view.padding = const FakeViewPadding(top: 24);
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(ElyriiHeaderBar), findsNothing);
      expect(tester.getTopLeft(composer).dy, greaterThanOrEqualTo(24));
      expect(tester.getBottomRight(composer).dy, lessThanOrEqualTo(132));
      expect(
        tester.getSize(find.byType(EditableText)).height,
        greaterThanOrEqualTo(48),
      );
    },
  );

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
      await tester.tap(find.byTooltip('Nouvelle conversation'));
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
