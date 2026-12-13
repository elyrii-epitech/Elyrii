import 'dart:async';
import 'dart:convert';

import 'package:elyrii_app/app/app_dependencies.dart';
import 'package:elyrii_app/core/services/theme_provider.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:elyrii_app/core/network/api_exception.dart';

import 'package:elyrii_app/core/config/dev_session.dart';
import 'package:elyrii_app/core/network/api_client.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/features/dashboard/data/models/dashboard_models.dart';
import 'package:elyrii_app/features/dashboard/data/repositories/dashboard_repository.dart';
import 'package:elyrii_app/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:elyrii_app/features/gamification/data/models/gamification_models.dart';
import 'package:elyrii_app/features/gamification/data/repositories/gamification_repository.dart';
import 'package:elyrii_app/features/gamification/presentation/providers/gamification_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Client extends ApiClient {
  _Client() : super(storage: SecureStorageService());
  bool offline = false;
  @override
  Future<dynamic> get(
    String url, {
    bool auth = true,
    Map<String, String>? queryParams,
  }) async {
    if (offline) {
      throw const ApiException(
        statusCode: 0,
        message: 'offline',
        kind: ApiFailureKind.offline,
      );
    }
    return {
      'stats': {'completedChallengesCount': 4, 'totalPoints': 200},
    };
  }
}

class _Challenges extends GamificationRepository {
  _Challenges() : super(client: _Client());
  int calls = 0;
  Future<List<UserChallenge>>? completed;

  @override
  Future<UserChallenge> startChallenge(String challengeId) async =>
      UserChallenge(
        id: 'alice-$challengeId',
        userId: 'alice',
        challengeId: challengeId,
        status: 'ACTIVE',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );

  @override
  Future<List<ChallengeTemplate>> getAvailableChallenges() async {
    calls++;
    return [];
  }

  @override
  Future<List<UserChallenge>> getActiveChallenges() async {
    calls++;
    return [];
  }

  @override
  Future<List<UserChallenge>> getProposals() async {
    calls++;
    return [];
  }

  @override
  Future<List<UserChallenge>> getCompletedChallenges() {
    calls++;
    return completed ?? Future.value([]);
  }
}

class _Dashboard extends DashboardRepository {
  _Dashboard() : super(client: _Client());
  int reads = 0;
  int moodWrites = 0;
  Future<DashboardData>? response;
  @override
  Future<DashboardData> getDashboard({String range = '30d'}) {
    reads++;
    return response ??
        Future.value(
          DashboardData.fromJson({
            'stats': {'completedChallengesCount': 4, 'totalPoints': 200},
          }),
        );
  }

