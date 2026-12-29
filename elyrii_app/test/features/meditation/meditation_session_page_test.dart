import 'dart:async';

import 'package:elyrii_app/core/network/api_client.dart';
import 'package:elyrii_app/features/dashboard/data/accueil_activities.dart';
import 'package:elyrii_app/core/storage/content_cipher.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/features/meditation/data/models/meditation_session_model.dart';
import 'package:elyrii_app/features/meditation/data/repositories/meditation_repository.dart';
import 'package:elyrii_app/core/theme/app_theme.dart';
import 'package:elyrii_app/core/theme/app_dimensions.dart';
import 'package:elyrii_app/features/dashboard/presentation/mood_presentation.dart';
import 'package:elyrii_app/features/mascot/presentation/providers/mascot_provider.dart';
import 'package:elyrii_app/features/meditation/domain/models/breath_phase.dart';
import 'package:elyrii_app/features/meditation/domain/models/meditation_exercises.dart';
import 'package:elyrii_app/features/meditation/presentation/controllers/meditation_controller.dart';
import 'package:elyrii_app/features/meditation/presentation/controllers/meditation_sound.dart';
import 'package:elyrii_app/features/meditation/presentation/pages/meditation_session_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSessionSoundPlayer implements MeditationSoundPlayer {
  @override
  bool enabled = true;
  final List<String> events = [];
  final List<bool> setEnabledCalls = [];

  @override
  Future<void> setEnabled(bool value) async {
    enabled = value;
    setEnabledCalls.add(value);
    events.add('enabled:$value');
  }

  @override
  Future<void> playBell() async {
    if (enabled) events.add('bell');
  }

  @override
  Future<void> startAmbient({bool subtle = false}) async {
    events.add(subtle ? 'ambient:subtle' : 'ambient:full');
  }

  @override
  Future<void> playBreathPhase(BreathAction action, int durationSeconds) async {
    events.add('breath:${action.name}:$durationSeconds');
  }

  @override
  Future<void> pause() async {
    events.add('pause');
  }

  @override
  Future<void> resume() async {
    events.add('resume');
  }

  @override
  Future<void> stop() async {
    events.add('stop');
  }

  @override
  Future<void> dispose() async {}
}

class PendingCancelRepository extends MeditationRepository {
  PendingCancelRepository()
    : super(client: ApiClient(storage: SecureStorageService()));
  final cancellation = Completer<MeditationSessionModel>();
  final session = MeditationSessionModel(
    id: 'session',
    type: 'coherence',
    durationMinutes: 5,
    status: 'STARTED',
    createdAt: DateTime(2026),
  );
  @override
  Future<MeditationSessionModel> startSession({
    required String type,
    required int durationMinutes,
    String? moodBefore,
    String? clientSessionId,
  }) async => session;
  @override
  Future<MeditationSessionModel> cancelSession(String sessionId) =>
      cancellation.future;
}

Future<void> openSession(
  WidgetTester tester,
  MeditationController controller, {
  bool nested = false,
  AccueilActivities? activities,
}) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  activities?.onUserChanged(userId: 'alice');
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/launcher',
        builder: (_, _) => const Scaffold(body: Text('Parcours')),
      ),
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('Catalogue')),
      ),
      GoRoute(
        path: '/session',
        builder: (_, _) => MeditationSessionPage(controller: controller),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => MascotProvider()),
        if (activities != null) ChangeNotifierProvider.value(value: activities),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.darkTheme,
      ),
    ),
  );
  if (nested) {
    router.push('/launcher');
    await tester.pumpAndSettle();
  }
  await controller.startSession();
  router.push('/session');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

// These tests advance the session with tick(). Wall-clock rendering time
// must not advance it a second time when the controller pauses or resumes.
MeditationController _manualController() =>
    MeditationController(elapsed: () => Duration.zero);

