import 'dart:async';

import 'package:elyrii_app/core/network/api_client.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/core/storage/content_cipher.dart';
import 'package:elyrii_app/core/theme/app_theme.dart';
import 'package:elyrii_app/features/dashboard/data/accueil_activities.dart';
import 'package:elyrii_app/features/dashboard/domain/civil_day.dart';
import 'package:elyrii_app/features/dashboard/domain/accueil_content.dart'
    show gratitudePrompt;
import 'package:elyrii_app/features/journal/presentation/widgets/journal_sheets.dart';
import 'package:elyrii_app/features/journal/presentation/widgets/journal_entry_card.dart';
import 'package:elyrii_app/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:elyrii_app/features/journal/data/models/journal_entry_model.dart';
import 'package:elyrii_app/features/journal/data/repositories/journal_repository.dart';
import 'package:elyrii_app/features/journal/domain/journal_feed.dart';
import 'package:elyrii_app/features/journal/presentation/pages/journal_entry_page.dart';
import 'package:elyrii_app/features/journal/presentation/pages/journal_page.dart';
import 'package:elyrii_app/features/journal/presentation/providers/journal_provider.dart';
import 'package:elyrii_app/features/journal/presentation/widgets/journal_editor_sheet.dart';
import 'package:elyrii_app/features/mascot/presentation/providers/mascot_provider.dart';
import 'package:elyrii_app/core/widgets/app_sheet_route.dart';
import 'package:elyrii_app/core/widgets/mascot_with_accessories.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

JournalEntryModel _entry(
  String id,
  String title,
  String content,
  DateTime at, {
  String? mood,
}) => JournalEntryModel(
  id: id,
  userId: 'alice',
  title: title,
  content: content,
  mood: mood,
  createdAt: at,
  updatedAt: at,
);

class _Repository extends JournalRepository {
  final List<JournalEntryModel> items;
  bool failCreation = false;
  Completer<void>? creationGate;
  final createdContents = <String?>[];
  _Repository(this.items)
    : super(client: ApiClient(storage: SecureStorageService()));

  @override
  Future<List<JournalEntryModel>> getEntries({
    DateTime? startDate,
    DateTime? endDate,
  }) async => List.unmodifiable(items);
  @override
  Future<List<JournalEntryModel>> getCachedEntries({String? owner}) async =>
      const [];
  @override
  Future<JournalEntryModel> createEntry({
    required String title,
    String? content,
    String? mood,
    List<String>? tags,
    String? clientRequestId,
  }) async {
    createdContents.add(content);
    await creationGate?.future;
    if (failCreation) throw StateError('Offline');
    final entry = _entry(
      'created',
      title,
      content ?? '',
      DateTime.now(),
      mood: mood,
    );
    items.add(entry);
    return entry;
  }

  @override
  Future<void> deleteEntry(String id) async =>
      items.removeWhere((entry) => entry.id == id);
}

class _Routes extends NavigatorObserver {
  int pushes = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
  }
}

Future<AccueilActivities> _mount(
  WidgetTester tester,
  List<JournalEntryModel> entries, {
  _Repository? repository,
  NavigatorObserver? observer,
  double scale = 1,
  bool reduced = false,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = ApiClient(storage: SecureStorageService());
  final journal = JournalProvider(
    repository: repository ?? _Repository(entries),
  );
  final activities = AccueilActivities(
    cipher: ContentCipher(SecureStorageService()),
  )..onUserChanged(userId: 'alice');
  addTearDown(journal.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: journal),
        ChangeNotifierProvider.value(value: activities),
        ChangeNotifierProvider(
          create: (_) => DashboardProvider(apiClient: client),
        ),
        ChangeNotifierProvider(create: (_) => MascotProvider(client: client)),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        navigatorObservers: [?observer],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: reduced,
          ),
          child: child!,
        ),
        home: const JournalPage(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  return activities;
}