  @override
  Future<void> logMood(String moodType) async {
    moodWrites++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('la composition isole les défis entre comptes, démo et déconnexion', () async {
    FlutterSecureStorage.setMockInitialValues({});
    String token(String owner) =>
        'header.${base64Url.encode(utf8.encode(jsonEncode({'sub': owner, 'exp': 4102444800})))}.signature';
    final aliceToken = token('alice');
    final storage = SecureStorageService();
    final api = ApiClient(
      storage: storage,
      client: MockClient((request) async {
        final owner = request.headers['authorization'] == 'Bearer $aliceToken'
            ? 'alice'
            : 'bob';
        if (request.url.path == '/user/me') {
          return http.Response(
            jsonEncode({'id': owner, 'email': '$owner@example.test'}),
            200,
          );
        }
        if (request.url.path == '/user/settings') {
          return http.Response('{}', 200);
        }
        if (request.url.path == '/user/mascot') {
          return http.Response('{"appearance":"nature"}', 200);
        }
        if (request.url.path == '/challenge/completed' && owner == 'alice') {
          return http.Response(
            jsonEncode([
              {
                'id': 'alice-completed',
                'userId': 'alice',
                'challengeId': 'challenge-a',
                'status': 'COMPLETED',
                'createdAt': '2026-10-01T12:00:00Z',
                'updatedAt': '2026-10-01T12:00:00Z',
                'completedAt': '2026-10-01T12:00:00Z',
              },
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      }),
    );
    final app = AppDependencies(
      storage: storage,
      api: api,
      theme: ThemeProvider(),
    );
    addTearDown(() async {
      await app.chat.ready;
      await app.mascot.flushed;
      app.dispose();
      await app.chat.flushed;
      await app.history.close();
      await app.journalStore.close();
    });
    await app.chat.ready;
    Future<void> restore(String owner) async {
      await storage.saveAccessToken(token(owner));
      await storage.saveUserId(owner);
      await app.auth.restoreLocalSession();
      await app.gamification.loadAll();
      await app.chat.ready;
    }

    await restore('alice');
    expect(app.gamification.completedChallenges.map((item) => item.id), [
      'alice-completed',
    ]);
    await restore('bob');
    expect(app.auth.accountId, 'bob');
    expect(app.gamification.completedChallenges, isEmpty);
    await app.auth.startDemoSession();
    await app.gamification.loadAll();
    await app.chat.ready;
    expect(app.gamification.completedChallenges, isEmpty);
    expect(app.gamification.availableChallenges, hasLength(4));
    await app.auth.clearLocalSession();
    expect(app.gamification.completedChallenges, isEmpty);
    await app.chat.ready;
  });

  test(
    'la démo démarre vierge localement et un vrai compte garde sa progression',
    () async {
      final repository = _Challenges();
      final provider = GamificationProvider(repository: repository);
      addTearDown(provider.dispose);
      provider.onUserChanged(userId: DevSession.userId, isDemo: true);
      await provider.loadAll();
      expect(provider.completedChallenges, isEmpty);
      expect(provider.availableChallenges, hasLength(4));
      expect(repository.calls, 0);
      provider.onUserChanged(userId: 'bob');
      await provider.loadAll();
      expect(provider.completedChallenges, isEmpty);
      expect(repository.calls, 4);
    },
  );

  test(
    'un défi en attente ne relance pas le chargement du compte suivant',
    () async {
      final pending = Completer<List<UserChallenge>>();
      final repository = _Challenges()..completed = pending.future;
      final provider = GamificationProvider(repository: repository);
      addTearDown(provider.dispose);
      provider.onUserChanged(userId: 'alice');
      final loading = provider.loadAll();
      final command = provider.startChallenge('walk');
      await Future<void>.delayed(Duration.zero);
      expect(await provider.startChallenge('walk'), isFalse);
      provider.onUserChanged(userId: 'bob');
      pending.complete([]);
      await loading;
      expect(await command, isFalse);
      expect(repository.calls, 4);
      expect(provider.hasLoadedData, isFalse);
      expect(await provider.startChallenge('walk'), isTrue);
      expect(repository.calls, 8);
    },
  );

  test('une réponse de défis ancienne ne remplace pas la progression du nouveau compte', () async {
    final stale = Completer<List<UserChallenge>>();
    final repository = _Challenges()..completed = stale.future;
    final provider = GamificationProvider(repository: repository);
    addTearDown(provider.dispose);
    provider.onUserChanged(userId: 'alice');
    final loading = provider.loadAll();
    provider.onUserChanged(userId: DevSession.userId, isDemo: true);
    await provider.loadAll();
    stale.complete([]);
    await loading;
    expect(provider.completedChallenges, isEmpty);
    expect(provider.availableChallenges, hasLength(4));
    expect(provider.isLoading, isFalse);
  });

  test('les défis de démonstration progressent localement avec les humeurs puis se valident', () async {
    final challengesRepo = _Challenges();
    final dashboardRepo = _Dashboard();
    late final GamificationProvider gamification;
    final dashboard = DashboardProvider(
      repository: dashboardRepo,
      isDemoSession: () => true,
      onMoodSaved: () => unawaited(gamification.refreshAfterActivity()),
    );
    gamification = GamificationProvider(
      repository: challengesRepo,
      isDemoSession: () => true,
      demoMoodCount: () => dashboard.demoMoodCount,
    );
    addTearDown(dashboard.dispose);
    addTearDown(gamification.dispose);

    dashboard.onUserChanged(userId: DevSession.userId, isDemo: true);
    gamification.onUserChanged(userId: DevSession.userId, isDemo: true);
    await gamification.loadAll();
    expect(gamification.availableChallenges, hasLength(4));
    expect(gamification.activeChallenges, isEmpty);
    expect(gamification.completedChallenges, isEmpty);

    expect(await gamification.startChallenge('demo-tpl-mood-1'), isTrue);
    expect(gamification.availableChallenges, hasLength(3));
    expect(gamification.activeChallenges, hasLength(1));
    final activeId = gamification.activeChallenges.single.id;
    expect(gamification.activeChallenges.single.isReadyToComplete, isFalse);
    expect(await gamification.completeChallenge(activeId), isFalse);

    expect(await dashboard.selectMood(MoodType.happy), isTrue);
    await gamification.refreshAfterActivity();
    expect(gamification.activeChallenges, hasLength(1));
    expect(gamification.activeChallenges.single.status, 'ACTIVE');
    expect(gamification.activeChallenges.single.isReadyToComplete, isTrue);
    expect(gamification.completedChallenges, isEmpty);

    expect(await gamification.completeChallenge(activeId), isTrue);
    expect(gamification.activeChallenges, isEmpty);
    expect(gamification.completedChallenges, hasLength(1));
    expect(gamification.completedChallenges.single.isCompleted, isTrue);
    expect(challengesRepo.calls, 0);
    expect(dashboardRepo.moodWrites, 0);
  });

  test(
    'un défi démo démarre à zéro même si une humeur a été enregistrée avant',
    () async {
      final challengesRepo = _Challenges();
      final dashboardRepo = _Dashboard();
      late final GamificationProvider gamification;
      final dashboard = DashboardProvider(
        repository: dashboardRepo,
        isDemoSession: () => true,
        onMoodSaved: () => unawaited(gamification.refreshAfterActivity()),
      );
      gamification = GamificationProvider(
        repository: challengesRepo,
        isDemoSession: () => true,
        demoMoodCount: () => dashboard.demoMoodCount,
      );
      addTearDown(dashboard.dispose);
      addTearDown(gamification.dispose);

      dashboard.onUserChanged(userId: DevSession.userId, isDemo: true);
      gamification.onUserChanged(userId: DevSession.userId, isDemo: true);
      await gamification.loadAll();

      // Prior mood before starting the challenge must not count toward it.
      expect(await dashboard.selectMood(MoodType.happy), isTrue);
      expect(dashboard.demoMoodCount, 1);

      expect(await gamification.startChallenge('demo-tpl-mood-1'), isTrue);
      expect(gamification.activeChallenges, hasLength(1));
      final started = gamification.activeChallenges.single;
      expect(started.progressText, '0 / 1');
      expect(started.progressFraction, 0.0);
      expect(started.isReadyToComplete, isFalse);
      expect(await gamification.completeChallenge(started.id), isFalse);

      // A new mood after starting advances the challenge to 1 / 1.
      expect(await dashboard.selectMood(MoodType.neutral), isTrue);
      await gamification.refreshAfterActivity();
      expect(gamification.activeChallenges, hasLength(1));
      final updated = gamification.activeChallenges.single;
      expect(updated.progressText, '1 / 1');
      expect(updated.progressFraction, 1.0);
      expect(updated.isReadyToComplete, isTrue);

      expect(await gamification.completeChallenge(updated.id), isTrue);
      expect(gamification.activeChallenges, isEmpty);
      expect(gamification.completedChallenges, hasLength(1));
      expect(gamification.completedChallenges.single.isCompleted, isTrue);
    },
  );

  test('startFreshDemoSession réinitialise défis, humeurs, journal et activités à zéro', () async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({
      'cache_dashboard_data_demo_30d': 'aesgcm1:stale',
    });
    final storage = SecureStorageService();
    final api = ApiClient(
      storage: storage,
      client: MockClient((_) async => http.Response('{}', 200)),
    );
    final app = AppDependencies(
      storage: storage,
      api: api,
      theme: ThemeProvider(),
    );
    addTearDown(() async {
      await app.chat.ready;
      await app.mascot.flushed;
      await app.accueilActivities.flushed;
      app.dispose();
      await app.chat.flushed;
      await app.history.close();
      await app.journalStore.close();
    });

    await app.startFreshDemoSession();
    await app.chat.ready;
    await app.accueilActivities.flushed;
    expect(app.auth.isDemoSession, isTrue);
    expect(app.profileSetupDone.value, isFalse);

    await app.gamification.loadAll();
    expect(await app.gamification.startChallenge('demo-tpl-mood-1'), isTrue);
    expect(await app.dashboard.selectMood(MoodType.happy), isTrue);
    await app.accueilActivities.flushed;
    await app.gamification.refreshAfterActivity();
    expect(
      await app.gamification.completeChallenge(
        app.gamification.activeChallenges.single.id,
      ),
      isTrue,
    );
    final entry = await app.journal.createEntry(
      title: 'Note démo',
      content: 'Contenu local',
    );
    expect(entry, isNotNull);
    expect(app.gamification.completedChallenges, hasLength(1));
    expect(app.dashboard.selectedMood, MoodType.happy);
    expect(app.dashboard.demoMoodCount, 1);
    expect(app.dashboard.currentStreak, 1);
    expect(app.journal.entries, hasLength(1));
    expect(app.accueilActivities.snapshot.moodDays, isNotEmpty);

    await app.startFreshDemoSession();
    await app.chat.ready;
    await app.accueilActivities.flushed;
    await app.gamification.loadAll();
    await app.dashboard.loadDashboardData();
    await app.journal.loadEntries();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('cache_dashboard_data_demo_30d'), isNull);
    expect(app.auth.isDemoSession, isTrue);
    expect(app.profileSetupDone.value, isFalse);
    expect(app.gamification.completedChallenges, isEmpty);
    expect(app.gamification.activeChallenges, isEmpty);
    expect(app.gamification.availableChallenges, hasLength(4));
    expect(app.dashboard.selectedMood, isNull);
    expect(app.dashboard.demoMoodCount, 0);
    expect(app.dashboard.currentStreak, 0);
    expect(app.dashboard.history, isEmpty);
    expect(app.journal.entries, isEmpty);
    expect(app.accueilActivities.snapshot.moodDays, isEmpty);
  });

  test(
    'le dashboard de démonstration reste local, cohérent et réinitialisable',
    () async {
      var demo = true;
      final repository = _Dashboard();
      final provider = DashboardProvider(
        repository: repository,
        isDemoSession: () => demo,
      );
      addTearDown(provider.dispose);
      provider.onUserChanged(userId: DevSession.userId, isDemo: true);
      await provider.loadDashboardData();
      expect(provider.currentStreak, 0);
      expect(provider.history, isEmpty);
      expect(await provider.selectMood(MoodType.happy), isTrue);
      expect(provider.selectedMood, MoodType.happy);
      expect(provider.demoMoodCount, 1);
      expect(provider.currentStreak, 1);
      expect(provider.history, isNotEmpty);
      expect(provider.isSavingMood, isFalse);
      expect(repository.reads, 0);
      expect(repository.moodWrites, 0);
      demo = false;
      provider.onUserChanged(userId: 'bob');
      expect(provider.selectedMood, isNull);
      expect(provider.demoMoodCount, 0);
      expect(provider.currentStreak, 0);
      await provider.loadDashboardData();
      expect(repository.reads, 1);
      expect(provider.error, isNull);
      expect(provider.isLoading, isFalse);
    },
  );

  test(
    'un ancien dashboard ne remplace pas les statistiques du compte actif',
    () async {
      var demo = false;
      final stale = Completer<DashboardData>();
      final repository = _Dashboard()..response = stale.future;
      final provider = DashboardProvider(
        repository: repository,
        isDemoSession: () => demo,
      );
      addTearDown(provider.dispose);
      provider.onUserChanged(userId: 'alice');
      final loading = provider.loadDashboardData();
      demo = true;
      provider.onUserChanged(userId: DevSession.userId, isDemo: true);
      await provider.loadDashboardData();
      stale.complete(
        DashboardData.fromJson({
          'latestMood': 'sad',
          'stats': {'streak': 1},
        }),
      );
      await loading;
      expect(provider.currentStreak, 0);
      expect(provider.selectedMood, isNull);
      expect(provider.isLoading, isFalse);
    },
  );

  test('le cache du dashboard hors ligne est isolé par compte', () async {
    final client = _Client();
    final repository = DashboardRepository(client: client);
    repository.onUserChanged(userId: 'alice');
    await repository.getDashboard();
    await Future<void>.delayed(Duration.zero);
    client.offline = true;
    repository.onUserChanged(userId: 'bob');
    expect(repository.getDashboard(), throwsA(isA<ApiException>()));
    repository.onUserChanged(userId: 'alice');
    expect((await repository.getDashboard()).stats.completedChallengesCount, 4);
  });
}
