import 'dart:convert';

import 'package:elyrii_app/app/app_dependencies.dart';
import 'package:elyrii_app/core/localization/localization.dart';
import 'package:elyrii_app/core/network/api_client.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/core/services/theme_provider.dart';
import 'package:elyrii_app/core/storage/local_database.dart';
import 'package:elyrii_app/core/theme/app_theme.dart';
import 'package:elyrii_app/features/auth/presentation/pages/login_page.dart';
import 'package:elyrii_app/features/auth/presentation/pages/password_reset_page.dart';
import 'package:elyrii_app/features/auth/presentation/pages/register_page.dart';
import 'package:elyrii_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:elyrii_app/features/chatbot/presentation/pages/chatbot_page.dart';
import 'package:elyrii_app/features/chatbot/presentation/providers/chatbot_provider.dart';
import 'package:elyrii_app/features/dashboard/data/accueil_activities.dart';
import 'package:elyrii_app/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:elyrii_app/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:elyrii_app/features/gamification/presentation/pages/challenges_page.dart';
import 'package:elyrii_app/features/gamification/presentation/providers/gamification_provider.dart';
import 'package:elyrii_app/features/journal/data/models/journal_entry_model.dart';
import 'package:elyrii_app/features/journal/data/repositories/journal_repository.dart';
import 'package:elyrii_app/features/journal/presentation/pages/journal_page.dart';
import 'package:elyrii_app/features/journal/presentation/pages/journal_search_page.dart';
import 'package:elyrii_app/features/journal/presentation/providers/journal_provider.dart';
import 'package:elyrii_app/features/mascot/presentation/providers/mascot_provider.dart';
import 'package:elyrii_app/features/meditation/presentation/pages/meditation_page.dart';
import 'package:elyrii_app/features/parcours/presentation/pages/parcours_page.dart';
import 'package:elyrii_app/features/parcours/presentation/providers/journey_provider.dart';
import 'package:elyrii_app/features/profile_setup/presentation/pages/avatar_picker_page.dart';
import 'package:elyrii_app/features/profile_setup/presentation/pages/edit_profile_page.dart';
import 'package:elyrii_app/features/profile_setup/presentation/pages/profile_page.dart';
import 'package:elyrii_app/features/profile_setup/presentation/pages/profile_setup_page.dart';
import 'package:elyrii_app/features/reviews/presentation/pages/reviews_page.dart';
import 'package:elyrii_app/features/settings/pages/settings_page.dart';
import 'package:elyrii_app/features/settings/providers/settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const auditPages = <String, Widget>{
  'login': LoginPage(),
  'register': RegisterPage(),
  'password-reset': PasswordResetPage(),
  'dashboard': DashboardPage(),
  'challenges': ChallengesPage(),
  'journal': JournalPage(),
  'journal-search': JournalSearchPage(),
  'chat': ChatbotPage(),
  'parcours': ParcoursPage(),
  'meditation': MeditationPage(),
  'profile-setup': ProfileSetupPage(),
  'profile': ProfilePage(),
  'profile-edit': EditProfilePage(),
  'avatar': AvatarPickerPage(),
  'settings': SettingsPage(),
  'reviews': ReviewsPage(),
};

Future<void> initializeAudit() async {
  PackageInfo.setMockInitialValues(
    appName: 'Elyrii',
    packageName: 'com.elyrii.app',
    version: '1.0.0',
    buildNumber: '1',
    buildSignature: '',
  );
  await initializeDateFormatting('fr');
  final loader = FontLoader('Poppins')
    ..addFont(rootBundle.load('assets/fonts/Poppins-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Poppins-Medium.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Poppins-SemiBold.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Poppins-Bold.ttf'));
  await loader.load();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  await (FontLoader('CupertinoIcons')..addFont(
        rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
      ))
      .load();

  for (final family in [
    'MaterialSymbolsRounded',
    'MaterialSymbolsOutlined',
    'MaterialSymbolsSharp',
  ]) {
    await (FontLoader('packages/material_symbols_icons/$family')..addFont(
          rootBundle.load(
            'packages/material_symbols_icons/lib/fonts/$family.ttf',
          ),
        ))
        .load();
  }
}

Future<void> loadVisibleImages(WidgetTester tester) async {
  final images = find.byType(Image).evaluate().toList();
  await tester.runAsync(
    () => Future.wait([
      for (final element in images)
        precacheImage(
          (element.widget as Image).image,
          element,
        ).timeout(const Duration(seconds: 10)),
    ]),
  );
  await tester.pump(const Duration(milliseconds: 300));
}