void main() {
  setUpAll(() => initializeDateFormatting('fr'));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final now = DateTime.now();
  final today = CivilDay.fromLocal(now);
  final lastMonth = today.civilMonth.shifted(-1);
  final monthAgo = DateTime(
    lastMonth.year,
    lastMonth.month,
    today.day.clamp(1, lastMonth.lastDay.day),
    19,
    5,
  );

  testWidgets('the feed and search render only a viewport of a dense month', (
    tester,
  ) async {
    await _mount(
      tester,
      List.generate(
        500,
        (i) => _entry(
          'note-$i',
          'Note $i',
          'Texte',
          now.subtract(Duration(seconds: i)),
        ),
      ),
    );
    final cards = find.byType(JournalEntryCard);
    expect(cards.evaluate().length, inInclusiveRange(1, 16));
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -1500),
    );
    await tester.pumpAndSettle();
    expect(cards.evaluate().length, inInclusiveRange(1, 20));
    await tester.tap(find.byTooltip('Rechercher dans le journal'));
    await tester.pumpAndSettle();
    expect(find.text('500 notes'), findsOneWidget);
    expect(cards.evaluate().length, inInclusiveRange(1, 16));
  });

  testWidgets('a past entry comes back as a memory and opens for reading', (
    tester,
  ) async {
    await _mount(tester, [
      _entry('table', 'Une place à table', 'Lina m’a gardé une place.', now),
      _entry(
        'courage',
        'Oser dire bonjour',
        'Ça paraît petit, mais pour moi ça compte.',
        monthAgo,
        mood: 'sad',
      ),
    ]);

    await tester.scrollUntilVisible(
      find.text('Il y a un mois'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Il y a un mois'), findsOneWidget);
    await tester.ensureVisible(find.text('Relire cette note'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Relire cette note'));
    await tester.pumpAndSettle();

    expect(find.text('Supprimer'), findsNothing);
    expect(find.byTooltip('Actions de la note'), findsOneWidget);
    expect(find.textContaining('Mal ·'), findsOneWidget);
    expect(
      find.text('Ça paraît petit, mais pour moi ça compte.'),
      findsOneWidget,
    );
  });

  for (final discard in [true, false]) {
    testWidgets(
      'close prompt pauses autosave until user decides (discard=$discard)',
      (tester) async {
        final repository = _Repository([]);
        await _mount(tester, [], repository: repository);
        await tester.tap(find.text('Écrire'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, 'Note en cours');
        await tester.tap(find.byTooltip('Réduire la note'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 3));
        expect(repository.createdContents, isEmpty);
        await tester.tap(
          find.text(discard ? 'Abandonner les modifications' : 'Annuler'),
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(
          repository.createdContents,
          discard ? isEmpty : ['Note en cours'],
        );
        expect(
          find.byType(JournalEditorSheet),
          discard ? findsNothing : findsOneWidget,
        );
      },
    );
  }

  testWidgets(
    'closing a title-only note offers to keep it without publishing it',
    (tester) async {
      final repo = _Repository([]);
      await _mount(tester, [], repository: repo);
      await tester.tap(find.text('Écrire'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Juste un titre');
      await tester.tap(find.byTooltip('Réduire la note'));
      await tester.pumpAndSettle();
      expect(find.text('Garder le brouillon'), findsOneWidget);
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(find.text('Juste un titre'), findsOneWidget);
      expect(repo.createdContents, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a title alone stays open and requests the body', (tester) async {
    final repo = _Repository([]);
    await _mount(tester, [], repository: repo);
    await tester.tap(find.text('Écrire'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Mon titre');
    await tester.ensureVisible(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(
      find.text('Ajoute quelques mots pour enregistrer ta note.'),
      findsOneWidget,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).last).focusNode!.hasFocus,
      isTrue,
    );
    expect(repo.createdContents, isEmpty);
    await tester.enterText(find.byType(TextField).last, 'Le corps de la note.');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Terminé'), findsOneWidget);
    expect(repo.createdContents, ['Le corps de la note.']);
  });

  testWidgets('gratitude counts only when the new note is saved', (
    tester,
  ) async {
    final repository = _Repository([])..failCreation = true;
    final activities = await _mount(tester, [], repository: repository);
    final context = tester.element(find.byType(JournalPage));
    unawaited(
      showJournalEditor(
        context,
        provider: context.read<JournalProvider>(),
        initialPrompt: gratitudePrompt,
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Au soleil.');
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(activities.snapshot.rituals, isEmpty);
    repository.failCreation = false;
    await tester.ensureVisible(find.text('Enregistrer'));
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    await activities.flushed;
    expect(
      activities.snapshot.rituals[today]?.isDone(AccueilRitual.gratitude),
      isTrue,
    );
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('deleting from the reading page removes the entry', (
    tester,
  ) async {
    final repository = _Repository([
      _entry('table', 'Une place à table', 'Lina m’a gardé une place.', now),
    ]);
    await _mount(tester, repository.items, repository: repository);
    expect(find.text('Pour commencer'), findsNothing);

    await tester.tap(find.text('Une place à table'));
    await tester.pumpAndSettle();
    expect(find.text('Supprimer'), findsNothing);
    await tester.tap(
      find.descendant(
        of: find.byType(JournalBar),
        matching: find.byTooltip('Actions de la note'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer la note'));
    await tester.pumpAndSettle();

    expect(find.byType(JournalEntryPage), findsNothing);
    expect(find.text('Une place à table'), findsNothing);
    expect(repository.items, isEmpty);
    expect(find.text('Note supprimée de ton journal.'), findsOneWidget);
    expect(find.text('Écrire librement'), findsOneWidget);
    expect(find.text('Idée pour t’inspirer (facultatif)'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Note supprimée de ton journal.'), findsNothing);
  });

  testWidgets('search narrows the loaded entries by word and mood', (
    tester,
  ) async {
    await _mount(tester, [
      _entry(
        'oral',
        'Avant l’oral',
        'Je répète mon oral.',
        now,
        mood: 'neutral',
      ),
      _entry('walk', 'Un banc', 'Dix minutes au soleil.', now, mood: 'happy'),
      _entry('bus', 'Le bus', 'Rien à voir avec un ORAL.', now, mood: 'sad'),
    ]);

    await tester.tap(find.byTooltip('Rechercher dans le journal'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'oral');
    await tester.pump();
    expect(find.text('2 notes pour « oral »'), findsOneWidget);

    await tester.tap(
      find.bySemanticsLabel(
        'Filtrer les notes ${MoodType.neutral.label.toLowerCase()}',
      ),
    );
    await tester.pump();
    expect(find.text('1 note pour « oral »'), findsOneWidget);
    expect(find.text('Le bus'), findsNothing);

    await tester.enterText(find.byType(TextField), 'introuvable');
    await tester.pump();
    expect(find.textContaining('Aucune note avec ces mots.'), findsOneWidget);
    await tester.tap(find.byTooltip('Effacer la recherche'));
    await tester.pump();
    expect(find.text('1 note'), findsOneWidget);
    expect(find.text('Le bus'), findsNothing);
  });

  testWidgets('empty search explains when notes will appear', (tester) async {
    await _mount(tester, [], reduced: true);
    await tester.tap(find.byTooltip('Rechercher dans le journal'));
    await tester.pumpAndSettle();
    expect(find.text('Ton journal est encore vide'), findsOneWidget);
    expect(find.text('Tous les mois'), findsNothing);
    expect(find.text('0 notes'), findsNothing);
  });

  testWidgets('search filters fit a narrow screen and expose touch targets', (
    tester,
  ) async {
    await _mount(tester, [
      _entry('a', 'Promenade', 'Dans le parc.', now, mood: 'veryHappy'),
    ], scale: 2);
    tester.view.physicalSize = const Size(280, 568);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Rechercher dans le journal'));
    await tester.pumpAndSettle();
    for (final mood in MoodType.values) {
      final filter = find.bySemanticsLabel(
        'Filtrer les notes ${mood.label.toLowerCase()}',
      );
      expect(tester.getSize(filter), const Size.square(48));
    }
    await tester.enterText(find.byType(TextField), 'arbre');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Effacer la recherche'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'editing keeps the text and focus when the keyboard opens and rotates',
    (tester) async {
      await _mount(tester, [_entry('a', 'Promenade', 'Dans le parc.', now)]);
      final moreButton = find.byTooltip('Actions de la note').first;
      await tester.ensureVisible(moreButton);
      await tester.tap(moreButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Modifier'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField).first);
      await tester.pump();
      tester.view.physicalSize = const Size(320, 568);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .focusNode
            .hasFocus,
        isTrue,
      );
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(568, 320);
      tester.view.viewInsets = const FakeViewPadding(bottom: 184);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).last)
            .focusNode
            .hasFocus,
        isTrue,
      );
      expect(find.text('Dans le parc.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the question of the day changes and stays for that day', (
    tester,
  ) async {
    final activities = await _mount(tester, [
      _entry('table', 'Une place à table', 'Lina m’a gardé une place.', now),
    ]);
    final shown = activities.snapshot.journalQuestionIndex(
      today,
      journalQuestions.length,
    );
    expect(find.text(journalQuestions[shown]), findsOneWidget);

    await tester.tap(find.byTooltip('Changer la question'));
    await tester.pumpAndSettle();
    final next = (shown + 1) % journalQuestions.length;
    expect(find.text(journalQuestions[next]), findsOneWidget);
    expect(activities.snapshot.journalQuestion?.day, today);
    await tester.tap(find.text(journalQuestions[next]));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<JournalEditorSheet>(find.byType(JournalEditorSheet))
          .initialPrompt,
      journalQuestions[next],
    );
    await tester.tap(find.text(journalQuestions[next]));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AppSheetPanel),
        matching: find.text(journalFreePrompt),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(journalFreePrompt), findsOneWidget);
  });

  testWidgets('the active question is never duplicated among suggestions', (
    tester,
  ) async {
    await _mount(tester, []);
    for (var i = 0; i < journalQuestions.length; i++) {
      for (final prompt in journalPrompts) {
        expect(find.text(prompt), findsOneWidget);
      }
      await tester.tap(find.byTooltip('Changer la question'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the same card expands in place for the first note', (
    tester,
  ) async {
    final observer = _Routes();
    await _mount(tester, [], observer: observer);
    final card = find.byKey(const Key('journal-composer-card'));
    final collapsed = tester.getSize(card).height;
    final originalCard = tester.element(card);
    expect(find.byType(MascotWithAccessories), findsNothing);
    expect(find.text('Écrire librement'), findsOneWidget);
    expect(find.text('Idée pour t’inspirer (facultatif)'), findsOneWidget);
    final routes = observer.pushes;
    await tester.tap(find.text('Écrire'));
    await tester.pumpAndSettle();
    expect(tester.getSize(card).height, greaterThan(collapsed));
    expect(tester.element(card), same(originalCard));
    expect(observer.pushes, routes);
    expect(find.byType(JournalEditorSheet), findsOneWidget);
    expect(find.text('0 mots'), findsOneWidget);
    expect(
      tester
          .widget<JournalEditorSheet>(find.byType(JournalEditorSheet))
          .initialPrompt,
      isNull,
    );
    await tester.tap(find.byTooltip('Réduire la note'));
    await tester.pumpAndSettle();
    expect(find.byType(JournalEditorSheet), findsNothing);
    expect(tester.getSize(card).height, collapsed);
    expect(observer.pushes, routes);
  });

  testWidgets(
    'the first autosave keeps the editor and later words in the same card',
    (tester) async {
      final repository = _Repository([])..creationGate = Completer<void>();
      await _mount(tester, [], repository: repository);
      await tester.tap(find.text('Écrire'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Ma première note');
      await tester.pump(const Duration(seconds: 2));
      final editor = tester.state(find.byType(JournalEditorSheet));
      repository.creationGate!.complete();
      await tester.pump();
      expect(tester.state(find.byType(JournalEditorSheet)), same(editor));
      expect(find.text('Ma première note'), findsWidgets);
      expect(repository.createdContents, ['Ma première note']);
      await tester.ensureVisible(find.text('Terminé'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Terminé'));
      await tester.pumpAndSettle();
      expect(find.byType(JournalEditorSheet), findsNothing);
      expect(find.text('Ma première note'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'a failed first save keeps the expanded note available for retry',
    (tester) async {
      final repository = _Repository([])..failCreation = true;
      await _mount(tester, [], repository: repository);
      await tester.tap(find.text('Écrire'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'À conserver');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byType(JournalEditorSheet), findsOneWidget);
      expect(find.text('À conserver'), findsOneWidget);
      expect(find.text('Enregistrement impossible. Réessaie.'), findsOneWidget);
      repository.failCreation = false;
      await tester.ensureVisible(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(find.byType(JournalEditorSheet), findsNothing);
      expect(find.text('À conserver'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'inline writing remains scrollable with large text and the keyboard',
    (tester) async {
      await _mount(tester, [], scale: 3);
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(
        tester.element(find.text('Écrire')),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Écrire'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Texte agrandi');
      await tester.ensureVisible(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(find.text('Texte agrandi'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'reduced motion expands directly without a route or layout mutation',
    (tester) async {
      final observer = _Routes();
      await _mount(tester, [], observer: observer, reduced: true);
      final routes = observer.pushes;
      await tester.tap(find.byKey(const Key('journal-composer-card')));
      await tester.pumpAndSettle();
      expect(find.byType(JournalEditorSheet), findsOneWidget);
      expect(observer.pushes, routes);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Réduire la note'));
      await tester.pumpAndSettle();
      expect(find.byType(JournalEditorSheet), findsNothing);
    },
  );

  testWidgets(
    'tapping the card actions menu lets the user edit or delete the entry',
    (tester) async {
      final repository = _Repository([
        _entry('table', 'Une place à table', 'Lina m’a gardé une place.', now),
      ]);
      await _mount(tester, repository.items, repository: repository);

      final moreButton = find.byTooltip('Actions de la note').first;
      await tester.ensureVisible(moreButton);
      await tester.pump();
      await tester.tap(moreButton);
      await tester.pumpAndSettle();

      expect(find.text('Cette note'), findsOneWidget);
      expect(find.text('Modifier'), findsOneWidget);
      expect(find.text('Supprimer'), findsOneWidget);
      expect(find.text('Confidentialité'), findsNothing);

      await tester.tap(find.text('Modifier'));
      await tester.pumpAndSettle();

      expect(find.byType(JournalEditorSheet), findsOneWidget);
      final fields = tester
          .widgetList<TextField>(
            find.descendant(
              of: find.byType(JournalEditorSheet),
              matching: find.byType(TextField),
            ),
          )
          .toList();
      expect(fields, hasLength(2));
      expect(fields[0].controller?.text, 'Une place à table');
      expect(fields[1].controller?.text, 'Lina m’a gardé une place.');

      await tester.tap(find.byTooltip('Fermer l’éditeur'));
      await tester.pumpAndSettle();
      expect(find.byType(JournalEditorSheet), findsNothing);

      await tester.tap(moreButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Supprimer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Supprimer la note'));
      await tester.pumpAndSettle();

      expect(find.text('Une place à table'), findsNothing);
      expect(repository.items, isEmpty);
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'reading page exposes one actions button listing edit, privacy and delete',
    (tester) async {
      await _mount(tester, [
        _entry('table', 'Une place à table', 'Lina m’a gardé une place.', now),
      ]);

      final cardTitle = find.text('Une place à table');
      await tester.ensureVisible(cardTitle);
      await tester.pumpAndSettle();
      await tester.tap(cardTitle);
      await tester.pumpAndSettle();

      final barActions = find.descendant(
        of: find.byType(JournalBar),
        matching: find.byTooltip('Actions de la note'),
      );
      expect(barActions, findsOneWidget);
      expect(find.text('Supprimer'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(JournalBar),
          matching: find.byTooltip('Modifier la note'),
        ),
        findsNothing,
      );

      await tester.tap(barActions);
      await tester.pumpAndSettle();

      final sheet = find.byType(AppSheetPanel);
      expect(find.text('Cette note'), findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text('Modifier')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Confidentialité')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Supprimer')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'writing defaults to free writing while the optional inspiration stays available',
    (tester) async {
      final activities = await _mount(tester, [
        _entry('table', 'Une place à table', 'Lina m’a gardé une place.', now),
      ]);
      final shown = activities.snapshot.journalQuestionIndex(
        today,
        journalQuestions.length,
      );
      final question = journalQuestions[shown];

      await tester.tap(find.text('Écrire'));
      await tester.pumpAndSettle();

      expect(find.byType(JournalEditorSheet), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(JournalEditorSheet),
          matching: find.text(journalFreePrompt),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(JournalEditorSheet),
          matching: find.text(question),
        ),
        findsNothing,
      );

      await tester.tap(find.byTooltip('Réduire la note'));
      await tester.pumpAndSettle();
      expect(find.byType(JournalEditorSheet), findsNothing);

      expect(find.text('Idée pour t’inspirer (facultatif)'), findsOneWidget);
      await tester.tap(find.byTooltip('Changer la question'));
      await tester.pumpAndSettle();
      final nextQuestion =
          journalQuestions[(shown + 1) % journalQuestions.length];
      expect(find.text(nextQuestion), findsOneWidget);

      await tester.tap(find.text(nextQuestion));
      await tester.pumpAndSettle();
      expect(find.byType(JournalEditorSheet), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(JournalEditorSheet),
          matching: find.text(nextQuestion),
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(
          of: find.byType(JournalEditorSheet),
          matching: find.text(nextQuestion),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AppSheetPanel),
          matching: find.text(journalFreePrompt),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(JournalEditorSheet),
          matching: find.text(journalFreePrompt),
        ),
        findsOneWidget,
      );
    },
  );

  test('historical and current mood labels preserve their stored meaning', () {
    final aliases = <MoodType, List<String>>{
      MoodType.verySad: [
        'verySad',
        'Très triste',
        'Éprouvé',
        'eprouve',
        'Très mal',
      ],
      MoodType.sad: ['sad', 'Triste', 'Vulnérable', 'vulnerable', 'Mal'],
      MoodType.neutral: ['neutral', 'Neutre', 'Paisible', 'Bof'],
      MoodType.happy: ['happy', 'Joyeux', 'Serein', 'Bien'],
      MoodType.veryHappy: [
        'veryHappy',
        'Très joyeux',
        'Rayonnant',
        'Très bien',
      ],
    };
    for (final entry in aliases.entries) {
      for (final label in entry.value) {
        expect(parseJournalMood(label), entry.key, reason: label);
        expect(
          parseJournalMood('  ${label.toUpperCase()}  '),
          entry.key,
          reason: label,
        );
      }
    }
    expect(parseJournalMood('inconnue'), isNull);
  });

  test('a memory is only an entry about one month old', () {
    final day = CivilDay(2026, 10, 22);
    final near = _entry('a', 'A', 'a', DateTime(2026, 9, 25, 12));
    final far = _entry('b', 'B', 'b', DateTime(2026, 9, 2, 12));
    expect(journalMemory([near, far], day)?.id, 'a');
    expect(journalMemory([far], day), isNull);
  });

  test(
    'text export includes local drafts without presenting them as saved',
    () {
      final text = journalExportText(
        [
          _entry(
            'saved',
            'Mon titre',
            'Texte enregistré',
            DateTime(2026, 10, 22),
          ),
        ],
        (_) => '22 octobre 2026',
        drafts: [
          {
            'id': 'new',
            'data': {'title': '', 'content': 'Encore en brouillon'},
          },
        ],
      );
      expect(text, contains('22 octobre 2026\nMon titre\n\nTexte enregistré'));
      expect(
        text,
        contains('Brouillon\n$journalFallbackTitle\n\nEncore en brouillon'),
      );
    },
  );
}
