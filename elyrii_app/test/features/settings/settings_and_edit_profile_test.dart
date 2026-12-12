import 'dart:convert';

import 'package:elyrii_app/core/network/api_client.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/core/storage/content_cipher.dart';
import 'package:elyrii_app/features/dashboard/data/accueil_activities.dart';
import 'package:elyrii_app/features/profile_setup/presentation/pages/edit_profile_page.dart';
import 'package:elyrii_app/features/profile_setup/presentation/pages/profile_page.dart';
import 'package:elyrii_app/features/profile_setup/presentation/widgets/profile_controls.dart';
import 'package:elyrii_app/features/settings/pages/settings_page.dart';
import 'package:elyrii_app/features/settings/providers/settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

ApiClient _mockApiClient() => ApiClient(
  storage: SecureStorageService(),
  client: MockClient((request) async {
    if (request.url.path == '/user/settings') {
      return http.Response(
        jsonEncode({
          'id': 'settings-1',
          'userId': 'user-1',
          'themeMode': 'SYSTEM',
          'hapticsEnabled': true,
          'language': 'fr',
        }),
        200,
      );
    }
    return http.Response(
      jsonEncode({
        'id': 'user-1',
        'email': 'test@example.com',
        'firstName': 'Anaïs',
        'lastName': 'Martin',
      }),
      200,
    );
  }),
);

void main() {
  setUpAll(() {
    PackageInfo.setMockInitialValues(
      appName: 'Elyrii',
      packageName: 'com.elyrii.app',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets(
    'SettingsPage hides Confidentialité/Mes données and orders À propos, Compte, and account deletion',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final client = _mockApiClient();
      final user = UserProvider(client: client);
      addTearDown(() {
        user.dispose();
        client.dispose();
      });
      await user.loadSettings();

      await tester.pumpWidget(
        ChangeNotifierProvider<UserProvider>.value(
          value: user,
          child: const MaterialApp(home: SettingsPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Confidentialité'), findsNothing);
      expect(find.text('Mes données'), findsNothing);

      final aPropos = find.text('À propos');
      final compte = find.text('Compte');
      final exportRow = find.text('Exporter mes données');
      final logoutRow = find.text('Se déconnecter');
      final deleteRow = find.text('Supprimer mon compte');

      expect(aPropos, findsOneWidget);
      expect(compte, findsOneWidget);
      expect(exportRow, findsOneWidget);
      expect(logoutRow, findsOneWidget);
      expect(deleteRow, findsOneWidget);

      final compteSection = find.ancestor(
        of: compte,
        matching: find.byType(ProfileSection),
      );
      expect(
        find.descendant(of: compteSection, matching: exportRow),
        findsOneWidget,
      );
      expect(
        find.descendant(of: compteSection, matching: logoutRow),
        findsOneWidget,
      );
      expect(
        find.descendant(of: compteSection, matching: deleteRow),
        findsNothing,
      );

      expect(
        tester.getTopLeft(aPropos).dy,
        lessThan(tester.getTopLeft(compte).dy),
      );
      expect(
        tester.getTopLeft(compte).dy,
        lessThan(tester.getTopLeft(exportRow).dy),
      );
      expect(
        tester.getTopLeft(exportRow).dy,
        lessThan(tester.getTopLeft(logoutRow).dy),
      );
      expect(
        tester.getTopLeft(logoutRow).dy,
        lessThan(tester.getTopLeft(deleteRow).dy),
      );

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'SettingsPage styles Se déconnecter as destructive and orders logout confirmation buttons',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final client = _mockApiClient();
      final user = UserProvider(client: client);
      addTearDown(() {
        user.dispose();
        client.dispose();
      });
      await user.loadSettings();

      await tester.pumpWidget(
        ChangeNotifierProvider<UserProvider>.value(
          value: user,
          child: const MaterialApp(home: SettingsPage()),
        ),
      );
      await tester.pumpAndSettle();

      final logoutRowFinder = find.ancestor(
        of: find.text('Se déconnecter'),
        matching: find.byType(ProfileRow),
      );
      expect(logoutRowFinder, findsOneWidget);
      expect(tester.widget<ProfileRow>(logoutRowFinder).destructive, isTrue);

      await tester.tap(logoutRowFinder);
      await tester.pumpAndSettle();

      expect(find.text('Se déconnecter ?'), findsOneWidget);

      final confirmLogout = find.byWidgetPredicate(
        (widget) => widget is ProfileButton && widget.label == 'Se déconnecter',
      );
      final cancel = find.widgetWithText(TextButton, 'Annuler');

      expect(confirmLogout, findsOneWidget);
      expect(tester.widget<ProfileButton>(confirmLogout).danger, isTrue);
      expect(cancel, findsOneWidget);
      expect(
        tester.getTopLeft(confirmLogout).dy,
        lessThan(tester.getTopLeft(cancel).dy),
      );

      await tester.tap(cancel);
      await tester.pumpAndSettle();

      expect(find.text('Se déconnecter ?'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'EditProfilePage requires first name with inline feedback and gates Enregistrer',
    (tester) async {
      final client = _mockApiClient();
      final user = UserProvider(client: client);
      addTearDown(() {
        user.dispose();
        client.dispose();
      });
      await user.loadProfile();

      await tester.pumpWidget(
        ChangeNotifierProvider<UserProvider>.value(
          value: user,
          child: const MaterialApp(home: EditProfilePage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Prénom *'), findsOneWidget);
      final firstNameField = find.byType(TextFormField).first;
      final firstNameTextField = tester.widget<TextField>(
        find.descendant(of: firstNameField, matching: find.byType(TextField)),
      );
      expect(firstNameTextField.decoration?.hintText, 'Obligatoire');

      final saveButton = find.widgetWithText(TextButton, 'Enregistrer');
      expect(tester.widget<TextButton>(saveButton).onPressed, isNotNull);

      await tester.enterText(firstNameField, '');
      await tester.pump();

      expect(tester.widget<TextButton>(saveButton).onPressed, isNull);
      expect(find.text('Ton prénom est obligatoire.'), findsOneWidget);

      await tester.enterText(firstNameField, 'Camille');
      await tester.pump();

      expect(tester.widget<TextButton>(saveButton).onPressed, isNotNull);
      expect(find.text('Ton prénom est obligatoire.'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'ProfilePage shows only Mon profil and Réglages without duplicate Mon bilan or Mes données',
    (tester) async {
      final storage = SecureStorageService();
      final client = _mockApiClient();
      final user = UserProvider(client: client);
      final activities = AccueilActivities(cipher: ContentCipher(storage));
      addTearDown(() {
        activities.dispose();
        user.dispose();
        client.dispose();
      });
      await user.loadProfile();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<UserProvider>.value(value: user),
            ChangeNotifierProvider<AccueilActivities>.value(value: activities),
          ],
          child: const MaterialApp(home: ProfilePage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Mon profil'), findsOneWidget);
      expect(find.text('Réglages'), findsOneWidget);
      expect(find.text('Mon bilan'), findsNothing);
      expect(find.text('Mes données'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
