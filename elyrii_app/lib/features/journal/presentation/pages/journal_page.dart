import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../../app/router/app_shell.dart';
import '../../../../core/localization/app_dates.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/glass_bar_button.dart';
import '../../../../core/widgets/section_sky_header.dart';
import '../../../dashboard/data/accueil_activities.dart';
import '../../../dashboard/domain/civil_day.dart';
import '../../../dashboard/presentation/mood_presentation.dart';
import '../../domain/journal_feed.dart';
import '../providers/journal_provider.dart';
import '../widgets/journal_entry_card.dart';
import '../widgets/journal_editor_sheet.dart';
import '../widgets/journal_sheets.dart';
import 'journal_entry_page.dart';
import 'journal_search_page.dart';

class JournalPage extends StatefulWidget {
  const JournalPage({super.key});

  @override
  State<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<JournalPage> {
  final _scroll = ScrollController();
  final _composer = GlobalKey();
  final _editor = GlobalKey();
  bool _writing = false;
  bool _revealPending = false;
  String? _writingOwner;
  String? _prompt;
  String? _draftKey;
  MoodType? _mood;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_loadMoreNearEnd);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(context.read<JournalProvider>().loadEntries());
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _loadMoreNearEnd() {
    final provider = context.read<JournalProvider>();
    if (_scroll.position.extentAfter < AppDimensions.sectionSkyHeight &&
        provider.hasMore &&
        !provider.loadingMore) {
      unawaited(provider.loadMore());
    }
  }

  JournalProvider get _provider => context.read<JournalProvider>();
  bool get _isWriting => _writing && _writingOwner == _provider.owner;

  void _write({String? prompt, MoodType? mood, String? draftKey}) {
    if (_writing && _writingOwner == _provider.owner) return;
    setState(() {
      _writing = true;
      _revealPending = true;
      _writingOwner = _provider.owner;
      _prompt = prompt;
      _draftKey = draftKey;
      _mood = mood;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealComposer());
  }

  void _revealComposer({bool animationFinished = false}) {
    if (!mounted || !_isWriting || !_revealPending || !_scroll.hasClients) {
      return;
    }
    final box = _composer.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced || animationFinished) _revealPending = false;
    final top =
        MediaQuery.paddingOf(context).top +
        AppDimensions.accueilBarHeight +
        AppDimensions.spacing12;
    final target = (_scroll.offset + box.localToGlobal(Offset.zero).dy - top)
        .clamp(0.0, _scroll.position.maxScrollExtent);
    if (reduced) {
      _scroll.jumpTo(target);
    } else {
      unawaited(
        _scroll.animateTo(
          target,
          duration: AppMotion.sheetEnter,
          curve: AppMotion.accueilEase,
        ),
      );
    }
  }

