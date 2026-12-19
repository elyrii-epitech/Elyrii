import 'package:elyrii_app/core/network/api_client.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/core/theme/app_theme.dart';
import 'package:elyrii_app/features/dashboard/data/models/dashboard_models.dart';
import 'package:elyrii_app/features/dashboard/data/repositories/dashboard_repository.dart';
import 'package:elyrii_app/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:elyrii_app/features/meditation/data/models/meditation_session_model.dart';
import 'package:elyrii_app/features/meditation/data/repositories/meditation_repository.dart';
import 'package:elyrii_app/features/meditation/domain/models/breath_phase.dart';
import 'package:elyrii_app/features/meditation/presentation/controllers/meditation_controller.dart';
import 'package:elyrii_app/features/meditation/presentation/widgets/meditation_summary_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingMeditationRepository extends MeditationRepository {
  _RecordingMeditationRepository()
    : super(client: ApiClient(storage: SecureStorageService()));

  final List<({String sessionId, String? moodAfter})> completedCalls = [];

  @override
  Future<MeditationSessionModel> startSession({
    required String type,
    required int durationMinutes,
    String? moodBefore,
    String? clientSessionId,
  }) async => MeditationSessionModel(
    id: 'session-1',
    type: type,
    durationMinutes: durationMinutes,
    status: 'STARTED',
    createdAt: DateTime(2026),
  );

  @override
  Future<MeditationSessionModel> completeSession({
    required String sessionId,
    String? moodBefore,
    String? moodAfter,
    String? notes,
  }) async {
    completedCalls.add((sessionId: sessionId, moodAfter: moodAfter));
    return MeditationSessionModel(
      id: sessionId,
      type: 'coherence',
      durationMinutes: 5,
      status: 'COMPLETED',
      moodAfter: moodAfter,
      createdAt: DateTime(2026),
    );
  }
}

class _FakeDashboardRepository extends DashboardRepository {
  _FakeDashboardRepository()
    : super(client: ApiClient(storage: SecureStorageService()));

  final List<String> loggedMoods = [];

  @override
  Future<void> logMood(String moodType) async {
    loggedMoods.add(moodType);
  }

  @override
  Future<DashboardData?> getCachedDashboard({
    String? scope,
    String range = '30d',
  }) async => null;

  @override
  Future<DashboardData> getDashboard({String range = '30d'}) async =>
      DashboardData(
        latestMood: loggedMoods.isEmpty ? null : loggedMoods.last,
        stats: DashboardStats.empty(),
      );
}

Future<MeditationController> _finishedController(
  MeditationRepository repository,
) async {
  final controller = MeditationController(repository: repository)
    ..setBreathingType(BreathingType.coherence)
    ..setDuration(5);
  await controller.startSession();
  await controller.stopSession(finished: true);
  await controller.synchronized;
  return controller;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'selecting a mood in summary syncs MeditationController, repository and DashboardProvider',
    (tester) async {
      final meditationRepository = _RecordingMeditationRepository();
      final dashboardRepository = _FakeDashboardRepository();
      final dashboard = DashboardProvider(repository: dashboardRepository);
      final controller = await _finishedController(meditationRepository);
      addTearDown(controller.dispose);
      addTearDown(dashboard.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<DashboardProvider>.value(
          value: dashboard,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: MeditationSummarySheet(controller: controller),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(MoodType.happy.label));
      await tester.pumpAndSettle();
      await controller.synchronized;

      expect(dashboard.selectedMood, MoodType.happy);
      expect(dashboardRepository.loggedMoods, ['happy']);
      expect(controller.selectedMoodIndex, MoodType.happy.index);
      expect(meditationRepository.completedCalls.last.moodAfter, 'happy');
    },
  );

  testWidgets(
    'selecting a mood in summary without DashboardProvider does not throw',
    (tester) async {
      final meditationRepository = _RecordingMeditationRepository();
      final controller = await _finishedController(meditationRepository);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(body: MeditationSummarySheet(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(MoodType.happy.label));
      await tester.pumpAndSettle();
      await controller.synchronized;

      expect(tester.takeException(), isNull);
      expect(controller.selectedMoodIndex, MoodType.happy.index);
      expect(meditationRepository.completedCalls.last.moodAfter, 'happy');
    },
  );
}
