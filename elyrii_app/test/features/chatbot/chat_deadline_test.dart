import 'dart:async';
import 'dart:convert';

import 'package:elyrii_app/core/localization/app_dates.dart';
import 'package:elyrii_app/core/network/api_client.dart';
import 'package:elyrii_app/core/network/chat/chat_connection.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/features/chatbot/data/entities/chat_message.dart';
import 'package:elyrii_app/features/chatbot/data/entities/chat_session.dart';
import 'package:elyrii_app/features/chatbot/data/repositories/chat_history_service.dart';
import 'package:elyrii_app/features/chatbot/data/repositories/connected_chat_history.dart';
import 'package:elyrii_app/features/chatbot/presentation/providers/chatbot_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Storage extends SecureStorageService {
  static const owner = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';

  @override
  Future<String?> getUserId() async => owner;
  @override
  Future<String?> getAccessToken() async => 'fixture';
}

class _Connection implements ChatConnection {
  final input = StreamController<Object?>.broadcast(sync: true);
  final sent = <Map<String, dynamic>>[];
  @override
  Stream<Object?> get frames => input.stream;
  bool broken = false;
  @override
  void send(String payload) {
    if (broken) throw StateError('Socket closed');
    sent.add(jsonDecode(payload) as Map<String, dynamic>);
  }

  @override
  Future<void> close() async {
    if (!input.isClosed) await input.close();
  }

  void reply(Map<String, dynamic> request, String message) =>
      input.add(jsonEncode({...request, 'type': 'reply', 'message': message}));
}

