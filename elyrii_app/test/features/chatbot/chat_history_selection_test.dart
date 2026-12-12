import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/core/theme/app_theme.dart';
import 'package:elyrii_app/features/chatbot/data/entities/chat_message.dart';
import 'package:elyrii_app/features/chatbot/data/entities/chat_session.dart';
import 'package:elyrii_app/features/chatbot/presentation/pages/chatbot_page.dart';
import 'package:elyrii_app/features/chatbot/presentation/providers/chatbot_provider.dart';
import 'package:elyrii_app/features/chatbot/presentation/widgets/chat_history_sheet.dart';

import '../../support/empty_chat_history.dart';

class _Storage extends SecureStorageService {
  @override
  Future<String?> getUserId() async => 'widget-test';
}

class _History extends EmptyChatHistory {
  final first = ChatSession.create().copyWith(
    title: 'Conversation A',
    messageCount: 1,
  );
  final second = ChatSession.create().copyWith(
    title: 'Conversation B',
    messageCount: 1,
  );
  Completer<void>? gate;
  bool fail = false;
  final changedOwners = <String>[];

  @override
  Future<void> importLegacy(String owner) async {
    changedOwners.add(owner);
  }

  @override
  Future<void> delete(String owner, String sessionId) async {
    changedOwners.add(owner);
  }

  @override
  Future<List<ChatSession>> sessions(
    String owner, {
    ChatSession? before,
  }) async => [first, second];
  @override
  Future<List<ChatMessage>> messages(
    String owner,
    String sessionId, {
    String? beforeId,
  }) async {
    await gate?.future;
    if (fail) throw StateError('Read failed');
    return [
      ChatMessage.user(sessionId == first.id ? 'Message A' : 'Message B'),
    ];
  }
}

void main() {
  test(
    'pending history actions do not transfer to a different account',
    () async {
      final history = _History();
      final provider = ChatbotProvider(
        storage: _Storage(),
        history: history,
        initialOwner: 'alice',
      );
      addTearDown(provider.dispose);
      await provider.ready;
      final removal = provider.deleteSession(history.first.id);
      final migration = provider.importLegacyHistory();
      await provider.onUserChanged('bob', openLatest: false);
      await Future.wait([removal, migration]);
      expect(history.changedOwners, isEmpty);
      expect(provider.conversations, hasLength(2));
    },
  );

  for (final switchAccount in [false, true]) {
    test(
      'a superseded chat read cannot report errors in the new chat (switchAccount=$switchAccount)',
      () async {
        final history = _History();
        final provider = ChatbotProvider(
          storage: _Storage(),
          history: history,
          initialOwner: 'alice',
        );
        addTearDown(provider.dispose);
        await provider.ready;
        history.gate = Completer<void>();
        final loading = provider.loadSession(history.first.id);
        await Future<void>.delayed(Duration.zero);
        expect(provider.loadingSession, isTrue);
        if (switchAccount) {
          await provider.onUserChanged('bob', openLatest: false);
        } else {
          await provider.startNewConversation();
        }
        final fresh = provider.activeSessionId;
        history.fail = true;
        history.gate!.complete();
        expect(await loading, isFalse);
        expect(provider.activeSessionId, fresh);
        expect(provider.error, isNull);
        expect(provider.loadingSession, isFalse);
      },
    );
  }
  for (final fail in [false, true]) {
    testWidgets(
      'history stays open while loading and preserves the draft (${fail ? 'failure' : 'success'})',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final history = _History();
        final provider = ChatbotProvider(storage: _Storage(), history: history);
        addTearDown(provider.dispose);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: provider,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const ChatbotPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final freshSession = provider.activeSessionId;
        expect(provider.messages, isEmpty);
        expect(provider.conversations.map((session) => session.id), [
          history.first.id,
          history.second.id,
        ]);
        expect(freshSession, isNot(anyOf(history.first.id, history.second.id)));
        await tester.enterText(find.byType(TextField), 'Brouillon conservé');
        await tester.tap(find.byTooltip('Historique des conversations'));
        await tester.pumpAndSettle();
        history.gate = Completer<void>();
        history.fail = fail;
        await tester.tap(find.text('Conversation B'));
        await tester.pump();
        expect(find.byType(ChatHistorySheet), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        expect(provider.activeSessionId, freshSession);
        expect(provider.loadingSession, isTrue);
        history.gate!.complete();
        await tester.pumpAndSettle();
        expect(provider.loadingSession, isFalse);
        if (fail) {
          expect(find.byType(ChatHistorySheet), findsOneWidget);
          expect(
            find.text('Impossible de charger cette conversation.'),
            findsWidgets,
          );
          // Dismiss manually after the failure; the draft must still be there.
          Navigator.of(tester.element(find.byType(ChatHistorySheet))).pop();
          await tester.pumpAndSettle();
          expect(provider.activeSessionId, freshSession);
        } else {
          expect(find.byType(ChatHistorySheet), findsNothing);
          expect(find.text('Message B'), findsOneWidget);
          expect(provider.activeSessionId, history.second.id);
        }
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'Brouillon conservé',
        );
        if (!fail) {
          await tester.tap(find.byTooltip('Historique des conversations'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Nouvelle conversation'));
          await tester.pumpAndSettle();
          expect(provider.messages, isEmpty);
          expect(provider.activeSessionId, isNot(history.second.id));
          expect(
            tester.widget<TextField>(find.byType(TextField)).controller!.text,
            isEmpty,
          );
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
