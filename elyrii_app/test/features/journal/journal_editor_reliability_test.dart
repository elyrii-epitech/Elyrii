import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:elyrii_app/core/network/api_client.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/core/theme/app_theme.dart';
import 'package:elyrii_app/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:elyrii_app/features/journal/data/models/journal_entry_model.dart';
import 'package:elyrii_app/features/journal/data/repositories/journal_repository.dart';
import 'package:elyrii_app/features/journal/presentation/providers/journal_provider.dart';
import 'package:elyrii_app/features/journal/presentation/widgets/journal_editor_sheet.dart';
import 'package:elyrii_app/features/mascot/presentation/providers/mascot_provider.dart';

final _entry = JournalEntryModel(
  id: 'note',
  userId: 'account-a',
  title: 'Note',
  content: 'Initial',
  createdAt: DateTime(2026, 9, 19),
  updatedAt: DateTime(2026, 9, 19),
);

class _Repository extends JournalRepository {
  _Repository() : super(client: ApiClient(storage: SecureStorageService()));
  bool fail = false;
  Completer<void>? gate;
  final List<String?> saved = [];
  final List<String?> moods = [];
  @override
  Future<JournalEntryModel> updateEntry({
    required String id,
    String? title,
    String? content,
    String? mood,
  }) async {
    saved.add(content);
    moods.add(mood);
    await gate?.future;
    if (fail) throw const SocketException('Offline');
    return _entry;
  }
}

class _ReplayRepository extends _Repository {
  @override
  Future<JournalEntryModel> createEntry({
    required String title,
    String? content,
    String? mood,
    List<String>? tags,
    String? clientRequestId,
  }) async => _entry.copyWith(title: title, content: content, mood: 'sad');
}

class _DraftProvider extends JournalProvider {
  _DraftProvider(_Repository repo) : super(repository: repo);
  bool failDraft = false;
  Map<String, dynamic>? draft;
  @override
  String get owner => 'account-a';
  @override
  Future<void> saveDraft(String key, Map<String, dynamic> value) async {
    if (failDraft) throw const FileSystemException('Storage unavailable');
    draft = value;
  }
}

Future<void> _mount(
  WidgetTester tester,
  _Repository repository, {
  bool creating = false,
  JournalProvider? editorProvider,
  VoidCallback? close,
}) async {
  final provider = editorProvider ?? JournalProvider(repository: repository);
  final dashboard = DashboardProvider(
    apiClient: ApiClient(storage: SecureStorageService()),
  );
  addTearDown(provider.dispose);
  addTearDown(dashboard.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: dashboard),
        ChangeNotifierProvider(
          create: (_) => MascotProvider(
            client: ApiClient(storage: SecureStorageService()),
          ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: JournalEditorSheet(
            provider: provider,
            onClose: close,
            entry: creating ? null : _entry,
            initialMood: MoodType.neutral,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an incomplete draft must be stored before the editor closes', (
    tester,
  ) async {
    final repo = _Repository();
    final provider = _DraftProvider(repo)..failDraft = true;
    var closed = false;
    await _mount(
      tester,
      repo,
      creating: true,
      editorProvider: provider,
      close: () => closed = true,
    );
    await tester.enterText(find.byType(TextField).first, 'À reprendre');
    Future<void> keep() async {
      await tester.tap(find.byTooltip('Réduire la note'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Garder le brouillon'));
      await tester.pumpAndSettle();
    }

    await keep();
    expect(closed, isFalse);
    expect(find.text('Brouillon non sauvegardé. Réessaie.'), findsOneWidget);
    provider.failDraft = false;
    await keep();
    expect(closed, isTrue);
    expect(provider.draft?['title'], 'À reprendre');
    expect(repo.saved, isEmpty);
  });

  testWidgets('a late save can finish after the editor has been removed', (
    tester,
  ) async {
    final gate = Completer<void>();
    final repository = _Repository()..gate = gate;
    await _mount(tester, repository);
    await tester.enterText(find.byType(TextField).last, 'En attente');
    await tester.pump(const Duration(seconds: 2));
    expect(repository.saved, ['En attente']);
    await tester.pumpWidget(const SizedBox());
    gate.complete();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a retried create patches the latest mood before claiming a save',
    (tester) async {
      final repository = _ReplayRepository();
      await _mount(tester, repository, creating: true);
      await tester.enterText(find.byType(TextField).last, 'Texte inchangé');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('Enregistré automatiquement'), findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(repository.saved, ['Texte inchangé']);
      expect(repository.moods, ['neutral']);
      expect(find.text('Enregistré automatiquement'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'failed autosave retains the draft and does not claim it is saved',
    (tester) async {
      final repository = _Repository()..fail = true;
      await _mount(tester, repository);
      await tester.enterText(find.byType(TextField).last, 'Mon brouillon');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(repository.saved, ['Mon brouillon']);
      expect(find.text('Enregistrement impossible. Réessaie.'), findsOneWidget);
      expect(find.text('Enregistré automatiquement'), findsNothing);
      expect(find.text('Mon brouillon'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'typing during a save queues the new revision without parallel requests',
    (tester) async {
      final gate = Completer<void>();
      final repository = _Repository()..gate = gate;
      await _mount(tester, repository);
      await tester.enterText(find.byType(TextField).last, 'Version un');
      await tester.pump(const Duration(seconds: 2));
      await tester.enterText(find.byType(TextField).last, 'Version deux');
      await tester.pump(const Duration(seconds: 2));
      expect(repository.saved, ['Version un']);
      gate.complete();
      await tester.pump();
      expect(find.text('Enregistré automatiquement'), findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(repository.saved, ['Version un', 'Version deux']);
      expect(find.text('Enregistré automatiquement'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('moving focus does not save an unchanged entry', (tester) async {
    final repository = _Repository();
    await _mount(tester, repository);
    await tester.tap(find.byType(TextField).last);
    await tester.pump(const Duration(seconds: 3));
    expect(repository.saved, isEmpty);
    expect(find.text('Modifications non sauvegardées'), findsNothing);
    expect(find.text('Enregistré automatiquement'), findsOneWidget);
  });

  testWidgets('the mood chosen in the editor is saved with the entry', (
    tester,
  ) async {
    final repository = _Repository();
    await _mount(tester, repository);
    await tester.tap(find.text('Humeur'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.bySemanticsLabel('Bof'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 2));
    expect(repository.moods, ['neutral']);
  });
}
