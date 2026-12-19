import 'dart:convert';
import 'dart:io';

import 'package:elyrii_app/app/app_dependencies.dart';
import 'package:elyrii_app/core/network/api_client.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/core/services/theme_provider.dart';
import 'package:elyrii_app/core/storage/local_database.dart';
import 'package:elyrii_app/features/chatbot/data/entities/chat_message.dart';
import 'package:elyrii_app/features/chatbot/data/entities/chat_session.dart';
import 'package:elyrii_app/features/chatbot/data/repositories/chat_history_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('restoring the app opens an empty chat and retrieves old messages only on selection', () async {
    const owner = 'edb8e404-af0f-48e4-829e-8e7c596e3c74';
    final claims = base64Url.encode(
      utf8.encode(
        jsonEncode({
          'sub': owner,
          'exp':
              DateTime.now()
                  .add(const Duration(days: 1))
                  .millisecondsSinceEpoch ~/
              1000,
        }),
      ),
    );
    FlutterSecureStorage.setMockInitialValues({
      'user_id': owner,
      'access_token': 'header.$claims.signature',
      'refresh_token': 'fixture',
    });
    final directory = await Directory.systemTemp.createTemp(
      'elyrii-chat-restart-',
    );
    final previousPath = LocalDatabase.pathOverride;
    LocalDatabase.pathOverride = (name) => '${directory.path}/$name';
    addTearDown(() async {
      LocalDatabase.pathOverride = previousPath;
      await directory.delete(recursive: true);
    });
    final history = ChatHistoryService();
    final previous = ChatSession.create();
    try {
      await history.append(owner, previous, ChatMessage.user('Ma journée'));
      await history.append(owner, previous, ChatMessage.ai('Je t’écoute.'));
    } finally {
      await history.close();
    }

    var messageRequests = 0;
    final storage = SecureStorageService();
    final app = AppDependencies(
      storage: storage,
      theme: ThemeProvider(),
      api: ApiClient(
        storage: storage,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/chat/history')) messageRequests++;
          return http.Response('{}', 503);
        }),
      ),
    );
    addTearDown(() async {
      app.dispose();
      await app.chat.flushed;
      await app.history.close();
      await app.journalStore.close();
    });
    await app.initialize();
    await app.chat.ready;
    expect(app.auth.accountId, owner);
    final fresh = app.chat.activeSessionId;
    expect(fresh, isNotNull);
    expect(fresh, isNot(previous.id));
    expect(app.chat.messages, isEmpty);
    expect(app.chat.conversations.single.id, previous.id);
    expect(messageRequests, 0);
    expect(await app.chat.loadSession(previous.id), isTrue);
    expect(app.chat.messages.map((m) => m.content), [
      'Ma journée',
      'Je t’écoute.',
    ]);
    expect(messageRequests, 1);
    await app.chat.onUserChanged(owner);
    expect(app.chat.activeSessionId, previous.id);
  });
}
