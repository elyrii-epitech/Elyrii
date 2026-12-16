import 'dart:convert';

import 'package:elyrii_app/app/router/app_router.dart';
import 'package:elyrii_app/core/content/account_information.dart';
import 'package:elyrii_app/core/network/api_client.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/core/widgets/atmosphere.dart';
import 'package:elyrii_app/core/widgets/mascot_contact_shadow.dart';
import 'package:elyrii_app/features/auth/data/native_identity.dart';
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
        if (request.url.path.endsWith('/auth/login')) {
          return http.Response('{"message":"Confirme ton adresse"}', 403);
        }
        if (request.url.path.endsWith('/auth/register')) {
          return http.Response(
            '{"emailVerificationRequired":true,"message":"Confirme ton adresse"}',
            201,
          );
        }
        if (request.url.path.contains('/auth/oauth/')) {
          final payload = base64Url.encode(
            utf8.encode('{"userId":"member","email":"a@example.org"}'),
          );
          return http.Response(
            jsonEncode({'token': 'a.$payload.b', 'refreshToken': 'refresh'}),
            200,
          );
        }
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
  Widget withServices(Widget child) => MultiProvider(
    providers: [
      Provider<ApiClient>.value(value: api),
      ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ChangeNotifierProvider<UserProvider>.value(value: user),
      ChangeNotifierProvider(create: (_) => MascotProvider()),
    ],
    child: child,
  );
  Widget host(Widget child) => withServices(MaterialApp(home: child));

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pump();
  }

  testWidgets(
    'a pending login can request a new link without resending the password',
    (tester) async {
      await tester.pumpWidget(
        host(const LoginPage(initialEmail: 'a@example.org')),
      );
      await tester.enterText(
        find.byType(TextFormField).last,
        'existing-password',
      );
      await tap(tester, 'Se connecter');
      await tester.pumpAndSettle();
      expect(auth.status, AuthStatus.awaitingVerification);
      await tap(tester, 'Renvoyer le lien de confirmation');
      await tester.pumpAndSettle();
      expect(requests.last.url.path, endsWith('/auth/resend-verification'));
      expect(jsonDecode(requests.last.body), {'email': 'a@example.org'});
      expect(
        find.textContaining('tu recevras un nouveau lien'),
        findsOneWidget,
      );
      expect(auth.isAuthenticated, isFalse);
    },
  );

  test('legal links require HTTPS and a host without credentials', () {
    for (final value in [
      '',
      'http://example.org',
      'https:///terms',
      'https://me:password@example.org',
    ]) {
      expect(AccountInformation.documentUrl(value), isNull);
    }
    expect(
      AccountInformation.documentUrl('https://example.org/terms')?.host,
      'example.org',
    );
  });

  test(
    'native identity uses the provider endpoint and starts a session',
    () async {
      await auth.signInWith(
        const NativeIdentity(
          IdentityProvider.apple,
          'identity',
          firstName: 'Camille',
          lastName: 'Martin',
        ),
      );
      expect(requests.single.url.path, endsWith('/auth/oauth/apple'));
      expect(jsonDecode(requests.single.body), {
        'idToken': 'identity',
        'firstName': 'Camille',
        'lastName': 'Martin',
      });
      expect(auth.isAuthenticated, isTrue);
    },
  );

  testWidgets(
    'registration preserves names and handles localized verification responses',
    (tester) async {
      await tester.pumpWidget(
        host(const RegisterPage(optionalLastName: false)),
      );
      final fields = find.byType(TextFormField);
      final values = [
        'Camille',
        'Martin',
        'camille@example.org',
        'UnSecret1234',
        'UnSecret1234',
      ];
      for (var i = 0; i < values.length; i++) {
        await tester.enterText(fields.at(i), values[i]);
      }
      await tester.ensureVisible(find.byType(Checkbox));
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tap(tester, 'Créer mon compte');
      await tester.pumpAndSettle();
      final body = jsonDecode(requests.single.body);
      expect(body['firstName'], 'Camille');
      expect(body['lastName'], 'Martin');
      expect(auth.status, AuthStatus.awaitingVerification);
      expect(find.text('Vérifie ton email'), findsOneWidget);
    },
  );

  for (final size in const [
    Size(320, 568),
    Size(390, 844),
    Size(844, 390),
    Size(768, 1024),
  ]) {
    testWidgets(
      'the mascot stays on the grass on both login screens at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(host(const LoginPage()));
        void checkGround() {
          final meadow = tester.getRect(find.byType(Atmosphere));
          final shadow = tester.getCenter(find.byType(MascotContactShadow));
          expect(shadow.dx, closeTo(meadow.center.dx, 1));
          expect(
            (shadow.dy - meadow.top) / meadow.height,
            inInclusiveRange(.80, .86),
          );
          expect(tester.takeException(), isNull);
        }

        checkGround();
        final button = find.text('Se connecter');
        expect(find.text('Explorer sans compte').hitTestable(), findsOneWidget);
        expect(
          tester
              .getRect(button)
              .overlaps(tester.getRect(find.byType(MascotContactShadow))),
          isFalse,
        );
        await tester.tap(button);
        await tester.pumpAndSettle();
        checkGround();
        expect(
          tester.getTopLeft(find.text('Content de te revoir.')).dy,
          greaterThan(
            tester.getBottomLeft(find.byType(MascotContactShadow)).dy,
          ),
        );
      },
    );
  }

  testWidgets('welcome enters login and empty login never sends credentials', (
    tester,
  ) async {
    await tester.pumpWidget(host(const LoginPage()));
    expect(find.byType(TextFormField), findsNothing);
    await tester.tap(find.bySemanticsLabel('Se connecter'));
    await tester.pump();
    await tap(tester, 'Se connecter');
    expect(find.text('Entre une adresse email valide.'), findsOneWidget);
    expect(find.text('Entre ton mot de passe.'), findsOneWidget);
    expect(requests, isEmpty);
  });

  testWidgets(
    'registration validates password and mandatory consent before sending',
    (tester) async {
      await tester.pumpWidget(
        host(const RegisterPage(optionalLastName: false)),
      );
      await tester.enterText(find.byType(TextFormField).at(0), 'Camille');
      await tester.enterText(find.byType(TextFormField).at(1), 'Martin');
      await tester.enterText(
        find.byType(TextFormField).at(2),
        'camille@example.com',
      );
      await tester.enterText(find.byType(TextFormField).at(3), 'court');
      await tap(tester, 'Créer mon compte');
      expect(find.text('Utilise au moins 12 caractères.'), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).at(3))
            .focusNode
            .hasFocus,
        isTrue,
      );
      expect(
        find.text(
          'Lis les informations sur Elyrii et tes données avant de créer ton compte.',
        ),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextFormField).at(3), 'UnSecret123');
      await tap(tester, 'Créer mon compte');
      expect(requests, isEmpty);
    },
  );

  testWidgets('confirmation follows edits and rejects overly long passwords', (
    tester,
  ) async {
    await tester.pumpWidget(host(const RegisterPage(optionalLastName: false)));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Camille');
    await tester.enterText(find.byType(TextFormField).at(1), 'Martin');
    await tester.enterText(fields.at(2), 'camille@example.com');
    await tester.enterText(fields.at(3), 'UnSecret1234');
    await tester.enterText(fields.at(4), 'UnSecret1235');
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tap(tester, 'Créer mon compte');
    expect(
      find.text('Les mots de passe doivent être identiques.'),
      findsOneWidget,
    );
    await tester.enterText(fields.at(3), 'UnSecret1235');
    await tester.pumpAndSettle();
    expect(find.text('Les mots de passe correspondent.'), findsOneWidget);
    expect(
      find.text('Les mots de passe doivent être identiques.'),
      findsNothing,
    );
    await tester.enterText(fields.at(3), 'A1${'x' * 127}');
    await tester.pumpAndSettle();
    expect(find.text('Utilise au maximum 128 caractères.'), findsOneWidget);
    expect(requests, isEmpty);
  });

  testWidgets('requesting another code retains only the address', (
    tester,
  ) async {
    final setup = ValueNotifier(true);
    addTearDown(setup.dispose);
    final router = AppRouter.createRouter(
      authProvider: auth,
      profileSetupDone: setup,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      withServices(MaterialApp.router(routerConfig: router)),
    );
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Se connecter'));
    await tester.pump();
    await tester.enterText(
      find.byType(TextFormField).first,
      'camille@example.com',
    );
    await tester.enterText(find.byType(TextFormField).last, 'ancien');
    await tap(tester, 'Mot de passe oublié ?');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('camille@example.com'), findsOneWidget);
    expect(
      router.routeInformationProvider.value.uri.toString(),
      isNot(contains('camille')),
    );
    await tap(tester, 'Recevoir le code');
    await tester.pumpAndSettle();
    expect(requests.single.url.path, endsWith('/auth/password-reset/request'));
    await tester.enterText(find.byType(TextFormField).first, 'incomplet');
    await tap(tester, 'Demander un nouveau code');
    await tester.pumpAndSettle();
    expect(find.text('camille@example.com'), findsOneWidget);
    await tap(tester, 'Recevoir le code');
    await tester.pumpAndSettle();
    expect(find.text('incomplet'), findsNothing);
    await tester.enterText(find.byType(TextFormField).first, 'a' * 43);
    for (final index in [1, 2]) {
      await tester.enterText(
        find.byType(TextFormField).at(index),
        'Une phrase très longue 9',
      );
    }
    await tap(tester, 'Modifier mon mot de passe');
    await tester.pumpAndSettle();
    expect(requests.last.url.path, endsWith('/auth/password-reset/confirm'));
    expect(find.text('Mot de passe modifié'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    await tap(tester, 'Retour à la connexion');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.text('camille@example.com'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      isEmpty,
    );
  });

  testWidgets('password feedback and submission require the same three rules', (
    tester,
  ) async {
    await tester.pumpWidget(host(const RegisterPage(optionalLastName: false)));
    await tester.enterText(find.byType(TextFormField).at(0), 'Camille');
    await tester.enterText(find.byType(TextFormField).at(1), 'Martin');
    await tester.enterText(
      find.byType(TextFormField).at(2),
      'camille@example.test',
    );
    await tester.enterText(find.byType(TextFormField).at(3), 'UnSecretLong!');
    await tester.pump();
    expect(
      find.text('Les trois règles du mot de passe sont respectées.'),
      findsNothing,
    );
    await tap(tester, 'Créer mon compte');
    expect(find.text('Ajoute au moins un chiffre.'), findsOneWidget);
    expect(requests, isEmpty);
    await tester.enterText(find.byType(TextFormField).at(3), 'UnSecret1234');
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
    await tester.enterText(find.byType(TextFormField).at(2), 'UnSecret1234');
    final confirmation = find.byType(TextFormField).at(3);
    await tester.ensureVisible(confirmation);
    await tester.enterText(confirmation, 'UnSecret9999');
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
    await tester.enterText(confirmation, 'UnSecret1234');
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
        'Une phrase très longue 9',
      );
      await tester.enterText(
        find.byType(TextFormField).at(2),
        'Une phrase très longue 9',
      );
      await tester.pump();
      expect(
        find.text('Les trois règles du mot de passe sont respectées.'),
        findsOneWidget,
      );
      expect(find.text('Les mots de passe correspondent.'), findsOneWidget);
      await tap(tester, 'Modifier mon mot de passe');
      expect(
        find.text('Colle le code complet reçu par email.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .focusNode
            .hasFocus,
        isTrue,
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
    await tester.enterText(find.byType(TextFormField).at(2), 'UnSecret1234');
    final confirmation = find.byType(TextFormField).at(3);
    await tester.ensureVisible(confirmation);
    await tester.enterText(confirmation, 'UnSecret1234');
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