void main() {
  test('an interrupted message is retryable after a cold start', () async {
    final history = ChatHistoryService();
    final session = ChatSession.create();
    final message = ChatMessage.user('Interrupted');
    await history.append(_Storage.owner, session, message);
    final chat = ChatbotProvider(
      storage: _Storage(),
      initialOwner: _Storage.owner,
      history: history,
    );
    addTearDown(() async {
      chat.dispose();
      await history.close();
    });
    await chat.ready;
    expect(await chat.loadSession(session.id), isTrue);
    expect(chat.messages.single.id, message.id);
    expect(chat.messages.single.delivery, MessageDelivery.failed);
    expect(chat.isTyping, isFalse);
  });

  test(
    'history preserves live attempts and retries after a socket error',
    () async {
      final connection = _Connection();
      final storage = _Storage();
      var status = 'pending';
      final api = ApiClient(
        storage: storage,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/conversations')) {
            return http.Response('[]', 200);
          }
          final source = connection.sent.first;
          return http.Response(
            jsonEncode([
              {
                'id': source['messageId'],
                'conversationId': source['conversationId'],
                'userId': _Storage.owner,
                'role': 'user',
                'message': source['message'],
                'createdAt': '2026-09-18T12:00:00Z',
                'delivery': status,
              },
            ]),
            200,
          );
        }),
      );
      final history = ConnectedChatHistory(client: api);
      final chat = ChatbotProvider(
        storage: storage,
        initialOwner: _Storage.owner,
        history: history,
        connector: (uri, {token}) async => connection,
      );
      addTearDown(() async {
        chat.dispose();
        await chat.flushed;
        await history.close();
        api.dispose();
      });
      await chat.ready;
      await chat.sendMessage('Fixture');
      final source = connection.sent.single;
      final id = chat.messages.single.id;
      final session = chat.activeSessionId!;
      Future<void> reopen() async {
        await chat.startNewConversation();
        expect(await chat.loadSession(session), isTrue);
      }

      await reopen();
      expect(chat.messages.single.delivery, MessageDelivery.pending);
      expect(
        (await history.messages(_Storage.owner, session)).single.delivery,
        MessageDelivery.pending,
      );
      await chat.retryMessage(id);
      expect(connection.sent, hasLength(1));
      connection.input.add(jsonEncode({...source, 'type': 'error'}));
      await chat.flushed;
      expect(chat.messages.single.delivery, MessageDelivery.failed);
      await reopen();
      expect(chat.messages.single.delivery, MessageDelivery.failed);
      expect(
        (await history.messages(_Storage.owner, session)).single.delivery,
        MessageDelivery.failed,
      );
      await chat.retryMessage(id);
      expect(connection.sent, hasLength(2));
      expect(connection.sent.last['messageId'], id);
      expect(connection.sent.last['requestId'], isNot(source['requestId']));
      await reopen();
      expect(chat.messages.single.delivery, MessageDelivery.pending);
      connection.input.add(
        jsonEncode({...connection.sent.last, 'type': 'error'}),
      );
      status = 'delivered';
      await reopen();
      expect(chat.messages.single.delivery, MessageDelivery.delivered);
    },
  );

  test('chat compares local calendar dates across the spring clock change', () {
    final today = DateTime(2026, 3, 30, 0, 5);
    final yesterday = DateTime(2026, 3, 29, 23, 55);
    expect(AppDates.chatDay(today.toUtc(), today), 'Aujourd’hui');
    expect(AppDates.chatDay(yesterday.toUtc(), today), 'Hier');
    expect(AppDates.chatDay(yesterday, today, history: true), 'Hier');
    expect(
      AppDates.chatDay(DateTime(2026, 3, 24), today, history: true),
      'Il y a 6 jours',
    );
    expect(
      AppDates.chatDay(DateTime(2026, 3, 23), today, history: true),
      isNot(contains('Il y a')),
    );
    expect(
      AppDates.chatDay(DateTime(2026, 3, 31), today, history: true),
      isNot(contains('Il y a')),
    );
  });

  test('one typing turn per uninterrupted batch of replies, scoped to a conversation', () async {
    final connection = _Connection();
    final history = ChatHistoryService(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    final chat = ChatbotProvider(
      storage: _Storage(),
      initialOwner: _Storage.owner,
      history: history,
      connector: (uri, {token}) async => connection,
    );
    addTearDown(() async {
      chat.dispose();
      await chat.flushed;
      await history.close();
    });
    await chat.ready;
    await chat.sendMessage('First');
    final firstSession = chat.activeSessionId!;
    expect(chat.typingTurn, 0);
    await chat.sendMessage('Overlapping');
    expect(chat.typingTurn, 0);
    connection.reply(connection.sent[1], 'Reply 2');
    expect(chat.isTyping, isTrue);
    expect(chat.typingTurn, 0);
    connection.reply(connection.sent[0], 'Reply 1');
    expect(chat.isTyping, isFalse);
    await chat.sendMessage('Next');
    expect(chat.typingTurn, 1);
    await chat.startNewConversation();
    await chat.sendMessage('Another session');
    expect(chat.typingTurn, 0);
    expect(await chat.loadSession(firstSession), isTrue);
    expect(chat.isTyping, isTrue);
    expect(chat.typingTurn, 1);
  });

  test('a disconnect fails all pending messages in one view update', () async {
    final connection = _Connection();
    final history = ChatHistoryService(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    final provider = ChatbotProvider(
      storage: SecureStorageService(),
      history: history,
      connector: (uri, {token}) async => connection,
    );
    addTearDown(() async {
      provider.dispose();
      await provider.flushed;
      await history.close();
    });
    await provider.ready;
    await provider.sendMessage('Un');
    await provider.sendMessage('Deux');
    expect(provider.isTyping, isTrue);
    var updates = 0;
    provider.addListener(() => updates++);
    await provider.disconnect();
    expect(updates, 1);
    expect(provider.isTyping, isFalse);
    expect(provider.messages.map((m) => m.delivery), [
      MessageDelivery.failed,
      MessageDelivery.failed,
    ]);
    await provider.flushed;
    expect(provider.messages.map((m) => provider.messageIndex(m.id)), [0, 1]);
  });

  test('a broken socket is replaced on explicit retry with the original message id', () async {
    final first = _Connection()..broken = true;
    final second = _Connection();
    final history = ChatHistoryService(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    var attempts = 0;
    final provider = ChatbotProvider(
      storage: SecureStorageService(),
      history: history,
      connector: (uri, {token}) async => attempts++ == 0 ? first : second,
    );
    addTearDown(() async {
      provider.dispose();
      await provider.flushed;
      await history.close();
    });
    await provider.ready;
    await provider.sendMessage('Question');
    expect(provider.isConnected, isFalse);
    expect(provider.messages.single.delivery, MessageDelivery.failed);
    expect(first.input.isClosed, isTrue);
    expect(attempts, 1);
    final id = provider.messages.single.id;
    await provider.retryMessage(id);
    expect(second.sent.single['messageId'], id);
    second.reply(second.sent.single, 'Réponse');
    expect(provider.messages.map((e) => e.content), ['Question', 'Réponse']);
  });

  test('missing reply expires, persists failure and retries without duplicating the user message', () async {
    final socket = _Connection();
    final history = ChatHistoryService(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    final provider = ChatbotProvider(
      storage: SecureStorageService(),
      history: history,
      connector: (uri, {token}) async => socket,
      replyTimeout: const Duration(milliseconds: 60),
    );
    addTearDown(() async {
      provider.dispose();
      await socket.close();
      await provider.flushed;
      await history.close();
    });
    await provider.ready;
    expect(await provider.sendMessage('x' * 16001), isFalse);
    expect(provider.messages, isEmpty);
    expect(socket.sent, isEmpty);
    expect(provider.error, contains('16 000'));
    expect(await provider.sendMessage('Question'), isTrue);
    expect(provider.error, isNull);
    final first = socket.sent.single;
    expect(provider.isTyping, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(provider.isTyping, isFalse);
    expect(provider.messages.single.delivery, MessageDelivery.failed);
    await provider.flushed;
    expect(
      (await history.messages(
        'local-guest',
        provider.activeSessionId!,
      )).single.delivery,
      MessageDelivery.failed,
    );
    await provider.retryMessage(provider.messages.single.id);
    final second = socket.sent.last;
    expect(second['requestId'], isNot(first['requestId']));
    expect(provider.messages, hasLength(1));
    socket.reply(first, 'Late old reply');
    socket.reply(second, 'New reply');
    await Future<void>.delayed(Duration.zero);
    expect(provider.messages.map((m) => m.content), ['Question', 'New reply']);
    expect(provider.messages.first.delivery, MessageDelivery.delivered);
    expect(provider.isTyping, isFalse);
  });
  test(
    'account switch cancels deadlines and never sends an old-account draft',
    () async {
      final socket = _Connection();
      final gate = Completer<ChatConnection>();
      final history = ChatHistoryService(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      final provider = ChatbotProvider(
        storage: SecureStorageService(),
        history: history,
        initialOwner: 'alice',
        connector: (uri, {token}) => gate.future,
        replyTimeout: const Duration(milliseconds: 60),
      );
      addTearDown(() async {
        provider.dispose();
        await socket.close();
        await provider.flushed;
        await history.close();
      });
      await provider.ready;
      final sending = provider.sendMessage('Alice private draft');
      await provider.flushed;
      await Future<void>.delayed(Duration.zero);
      await provider.onUserChanged('bob');
      gate.complete(socket);
      await sending;
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(socket.sent, isEmpty);
      expect(provider.messages, isEmpty);
      expect(provider.isTyping, isFalse);
    },
  );
}
