import 'dart:async';
import 'dart:convert';

import 'package:elyrii_app/core/config/api_config.dart';
import 'package:elyrii_app/core/network/api_client.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/features/auth/data/native_identity.dart';
import 'package:elyrii_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

String token(String owner) {
  final payload = base64Url.encode(
    utf8.encode(
      jsonEncode({
        'userId': owner,
        'email': 'owner@example.test',
        'exp':
            DateTime.now()
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch ~/
            1000,
      }),
    ),
  );
  return 'header.$payload.signature';
}

void main() {
  late SecureStorageService storage;
  late ApiClient client;
  late AuthProvider auth;
  const identity = NativeIdentity(
    IdentityProvider.google,
    'google-fixture-token',
    email: 'owner@example.test',
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    ApiConfig.setBaseUrl('http://localhost:3000');
    storage = SecureStorageService();
  });
  void connect(Future<http.Response> Function(http.Request) handler) {
    client = ApiClient(storage: storage, client: MockClient(handler));
    auth = AuthProvider(client: client, storage: storage);
    addTearDown(() {
      auth.dispose();
      client.dispose();
    });
  }

  http.Response session(String prefix) => http.Response(
    jsonEncode({'token': token('owner'), 'refreshToken': '$prefix-refresh'}),
    200,
  );
  http.Response collision() => http.Response(
    jsonEncode({
      'error': 'Link required',
      'code': 'GOOGLE_ACCOUNT_LINK_REQUIRED',
    }),
    409,
  );

  test('existing account links Google only after password proof, before publishing a session', () async {
    var linked = false;
    connect((request) async {
      switch (request.url.path) {
        case '/auth/oauth/google':
          return collision();
        case '/auth/login':
          return session('password');
        case '/auth/oauth/google/link':
          expect(auth.isAuthenticated, isFalse);
          expect(await storage.getAccessToken(), isNull);
          expect(request.headers['Authorization'], 'Bearer ${token('owner')}');
          expect(jsonDecode(request.body), {'idToken': identity.idToken});
          linked = true;
          return session('linked');
        default:
          return http.Response('{}', 200);
      }
    });
    expect(await auth.signInWith(identity), isFalse);
    expect(auth.googleLinkRequired, isTrue);
    expect(auth.googleLinkEmail, 'owner@example.test');
    expect(
      await auth.login(email: 'owner@example.test', password: 'LocalSecret123'),
      isTrue,
    );
    expect(linked, isTrue);
    expect(auth.isAuthenticated, isTrue);
    expect(auth.googleLinkRequired, isFalse);
    expect(await storage.getRefreshToken(), 'linked-refresh');
  });

  test(
    'wrong password preserves the pending Google link for a retry',
    () async {
      var attempts = 0;
      connect((request) async {
        if (request.url.path == '/auth/oauth/google') return collision();
        if (request.url.path == '/auth/login' && attempts++ == 0) {
          return http.Response('{"message":"invalid credentials"}', 401);
        }
        return session('linked');
      });
      await auth.signInWith(identity);
      expect(
        await auth.login(email: 'owner@example.test', password: 'wrong'),
        isFalse,
      );
      expect(auth.googleLinkRequired, isTrue);
      expect(
        await auth.login(
          email: 'owner@example.test',
          password: 'LocalSecret123',
        ),
        isTrue,
      );
      expect(auth.googleLinkRequired, isFalse);
    },
  );

  test('failed link revokes its temporary password session and stores no credentials', () async {
    var revoked = false;
    connect((request) async {
      switch (request.url.path) {
        case '/auth/oauth/google':
          return collision();
        case '/auth/login':
          return session('temporary');
        case '/auth/oauth/google/link':
          return http.Response(
            '{"code":"GOOGLE_ALREADY_LINKED","error":"Conflict"}',
            409,
          );
        case '/auth/logout':
          revoked = true;
          return http.Response('{}', 200);
        default:
          return http.Response('{}', 200);
      }
    });
    await auth.signInWith(identity);
    expect(
      await auth.login(email: 'owner@example.test', password: 'LocalSecret123'),
      isFalse,
    );
    expect(revoked, isTrue);
    expect(auth.isAuthenticated, isFalse);
    expect(await storage.getAccessToken(), isNull);
    expect(await storage.getRefreshToken(), isNull);
    await auth.clearLocalSession();
    expect(auth.googleLinkRequired, isFalse);
  });

  test('logout during password proof cancels linking and cannot restore the account', () async {
    final response = Completer<http.Response>();
    final started = Completer<void>();
    var links = 0;
    connect((request) async {
      if (request.url.path == '/auth/oauth/google') return collision();
      if (request.url.path == '/auth/login') {
        started.complete();
        return response.future;
      }
      if (request.url.path == '/auth/oauth/google/link') links++;
      return http.Response('{}', 200);
    });
    await auth.signInWith(identity);
    final signingIn = auth.login(
      email: 'owner@example.test',
      password: 'LocalSecret123',
    );
    await started.future;
    await auth.logout();
    response.complete(session('cancelled'));
    expect(await signingIn, isFalse);
    expect(links, 0);
    expect(auth.isAuthenticated, isFalse);
    expect(auth.googleLinkRequired, isFalse);
    expect(await storage.getAccessToken(), isNull);
  });
  test(
    'the user can cancel linking and continue with ordinary password login',
    () async {
      var links = 0;
      connect((request) async {
        if (request.url.path == '/auth/oauth/google') return collision();
        if (request.url.path == '/auth/oauth/google/link') links++;
        return session('password');
      });
      await auth.signInWith(identity);
      expect(auth.googleLinkRequired, isTrue);
      auth.cancelGoogleLink();
      expect(auth.googleLinkRequired, isFalse);
      expect(
        await auth.login(
          email: 'owner@example.test',
          password: 'LocalSecret123',
        ),
        isTrue,
      );
      expect(links, 0);
    },
  );
}