final visualJournals = <AppDependencies, JournalProvider>{};

class LayoutJournalRepository extends JournalRepository {
  LayoutJournalRepository(ApiClient api) : super(client: api);
  @override
  Future<List<JournalEntryModel>> getEntries({
    DateTime? startDate,
    DateTime? endDate,
  }) async => [];
  @override
  Future<List<JournalEntryModel>> getCachedEntries({String? owner}) async => [];
}

Future<AppDependencies> fixture() async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  sqfliteFfiInit();
  LocalDatabase.factoryOverride = databaseFactoryFfi;
  LocalDatabase.pathOverride = (_) => inMemoryDatabasePath;
  final storage = SecureStorageService();
  final api = ApiClient(
    storage: storage,
    client: MockClient((r) async {
      Object body = <Object>[];
      if (r.url.path == '/user/me') {
        body = {
          'id': 'demo-user',
          'email': 'demo@elyrii.local',
          'firstName': 'Anaïs',
          'lastName': 'Martin',
        };
      }
      if (r.url.path == '/user/settings') {
        body = {
          'id': 's',
          'userId': 'demo-user',
          'themeMode': 'SYSTEM',
          'language': 'fr',
        };
      }
      if (r.url.path == '/user/mascot') {
        body = {'appearance': 'nature', 'personality': {}};
      }
      if (r.url.path == '/user/dashboard') {
        body = {
          'latestMood': null,
          'stats': {},
          'challenges': {'active': [], 'pending': []},
        };
      }
      if (r.url.path == '/user/stats') {
        body = {
          'rangeDays': 30,
          'streak': 7,
          'moodLogsCount': 12,
          'journalEntriesCount': 5,
          'moodTrend7Days': [
            {'day': '2026-10-10', 'count': 3},
          ],
          'moodDistribution': [
            {'moodType': 'happy', 'count': 5},
            {'moodType': 'sad', 'count': 2},
          ],
          'activityTimeline': [
            {'day': '2026-10-10', 'moodLogs': 3, 'journalEntries': 1},
          ],
        };
      }
      return http.Response(jsonEncode(body), 200);
    }),
  );
  final app = AppDependencies(
    storage: storage,
    api: api,
    theme: ThemeProvider(),
  );
  await app.auth.startDemoSession();
  await app.chat.ready;
  await app.user.loadProfile();
  await app.user.loadSettings();
  await app.user.flushed;
  await app.mascot.flushed;
  await app.dashboard.loadDashboardData();
  await app.gamification.loadAll();
  visualJournals[app] = JournalProvider(
    repository: LayoutJournalRepository(api),
  );
  return app;
}

Widget host(
  AppDependencies app,
  Widget page,
  GlobalKey key,
  bool dark,
  double scale, {
  GamificationProvider? gamification,
}) => MultiProvider(
  providers: [
    Provider<AppDependencies>.value(value: app),
    Provider<ApiClient>.value(value: app.api),
    Provider<SecureStorageService>.value(value: app.storage),
    ListenableProvider<ValueNotifier<bool>>.value(value: app.profileSetupDone),
    ChangeNotifierProvider<ThemeProvider>.value(value: app.theme),
    ChangeNotifierProvider<AuthProvider>.value(value: app.auth),
    ChangeNotifierProvider<UserProvider>.value(value: app.user),
    ChangeNotifierProvider<ChatbotProvider>.value(value: app.chat),
    ChangeNotifierProvider<JournalProvider>.value(value: visualJournals[app]!),
    ChangeNotifierProvider<JourneyProvider>.value(value: app.parcours),
    ChangeNotifierProvider<DashboardProvider>.value(value: app.dashboard),
    ChangeNotifierProvider<AccueilActivities>.value(
      value: app.accueilActivities,
    ),
    ChangeNotifierProvider<GamificationProvider>.value(
      value: gamification ?? app.gamification,
    ),
    ChangeNotifierProvider<MascotProvider>.value(value: app.mascot),
  ],
  child: RepaintBoundary(
    key: key,
    child: Selector<UserProvider, Locale>(
      selector: (_, user) => appLocale(
        const bool.hasEnvironment('AUDIT_LANGUAGE')
            ? const String.fromEnvironment('AUDIT_LANGUAGE')
            : user.settings?.language,
      ),
      builder: (_, locale, _) => MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        debugShowCheckedModeBanner: false,
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
            padding: const EdgeInsets.only(top: 24, bottom: 20),
          ),
          child: child!,
        ),
        home: page,
      ),
    ),
  ),
);
