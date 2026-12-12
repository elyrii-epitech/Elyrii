import 'dart:convert';

import 'package:elyrii_app/core/network/api_client.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/features/auth/presentation/pages/login_page.dart';
import 'package:elyrii_app/features/auth/presentation/pages/password_reset_page.dart';
import 'package:elyrii_app/features/auth/presentation/pages/register_page.dart';
import 'package:elyrii_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:elyrii_app/features/mascot/presentation/providers/mascot_provider.dart';
import 'package:elyrii_app/features/settings/providers/settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

void main() {
  late ApiClient api;
  late AuthProvider auth;
  late UserProvider user;
  late List<http.Request> requests;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    requests = [];
    final storage = SecureStorageService();
    api = ApiClient(
      storage: storage,
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('{}', 200);
      }),
    );
    auth = AuthProvider(client: api, storage: storage);
    user = UserProvider(client: api);
  });
  tearDown(() {
    user.dispose();
    auth.dispose();
  });
  Widget host(Widget child) => MultiProvider(
    providers: [
      Provider<ApiClient>.value(value: api),
      ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ChangeNotifierProvider<UserProvider>.value(value: user),
      ChangeNotifierProvider(create: (_) => MascotProvider()),
    ],
    child: MaterialApp(home: child),
  );

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pump();
  }

  testWidgets('welcome enters login and empty login never sends credentials', (
    tester,
  ) async {
    await tester.pumpWidget(host(const LoginPage()));
    expect(find.byType(TextFormField), findsNothing);
    await tester.tap(find.bySemanticsLabel('Commencer'));
    await tester.pump();
    await tap(tester, 'Se connecter');
    expect(find.text('Entre une adresse email valide.'), findsOneWidget);
    expect(find.text('Entre ton mot de passe.'), findsOneWidget);
    expect(requests, isEmpty);
  });

  testWidgets(
    'registration validates password and mandatory consent before sending',
    (tester) async {
      await tester.pumpWidget(host(const RegisterPage()));
      await tester.enterText(find.byType(TextFormField).at(0), 'Camille');
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'camille@example.com',
      );
      await tester.enterText(find.byType(TextFormField).at(2), 'court');
      await tap(tester, 'Créer mon compte');
      expect(find.text('Utilise au moins 8 caractères.'), findsOneWidget);
      expect(
        find.text(
          'Lis les informations sur Elyrii et tes données avant de créer ton compte.',
        ),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextFormField).at(2), 'UnSecret123');
      await tap(tester, 'Créer mon compte');
      expect(requests, isEmpty);
    },
  );

  testWidgets('password feedback and submission require the same three rules', (
    tester,
  ) async {
    await tester.pumpWidget(host(const RegisterPage()));
    await tester.enterText(find.byType(TextFormField).at(0), 'Camille');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'camille@example.test',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'UnSecret!');
    await tester.pump();
    expect(
      find.text('Les trois règles du mot de passe sont respectées.'),
      findsNothing,
    );
    await tap(tester, 'Créer mon compte');
    expect(find.text('Ajoute au moins un chiffre.'), findsOneWidget);
    expect(requests, isEmpty);
    await tester.enterText(find.byType(TextFormField).at(2), 'UnSecret12');
    await tester.pump();
    expect(
      find.text('Les trois règles du mot de passe sont respectées.'),
      findsOneWidget,
    );
    expect(requests, isEmpty);
  });

  testWidgets('registration requires password confirmation to match', (
    tester,
  ) async {
    await tester.pumpWidget(host(const RegisterPage()));
    await tester.enterText(find.byType(TextFormField).at(0), 'Camille');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'camille@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'UnSecret123');
    final confirmation = find.byType(TextFormField).at(3);
    await tester.ensureVisible(confirmation);
    await tester.enterText(confirmation, 'UnSecret999');
    final consent = find.byType(Checkbox);
    await tester.ensureVisible(consent);
    await tester.tap(consent);
    await tester.pump();

    await tap(tester, 'Créer mon compte');
    expect(
      find.text('Les mots de passe doivent être identiques.'),
      findsOneWidget,
    );
    expect(requests, isEmpty);

    await tester.ensureVisible(confirmation);
    await tester.enterText(confirmation, 'UnSecret123');
    expect(tester.state<FormState>(find.byType(Form)).validate(), isTrue);
    await tester.pump();
    expect(
      find.text('Les mots de passe doivent être identiques.'),
      findsNothing,
    );
    expect(requests, isEmpty);
  });

  testWidgets(
    'reset keeps the token confirmation path and refuses incomplete tokens',
    (tester) async {
      await tester.pumpWidget(host(const PasswordResetPage()));
      await tap(tester, 'J’ai déjà un code');
      await tester.enterText(find.byType(TextFormField).at(0), 'incomplet');
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'une phrase très longue',
      );
      await tester.enterText(
        find.byType(TextFormField).at(2),
        'une phrase très longue',
      );
      await tap(tester, 'Modifier mon mot de passe');
      expect(
        find.text('Colle le code complet reçu par email.'),
        findsOneWidget,
      );
      expect(requests, isEmpty);
    },
  );

  testWidgets('registration submits firstName without duplicating lastName', (
    tester,
  ) async {
    await tester.pumpWidget(host(const RegisterPage()));
    await tester.enterText(find.byType(TextFormField).at(0), 'Camille');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'camille@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'UnSecret123');
    final confirmation = find.byType(TextFormField).at(3);
    await tester.ensureVisible(confirmation);
    await tester.enterText(confirmation, 'UnSecret123');
    final consent = find.byType(Checkbox);
    await tester.ensureVisible(consent);
    await tester.tap(consent);
    await tester.pump();

    await tap(tester, 'Créer mon compte');
    await tester.pump();

    expect(requests, hasLength(1));
    final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
    expect(body['firstName'], 'Camille');
    expect(body.containsKey('lastName'), isFalse);
  });
}
