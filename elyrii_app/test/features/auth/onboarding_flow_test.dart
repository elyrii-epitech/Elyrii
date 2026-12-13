import 'dart:convert';

import 'package:elyrii_app/core/network/api_client.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/core/storage/content_cipher.dart';
import 'package:elyrii_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:elyrii_app/features/dashboard/data/accueil_activities.dart';
import 'package:elyrii_app/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:elyrii_app/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:elyrii_app/features/mascot/presentation/providers/mascot_provider.dart';
import 'package:elyrii_app/features/profile_setup/presentation/pages/profile_setup_page.dart';
import 'package:elyrii_app/features/settings/providers/settings_provider.dart';
import 'package:elyrii_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/accessibility_fixture.dart';

void main() {
  setUpAll(() async {
    await (FontLoader('Poppins')
          ..addFont(rootBundle.load('assets/fonts/Poppins-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Poppins-Medium.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Poppins-SemiBold.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Poppins-Bold.ttf')))
        .load();
  });

  testWidgets('guest onboarding renders every step and reaches the dashboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await initializeDateFormatting('fr');
    final services = (await tester.runAsync(fixture))!;
    services.profileSetupDone.value = false;
    try {
      await tester.pumpWidget(
        host(
          services,
          MyApp(
            authProvider: services.auth,
            profileSetupDoneListenable: services.profileSetupDone,
          ),
          GlobalKey(),
          false,
          1,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ProfileSetupPage), findsOneWidget);
      for (var step = 0; step < 3; step++) {
        final skip = find.text('Passer');
        await tester.ensureVisible(skip);
        await tester.pump();
        await tester.tap(skip);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull, reason: 'Step ${step + 2}');
      }
      final enter = find.text('Commencer');
      await tester.ensureVisible(enter);
      await tester.pump();
      await tester.tap(enter);
      for (
        var attempt = 0;
        attempt < 50 && find.byType(DashboardPage).evaluate().isEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(DashboardPage), findsOneWidget);
      expect(services.profileSetupDone.value, isTrue);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      visualJournals.remove(services)!.dispose();
      await tester.runAsync(() async {
        services.dispose();
        await services.chat.flushed;
        await services.history.close();
        await services.journalStore.close();
      });
    }
  });

  testWidgets(
    'step 1 validates invalid age and saves profile fields via PUT /user/me',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});

      final putBodies = <Map<String, dynamic>>[];
      final storage = SecureStorageService();
      final api = ApiClient(
        storage: storage,
        client: MockClient((request) async {
          if (request.url.path == '/user/me' && request.method == 'PUT') {
            final payload = jsonDecode(request.body) as Map<String, dynamic>;
            putBodies.add(payload);
            return http.Response(
              jsonEncode({
                'id': 'user-1',
                'email': 'camille@example.com',
                'firstName': 'Camille',
                ...payload,
              }),
              200,
            );
          }
          if (request.url.path == '/user/me' && request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'id': 'user-1',
                'email': 'camille@example.com',
                'firstName': 'Camille',
                'lastName': '',
                'age': 18,
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        }),
      );
      final cipher = ContentCipher(storage);
      final activities = AccueilActivities(cipher: cipher, client: api);
      final auth = AuthProvider(client: api, storage: storage);
      final user = UserProvider(client: api);
      final dashboard = DashboardProvider(
        apiClient: api,
        activities: activities,
      );
      final mascot = MascotProvider(client: api);
      final setupDone = ValueNotifier<bool>(false);
      await user.loadProfile();

      try {
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<SecureStorageService>.value(value: storage),
              ListenableProvider<ValueNotifier<bool>>.value(value: setupDone),
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<UserProvider>.value(value: user),
              ChangeNotifierProvider<DashboardProvider>.value(value: dashboard),
              ChangeNotifierProvider<AccueilActivities>.value(
                value: activities,
              ),
              ChangeNotifierProvider<MascotProvider>.value(value: mascot),
            ],
            child: const MaterialApp(home: ProfileSetupPage()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('Faisons connaissance'), findsOneWidget);

        final fields = find.byType(TextFormField);
        await tester.ensureVisible(fields.at(1));
        await tester.enterText(fields.at(1), '150');
        final next = find.text('Continuer');
        await tester.ensureVisible(next);
        await tester.tap(next);
        await tester.pump();

        expect(find.text('Entre 1 et 120 ans.'), findsOneWidget);
        expect(putBodies, isEmpty);
        expect(find.text('Faisons connaissance'), findsOneWidget);

        await tester.ensureVisible(fields.at(0));
        await tester.enterText(fields.at(0), 'Dupont');
        await tester.ensureVisible(fields.at(1));
        await tester.enterText(fields.at(1), '28');
        await tester.ensureVisible(fields.at(2));
        await tester.enterText(fields.at(2), 'elle');

        final dropdown = find.byType(DropdownButtonFormField<String>);
        await tester.ensureVisible(dropdown);
        await tester.tap(dropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Femme').last);
        await tester.pumpAndSettle();

        await tester.ensureVisible(fields.at(3));
        await tester.enterText(fields.at(3), 'Bonjour Elyrii');

        await tester.ensureVisible(next);
        await tester.tap(next);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(putBodies, hasLength(1));
        expect(putBodies.single['lastName'], 'Dupont');
        expect(putBodies.single['age'], 28);
        expect(putBodies.single['pronouns'], 'elle');
        expect(putBodies.single['gender'], 'Femme');
        expect(putBodies.single['bio'], 'Bonjour Elyrii');
        expect(find.text('Ton objectif'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        setupDone.dispose();
        mascot.dispose();
        dashboard.dispose();
        user.dispose();
        auth.dispose();
        activities.dispose();
      }
    },
  );
}