  void _collapse() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _writing = false);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<JournalProvider>();
    final activities = context.watch<AccueilActivities?>();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final today = CivilDay.fromLocal(DateTime.now());
    final entries = provider.entries;
    final memory = journalMemory(entries, today);
    final showEmptyStatus =
        entries.isEmpty &&
        provider.latestDraft == null &&
        !_isWriting &&
        (provider.isLoading || provider.error != null);

    return Scaffold(
      backgroundColor: AppColors.sectionBody(dark),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppDimensions.maxContentWidth,
          ),
          child: Stack(
            children: [
              CustomScrollView(
                controller: _scroll,
                physics: const ClampingScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Stack(
                      children: [
                        const SectionSkyHeader(
                          title: 'Journal',
                          scene: Landscape.window,
                          height: AppDimensions.journalSkyHeight,
                        ),
                        Padding(
                          padding: const EdgeInsets.only(
                            top:
                                AppDimensions.journalSkyHeight -
                                AppDimensions.sectionBodyOverlap,
                          ),
                          child: SectionSkyBody(
                            bottomPadding: AppDimensions.accueilSectionGap,
                            child: showEmptyStatus
                                ? _withoutEntries(provider)
                                : _compose(provider, activities, today, dark),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDimensions.pageHorizontalPadding,
                    ),
                    sliver: SliverList.builder(
                      itemCount: entries.length,
                      itemBuilder: (context, index) => _TimelineEntry(
                        entries: entries,
                        index: index,
                        memory: memory,
                        onMore: (entry) => showJournalEntryActions(
                          context,
                          provider: provider,
                          entry: entry,
                        ),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        AppDimensions.pageHorizontalPadding,
                        AppDimensions.accueilSectionGap,
                        AppDimensions.pageHorizontalPadding,
                        AppShell.bottomClearanceOf(context),
                      ),
                      child: Column(
                        children: [
                          if (!showEmptyStatus) ...[
                            if (provider.loadingMore)
                              const Center(child: CircularProgressIndicator())
                            else if (provider.error case final error?)
                              Column(
                                children: [
                                  Text(
                                    error,
                                    textAlign: TextAlign.center,
                                    style: AppTextStyles.bodySmall(
                                      color: context.textSecondary,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: provider.hasMore
                                        ? provider.loadMore
                                        : provider.loadEntries,
                                    child: const Text('Réessayer'),
                                  ),
                                ],
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              _TopBar(
                scroll: _scroll,
                onSearch: () =>
                    pushJournalPage(context, const JournalSearchPage()),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _withoutEntries(JournalProvider provider) {
    if (provider.isLoading) {
      return const Padding(
        padding: EdgeInsets.all(AppDimensions.spacing48),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (provider.error case final error?) {
      return Column(
        spacing: AppDimensions.spacing12,
        children: [
          Text(
            error,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMedium(color: context.textSecondary),
          ),
          TextButton(
            onPressed: provider.loadEntries,
            child: const Text('Réessayer'),
          ),
        ],
      );
    }
    return const SizedBox.shrink();
  }

  Widget _compose(
    JournalProvider provider,
    AccueilActivities? activities,
    CivilDay today,
    bool dark,
  ) {
    final question =
        journalQuestions[activities?.snapshot.journalQuestionIndex(
              today,
              journalQuestions.length,
            ) ??
            CivilDay(1970, 1, 1).daysUntil(today) % journalQuestions.length];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppDimensions.accueilSectionGap,
      children: [
        _Composer(
          key: _composer,
          onExpanded: () => WidgetsBinding.instance.addPostFrameCallback(
            (_) => _revealComposer(animationFinished: true),
          ),
          editor: _isWriting
              ? JournalEditorSheet(
                  key: _editor,
                  provider: provider,
                  initialPrompt: _prompt,
                  draftKey: _draftKey,
                  initialMood: _mood,
                  onClose: _collapse,
                )
              : null,
          onWrite: () => _write(prompt: null),
          onMood: () async {
            final mood = await showJournalMoodPicker(context);
            if (mood != null && mounted) _write(prompt: null, mood: mood);
          },
        ),
        if (!_isWriting && provider.latestDraft != null)
          Material(
            color: AppColors.primaryText(dark).withValues(alpha: .09),
            borderRadius: BorderRadius.circular(AppDimensions.radius14),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              iconColor: AppColors.primaryText(dark),
              leading: const Icon(Icons.edit_note_rounded),
              title: Text(
                'Reprendre mon brouillon',
                style: AppTextStyles.titleSmall(
                  color: AppColors.primaryText(dark),
                ),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _write(draftKey: provider.latestDraft),
            ),
          ),
        if (!_isWriting)
          _OptionalInspiration(
            question: question,
            onUsePrompt: () => _write(prompt: question),
            onNextQuestion: activities == null
                ? null
                : () => activities.nextJournalQuestion(
                    day: today,
                    count: journalQuestions.length,
                  ),
          ),
        if (provider.entries.isEmpty && !_isWriting)
          _WritingIdeas(
            question: question,
            onWrite: (prompt) => _write(prompt: prompt),
          ),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  final ScrollController scroll;
  final VoidCallback onSearch;
  const _TopBar({required this.scroll, required this.onSearch});

  @override
  Widget build(BuildContext context) => SectionSkyBar(
    scroll: scroll,
    title: 'Journal',
    trailing: GlassBarButton(
      icon: Symbols.search_rounded,
      tooltip: 'Rechercher dans le journal',
      onPressed: onSearch,
    ),
  );
}

class _Composer extends StatelessWidget {
  final Widget? editor;
  final VoidCallback onExpanded;
  final VoidCallback onWrite;
  final VoidCallback onMood;
  const _Composer({
    super.key,
    this.editor,
    required this.onExpanded,
    required this.onWrite,
    required this.onMood,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final content =
        editor ??
        InkWell(
          onTap: onWrite,
          child: Padding(
            padding: const EdgeInsets.all(AppDimensions.spacing16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppDimensions.spacing12,
              children: [
                Text(
                  'Écrire librement',
                  style: AppTextStyles.titleLarge(color: context.textPrimary),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Écris ce qui te passe par la tête…',
                      style: AppTextStyles.bodyLarge(
                        color: context.textSecondary,
                      ),
                    ),
                    for (var line = 0; line < 2; line++)
                      Divider(
                        height: AppDimensions.spacing24,
                        color: AppColors.primaryText(dark)
                            .withValues(alpha: .19),
                      ),
                  ],
                ),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppDimensions.spacing12,
                  runSpacing: AppDimensions.spacing8,
                  children: [
                    IconButton(
                      tooltip: 'Ajouter une humeur',
                      onPressed: onMood,
                      constraints: const BoxConstraints.tightFor(
                        width: AppDimensions.controlSize,
                        height: AppDimensions.controlSize,
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.tintSoft(dark),
                      ),
                      icon: Icon(
                        Symbols.sentiment_calm_rounded,
                        size: AppDimensions.iconSm,
                        color: AppColors.primaryText(dark),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: onWrite,
                      icon: const Icon(
                        Symbols.edit_rounded,
                        size: AppDimensions.iconSm,
                      ),
                      label: const Text('Écrire'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, AppDimensions.controlSize),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppDimensions.spacing16,
                        ),
                        backgroundColor: AppColors.primaryText(dark),
                        foregroundColor: AppColors.onTint(dark),
                        textStyle: AppTextStyles.buttonSmall(),
                        shape: const StadiumBorder(),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
    return Material(
      key: const Key('journal-composer-card'),
      color: dark ? AppColors.surfaceDark : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radius20),
        side: BorderSide(
          color: AppColors.primaryText(dark).withValues(alpha: .5),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: MediaQuery.disableAnimationsOf(context)
          ? content
          : AnimatedSize(
              onEnd: onExpanded,
              duration: AppMotion.sheetEnter,
              curve: AppMotion.accueilEase,
              alignment: Alignment.topCenter,
              child: content,
            ),
    );
  }
}

class _OptionalInspiration extends StatelessWidget {
  final String question;
  final VoidCallback onUsePrompt;
  final VoidCallback? onNextQuestion;
  const _OptionalInspiration({
    required this.question,
    required this.onUsePrompt,
    required this.onNextQuestion,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: AppColors.journalEntry(dark),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radius14),
        side: BorderSide(color: AppColors.journalEntryBorder(dark), width: .5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: InkWell(
              onTap: onUsePrompt,
              child: Padding(
                padding: const EdgeInsets.all(AppDimensions.spacing16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppDimensions.spacing12,
                  children: [
                    Icon(
                      Symbols.lightbulb_rounded,
                      size: AppDimensions.iconSm,
                      color: AppColors.journalAccent(dark),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: AppDimensions.spacing4,
                        children: [
                          Text(
                            'Idée pour t’inspirer (facultatif)',
                            style: AppTextStyles.bodySmall(
                              color: context.textSecondary,
                            ),
                          ),
                          Text(
                            question,
                            style: AppTextStyles.bodyMedium(
                              color: context.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (onNextQuestion != null)
            IconButton(
              tooltip: 'Changer la question',
              onPressed: onNextQuestion,
              constraints: const BoxConstraints.tightFor(
                width: AppDimensions.controlSize,
                height: AppDimensions.controlSize,
              ),
              icon: Icon(
                Symbols.refresh_rounded,
                size: AppDimensions.iconSm,
                color: AppColors.journalAccent(dark),
              ),
            ),
        ],
      ),
    );
  }
}

class _TimelineEntry extends StatelessWidget {
  final List<JournalEntry> entries;
  final int index;
  final JournalEntry? memory;
  final ValueChanged<JournalEntry> onMore;
  const _TimelineEntry({
    required this.entries,
    required this.index,
    required this.memory,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final entry = entries[index];
    final date = entry.createdAt.toLocal();
    final day = CivilDay.fromLocal(date);
    final previous = index == 0
        ? null
        : CivilDay.fromLocal(entries[index - 1].createdAt);
    final first = previous?.civilMonth != day.civilMonth;
    final last =
        index + 1 == entries.length ||
        CivilDay.fromLocal(entries[index + 1].createdAt).civilMonth !=
            day.civilMonth;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (first) ...[
          if (index > 0) const SizedBox(height: AppDimensions.journalMonthGap),
          _MonthHeading(month: day.civilMonth),
          if (memory case final note?
              when CivilDay.fromLocal(note.createdAt).civilMonth ==
                  day.civilMonth) ...[
            _Memory(entry: note, onOpen: () => openJournalEntry(context, note)),
            const SizedBox(height: AppDimensions.spacing20),
          ],
        ],
        Stack(
          children: [
            Positioned(
              left: AppDimensions.journalThreadInset,
              top: first ? AppDimensions.journalThreadTop : 0,
              bottom: last ? AppDimensions.journalThreadBottom : 0,
              child: SizedBox(
                width: AppDimensions.dividerThickness,
                child: ColoredBox(color: AppColors.journalThread(dark)),
              ),
            ),
            Padding(
              padding: EdgeInsets.only(
                bottom: last ? 0 : AppDimensions.spacing20,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppDimensions.spacing12,
                children: [
                  SizedBox(
                    width: AppDimensions.journalDayColumn,
                    child: day != previous ? _DayStamp(date) : null,
                  ),
                  Expanded(
                    child: JournalEntryCard(
                      entry: entry,
                      onTap: () => openJournalEntry(context, entry),
                      onMore: () => onMore(entry),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _MonthHeading extends StatelessWidget {
  final CivilMonth month;
  const _MonthHeading({required this.month});
  @override
  Widget build(BuildContext context) {
    final name = AppDates.format(DateTime(month.year, month.month), 'MMMM');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.spacing16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                '${name[0].toUpperCase()}${name.substring(1)}',
                style: AppTextStyles.titleMedium(color: context.textPrimary),
              ),
            ),
          ),
          Text(
            '${month.year}',
            style: AppTextStyles.bodySmall(color: context.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _DayStamp extends StatelessWidget {
  final DateTime date;
  const _DayStamp(this.date);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ColoredBox(
      color: AppColors.sectionBody(dark),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppDimensions.spacing4),
        child: Column(
          spacing: AppDimensions.spacing2,
          children: [
            Text(
              '${date.day}',
              style: AppTextStyles.headlineSmall(
                color: AppColors.journalAccent(dark),
              ),
            ),
            Text(
              AppDates.format(date, 'E'),
              style: AppTextStyles.moodLabel(color: context.textTertiary),
            ),
          ],
        ),
      ),
    );
  }
}

class _Memory extends StatelessWidget {
  final JournalEntry entry;
  final VoidCallback onOpen;
  const _Memory({required this.entry, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final quote = (entry.content ?? '').trim();
    return Padding(
      padding: const EdgeInsets.only(
        left: AppDimensions.journalDayColumn + AppDimensions.spacing12,
      ),
      child: Container(
        padding: const EdgeInsets.all(AppDimensions.spacing16),
        decoration: BoxDecoration(
          color: AppColors.journalEntry(dark),
          borderRadius: BorderRadius.circular(AppDimensions.radius20),
          border: Border.all(
            color: AppColors.journalEntryBorder(dark),
            width: .5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppDimensions.spacing8,
          children: [
            Text(
              'Il y a un mois',
              style: AppTextStyles.bodySmall(
                color: AppColors.journalAccent(dark),
              ),
            ),
            if (quote.isNotEmpty)
              Container(
                padding: const EdgeInsets.only(left: AppDimensions.spacing8),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: AppColors.journalAccent(dark),
                      width: AppDimensions.borderWidthMedium,
                    ),
                  ),
                ),
                child: Text(
                  '« $quote »',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMedium(color: context.textSecondary),
                ),
              ),
            TextButton.icon(
              onPressed: onOpen,
              iconAlignment: IconAlignment.end,
              icon: const Icon(
                Symbols.arrow_forward_rounded,
                size: AppDimensions.iconSm,
              ),
              label: const Text('Relire cette note'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                foregroundColor: AppColors.primaryText(dark),
                textStyle: AppTextStyles.buttonSmall(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WritingIdeas extends StatelessWidget {
  final ValueChanged<String?> onWrite;
  final String question;
  const _WritingIdeas({required this.onWrite, required this.question});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppDimensions.spacing12,
      children: [
        Text(
          'Pour commencer',
          style: AppTextStyles.titleMedium(color: context.textPrimary),
        ),
        Text(
          'Besoin d’un point de départ ? Ces idées sont facultatives.',
          style: AppTextStyles.bodyMedium(color: context.textSecondary),
        ),
        for (final prompt in journalPrompts.where((text) => text != question))
          Material(
            color: Colors.transparent,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onWrite(prompt),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppDimensions.controlSize,
                ),
                child: Row(
                  spacing: AppDimensions.spacing12,
                  children: [
                    Icon(
                      Symbols.edit_note_rounded,
                      size: AppDimensions.iconSm,
                      color: AppColors.journalAccent(dark),
                    ),
                    Expanded(
                      child: Text(
                        prompt,
                        style: AppTextStyles.bodyMedium(
                          color: context.textPrimary,
                        ),
                      ),
                    ),
                    Icon(
                      Symbols.arrow_forward_rounded,
                      size: AppDimensions.iconSm,
                      color: AppColors.journalAccent(dark),
                    ),
                  ],
                ),
              ),
            ),
          ),
        TextButton(
          onPressed: () => onWrite(null),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.journalAccent(dark),
          ),
          child: const Text('Écrire librement'),
        ),
      ],
    );
  }
}