void main() {
  for (final seconds in [119, 120]) {
    testWidgets('breathing completion after $seconds active seconds', (
      tester,
    ) async {
      final store = AccueilActivities(
        cipher: ContentCipher(SecureStorageService()),
      );
      addTearDown(store.dispose);
      final controller = _manualController()
        ..setBreathingType(BreathingType.coherence)
        ..setDuration(2);
      addTearDown(controller.dispose);
      await openSession(tester, controller, activities: store);
      for (var i = 0; i < seconds; i++) {
        controller.tick();
      }
      if (!controller.isFinished) await controller.stopSession(finished: true);
      await tester.pumpAndSettle();
      await store.flushed;
      expect(store.snapshot.error, isNull);
      expect(controller.remainingSeconds, 120 - seconds);
      expect(
        store.snapshot.rituals.values.any(
          (day) => day.isDone(AccueilRitual.breathe),
        ),
        seconds == 120,
      );
    });
  }

  testWidgets('an interrupted save returns to its launcher exactly once', (
    tester,
  ) async {
    final repository = PendingCancelRepository();
    final controller = MeditationController(repository: repository)
      ..setBreathingType(BreathingType.coherence);
    addTearDown(controller.dispose);
    await openSession(tester, controller, nested: true);
    await tester.tap(find.byTooltip('Fermer la séance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Interrompre'));
    await tester.pumpAndSettle();
    expect(find.text('Parcours'), findsOneWidget);
    repository.cancellation.complete(repository.session);
    await controller.synchronized;
    await tester.pumpAndSettle();
    expect(find.text('Parcours'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('guidage écrit conservé, pause, bilan réel et retour', (
    tester,
  ) async {
    final controller = _manualController()
      ..setExercise(
        MeditationExercises.all.firstWhere((e) => e.id == 'body-scan'),
      )
      ..setDuration(1);
    addTearDown(controller.dispose);
    await openSession(tester, controller);
    expect(find.text('Scan corporel'), findsOneWidget);
    expect(find.text('S’installer'), findsOneWidget);
    expect(
      find.byKey(const Key('meditation-guidance-instruction')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Mettre en pause'));
    await tester.pump();
    final remaining = controller.remainingSeconds;
    await tester.pump(const Duration(seconds: 2));
    expect(controller.remainingSeconds, remaining);
    expect(find.text('En pause'), findsOneWidget);
    await tester.tap(find.byTooltip('Reprendre'));
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      controller.tick();
    }
    await tester.tap(find.text('Terminer la séance'));
    await tester.pumpAndSettle();
    expect(find.text('12 s'), findsOneWidget);
    expect(find.text('Cycles complets'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Bien'));
    await tester.pump();
    expect(controller.selectedMoodIndex, MoodType.happy.index);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();
    expect(find.text('Catalogue'), findsOneWidget);
    expect(controller.isSetup, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'la quatrième phase est Pause et la séance accepte deux minutes',
    (tester) async {
      final controller = _manualController()
        ..setBreathingType(BreathingType.carree)
        ..setDuration(2);
      addTearDown(controller.dispose);
      await openSession(tester, controller);
      final close = find.byTooltip('Fermer la séance');
      final pause = find.byTooltip('Mettre en pause');
      final safe = MediaQuery.paddingOf(tester.element(close));
      final expectedTop =
          safe.top +
          (AppDimensions.accueilBarHeight - AppDimensions.controlSize) / 2;
      expect(tester.getTopLeft(close).dy, closeTo(expectedTop, 1));
      expect(tester.getTopLeft(pause).dy, closeTo(expectedTop, 1));
      expect(tester.getSize(close).height, AppDimensions.controlSize);
      expect(find.text('02:00 restantes · cycle 1 sur 7'), findsOneWidget);
      for (var i = 0; i < 12; i++) {
        controller.tick();
      }
      await tester.pump();
      expect(find.text('Pause'), findsOneWidget);
      expect(find.text('4 s'), findsOneWidget);
      await tester.tap(find.byTooltip('Fermer la séance'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Quitter la séance ?'), findsOneWidget);
      expect(controller.isPaused, isTrue);
      await tester.tap(find.text('Reprendre la séance'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(controller.isRunning, isTrue);
      await tester.tap(find.byTooltip('Fermer la séance'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Interrompre'));
      await tester.pumpAndSettle();
      expect(find.text('Catalogue'), findsOneWidget);
      expect(controller.isSetup, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('le 4-7-8 retrouve le souffle libre après quatre cycles', (
    tester,
  ) async {
    final controller = _manualController()
      ..setBreathingType(BreathingType.relaxation478)
      ..setDuration(2);
    addTearDown(controller.dispose);
    await openSession(tester, controller);
    for (var i = 0; i < 76; i++) {
      controller.tick();
    }
    await tester.pump();
    expect(find.text('Observe'), findsOneWidget);
    expect(find.text('Ton souffle'), findsOneWidget);
    expect(find.textContaining('cycle '), findsNothing);
    await tester.tap(find.text('Terminer la séance'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('4'), findsOneWidget);
    expect(find.text('1 min 16 s'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('le bouton son bascule entre Couper le son et Activer le son', (
    tester,
  ) async {
    final sound = _FakeSessionSoundPlayer();
    final controller = MeditationController(sound: sound)
      ..setBreathingType(BreathingType.coherence)
      ..setDuration(1);
    addTearDown(controller.dispose);
    await openSession(tester, controller);

    expect(sound.events, equals(['bell', 'ambient:subtle', 'breath:expand:5']));
    expect(controller.soundEnabled, isTrue);
    expect(find.byTooltip('Couper le son'), findsOneWidget);
    expect(find.byTooltip('Activer le son'), findsNothing);

    await tester.tap(find.byTooltip('Couper le son'));
    await tester.pump();
    expect(controller.soundEnabled, isFalse);
    expect(sound.setEnabledCalls, equals([false]));
    expect(find.byTooltip('Activer le son'), findsOneWidget);
    expect(find.byTooltip('Couper le son'), findsNothing);

    await tester.tap(find.byTooltip('Activer le son'));
    await tester.pump();
    expect(controller.soundEnabled, isTrue);
    expect(sound.setEnabledCalls, equals([false, true]));
    expect(find.byTooltip('Couper le son'), findsOneWidget);
    expect(find.byTooltip('Activer le son'), findsNothing);

    await tester.tap(find.byTooltip('Mettre en pause'));
    await tester.pump();
    await tester.tap(find.byTooltip('Reprendre'));
    await tester.pump();
    await controller.stopSession(finished: false);
    expect(
      sound.events,
      equals([
        'bell',
        'ambient:subtle',
        'breath:expand:5',
        'enabled:false',
        'enabled:true',
        'pause',
        'resume',
        'stop',
      ]),
    );
    expect(tester.takeException(), isNull);
  });
}
