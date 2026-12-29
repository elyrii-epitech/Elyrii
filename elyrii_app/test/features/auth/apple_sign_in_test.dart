import 'dart:convert';

import 'package:elyrii_app/core/network/api_client.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/features/auth/data/native_identity.dart';
import 'package:elyrii_app/features/auth/presentation/pages/login_page.dart';
import 'package:elyrii_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:elyrii_app/features/mascot/presentation/providers/mascot_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

String token(String session) {
  final payload = base64Url.encode(
    utf8.encode(
      '{"userId":"owner","email":"owner@example.test","exp":4102444800}',
    ),
  );
  return 'header.$payload.$session';
}

http.Response session(String name) => http.Response(
  jsonEncode({'token': token(name), 'refreshToken': '$name-refresh'}),
  200,
);

http.Response refusal(int status, String code) =>
    http.Response(jsonEncode({'error': 'Server text', 'code': code}), status);

// google_link_test.dart covers the linking rules that both providers share.
void main() {
  const identity = NativeIdentity(
    IdentityProvider.apple,
    'apple-fixture-token',
    firstName: 'Camille',
    email: 'owner@example.test',
  );
  late SecureStorageService storage;
  late AuthProvider auth;
  late List<http.Request> requests;

  void connect(Map<String, http.Response> answers) {
    FlutterSecureStorage.setMockInitialValues({});
    requests = [];
    storage = SecureStorageService();
    final client = ApiClient(
      storage: storage,
      client: MockClient((request) async {
        requests.add(request);
        return answers[request.url.path] ?? http.Response('{}', 200);
      }),
    );
    auth = AuthProvider(client: client, storage: storage);
    addTearDown(() {
      auth.dispose();
      client.dispose();
    });
  }

  test('an existing account links Apple only after password proof', () async {
    connect({
      '/auth/oauth/apple': refusal(409, 'APPLE_ACCOUNT_LINK_REQUIRED'),
      '/auth/login': session('password'),
      '/auth/oauth/apple/link': session('linked'),
    });

    expect(await auth.signInWith(identity), isFalse);
    expect(auth.isAuthenticated, isFalse);
    expect(auth.linkProvider, IdentityProvider.apple);
    expect(auth.linkEmail, 'owner@example.test');
    expect(auth.error, contains('mot de passe pour y associer Apple'));
    expect(await storage.getAccessToken(), isNull);
    // The server reads the address from the token, so the app never sends it.
    expect(jsonDecode(requests.single.body), {
      'idToken': identity.idToken,
      'firstName': 'Camille',
    });

    expect(
      await auth.login(email: 'owner@example.test', password: 'LocalSecret123'),
      isTrue,
    );
    expect(requests.map((request) => request.url.path).take(4), [
      '/auth/oauth/apple',
      '/auth/login',
      '/auth/oauth/apple/link',
      '/auth/logout',
    ]);
    final link = requests[2];
    final logout = requests[3];
    expect(link.headers['Authorization'], 'Bearer ${token('password')}');
    expect(jsonDecode(link.body), {'idToken': identity.idToken});
    expect(jsonDecode(logout.body), {'refreshToken': 'password-refresh'});
    expect(auth.linkProvider, isNull);
    expect(await storage.getAccessToken(), token('linked'));
  });

  for (final (status, code, message) in [
    (401, 'APPLE_INVALID_TOKEN', 'La connexion Apple a expiré'),
    (403, 'APPLE_EMAIL_SIGNUP_REQUIRED', 'Crée un compte Elyrii'),
    (403, 'APPLE_EMAIL_VERIFICATION_REQUIRED', 'Confirme ton adresse email'),
    (403, 'APPLE_EMAIL_MISMATCH', 'correspond à ton adresse Apple'),
    (409, 'APPLE_ALREADY_LINKED', 'déjà associé à un autre compte'),
    (503, 'APPLE_NOT_CONFIGURED', 'temporairement indisponible'),
    (503, 'APPLE_UNAVAILABLE', 'temporairement indisponible'),
  ]) {
    test('$code is explained without opening a session or a link', () async {
      connect({'/auth/oauth/apple': refusal(status, code)});
      expect(await auth.signInWith(identity), isFalse);
      expect(auth.error, contains(message));
      expect(
        auth.status,
        code == 'APPLE_EMAIL_VERIFICATION_REQUIRED'
            ? AuthStatus.awaitingVerification
            : AuthStatus.unauthenticated,
      );
      expect(auth.linkProvider, isNull);
      expect(await storage.getAccessToken(), isNull);
    });
  }

  testWidgets('the login page offers to continue without linking Apple', (
    tester,
  ) async {
    connect({'/auth/oauth/apple': refusal(409, 'APPLE_ACCOUNT_LINK_REQUIRED')});
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider(create: (_) => MascotProvider()),
        ],
        child: const MaterialApp(
          home: LoginPage(initialEmail: 'owner@example.test'),
        ),
      ),
    );
    final skip = find.text('Continuer sans associer Apple');
    expect(skip, findsNothing);

    await auth.signInWith(identity);
    await tester.pumpAndSettle();
    await tester.ensureVisible(skip);
    await tester.tap(skip);
    await tester.pumpAndSettle();
    expect(auth.linkProvider, isNull);
    expect(skip, findsNothing);
  });
}
