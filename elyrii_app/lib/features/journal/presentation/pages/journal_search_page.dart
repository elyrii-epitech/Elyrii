import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../../core/localization/app_dates.dart';
import '../../../../core/localization/localization.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/section_status.dart';
import '../../../dashboard/domain/civil_day.dart';
import '../../../dashboard/presentation/mood_presentation.dart';
import '../../domain/journal_feed.dart';
import '../providers/journal_provider.dart';
import '../widgets/journal_entry_card.dart';
import '../widgets/journal_sheets.dart';
import 'journal_entry_page.dart';

class JournalSearchPage extends StatefulWidget {
  const JournalSearchPage({super.key});

  @override
  State<JournalSearchPage> createState() => _JournalSearchPageState();
}

class _JournalSearchPageState extends State<JournalSearchPage> {
  final _query = TextEditingController();
  MoodType? _mood;
  CivilMonth? _month;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  String _monthName(CivilMonth month) {
    final label = AppDates.format(
      DateTime(month.year, month.month),
      'MMMM yyyy',
      locale: context.l10n.localeName,
    );
    return '${label[0].toUpperCase()}${label.substring(1)}';
  }

  Future<void> _pickMonth(List<JournalEntry> entries) async {
    final months = {
      for (final entry in entries)
        CivilDay.fromLocal(entry.createdAt).civilMonth,
    };
    final picked = await showJournalSheet<(CivilMonth?,)>(
      context,
      title: context.l10n.whichMonth,
      child: Builder(
        builder: (sheet) => JournalRowGroup(
          children: [
            JournalRow(
              label: sheet.l10n.allMonths,
              onTap: () => Navigator.of(sheet).pop((null,)),
            ),
            for (final month in months)
              JournalRow(
                label: _monthName(month),
                onTap: () => Navigator.of(sheet).pop((month,)),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _month = picked.$1);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<JournalProvider>();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final query = _query.text.trim();
    final results = searchJournal(
      provider.entries,
      query: query,
      mood: _mood,
      month: _month,
    );
    final count = results.length;
    final safe = MediaQuery.paddingOf(context);
    final compact =
        MediaQuery.sizeOf(context).width < AppDimensions.dockMinWidth ||
        MediaQuery.textScalerOf(context).scale(16) > 20;
    return Scaffold(
      backgroundColor: AppColors.sectionBody(dark),
      body: Stack(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppDimensions.maxContentWidth,
              ),
              child: ListView.builder(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                  AppDimensions.pageHorizontalPadding,
                  safe.top +
                      JournalBar.heightOf(context) +
                      AppDimensions.spacing12,
                  AppDimensions.pageHorizontalPadding,
                  safe.bottom + AppDimensions.spacing48,
                ),
                itemCount: 1 + count,
                itemBuilder: (context, index) => index == 0
                    ? _filters(provider, dark, query, count, compact)
                    : _result(results[index - 1], query),
              ),
            ),
          ),
          JournalBar(
            child: Row(
              spacing: AppDimensions.spacing8,
              children: [
                Expanded(
                  child: SizedBox(
                    height:
                        JournalBar.heightOf(context) - AppDimensions.spacing6,
                    child: Semantics(
                      label: context.l10n.searchNote,
                      child: TextField(
                        controller: _query,
                        autofocus: provider.entries.isNotEmpty,
                        onChanged: (_) => setState(() {}),
                        textInputAction: TextInputAction.search,
                        textAlignVertical: TextAlignVertical.center,
                        style: AppTextStyles.bodyLarge(
                          color: context.textPrimary,
                        ),
                        cursorColor: AppColors.primaryText(dark),
                        decoration: InputDecoration(
                          hintText:
                              MediaQuery.textScalerOf(context).scale(16) >= 32
                              ? context.l10n.keyword
                              : context.l10n.search,
                          hintMaxLines: 1,
                          suffixIcon: _query.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: context.l10n.clearSearch,
                                  onPressed: () => setState(_query.clear),
                                  icon: const Icon(
                                    Icons.cancel_rounded,
                                    size: AppDimensions.iconSm,
                                  ),
                                ),
                          hintStyle: AppTextStyles.bodyLarge(
                            color: context.textTertiary,
                          ),
                          prefixIcon: compact
                              ? null
                              : Icon(
                                  Symbols.search_rounded,
                                  size: AppDimensions.iconSm,
                                  color: context.textTertiary,
                                ),
                          filled: true,
                          fillColor: AppColors.track(dark),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: AppDimensions.spacing12,
                          ),
                          isDense: true,
                          border: _searchBorder,
                          enabledBorder: _searchBorder,
                          focusedBorder: _searchBorder.copyWith(
                            borderSide: BorderSide(
                              color: AppColors.journalAccent(dark),
                              width: AppDimensions.borderWidthMedium,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (compact)
                  IconButton(
                    tooltip: context.l10n.cancel,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  )
                else
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primaryText(dark),
                      backgroundColor: Colors.transparent,
                      textStyle: AppTextStyles.journalLine(),
                    ),
                    child: Text(context.l10n.cancel),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _monthFilter(List<JournalEntry> entries, bool dark) => Material(
    color: _month != null
        ? AppColors.journalPrompt(dark)
        : dark
        ? AppColors.cardDark
        : AppColors.surfaceLight,
    shape: StadiumBorder(
      side: BorderSide(
        color: dark ? AppColors.borderDark : AppColors.borderLight,
      ),
    ),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: () => _pickMonth(entries),
      child: Container(
        constraints: const BoxConstraints(minHeight: AppDimensions.controlSize),
        padding: const EdgeInsets.symmetric(horizontal: AppDimensions.spacing8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                _month == null ? context.l10n.allMonths : _monthName(_month!),
                style: AppTextStyles.pillLabel(color: context.textPrimary),
              ),
            ),
            Icon(
              Symbols.expand_more_rounded,
              size: AppDimensions.iconSm,
              color: context.textSecondary,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _filters(
    JournalProvider provider,
    bool dark,
    String query,
    int count,
    bool compact,
  ) {
    final resultCount = Semantics(
      liveRegion: true,
      child: Text(
        [
          query.isEmpty
              ? context.l10n.noteCount(count)
              : context.l10n.searchResult(context.l10n.noteCount(count), query),
          if (provider.hasMore)
            context.l10n.loadedNotes(provider.entries.length),
        ].join('\n'),
        style: AppTextStyles.bodySmall(color: context.textTertiary),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (provider.entries.isNotEmpty || _mood != null || _month != null)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              for (final mood in MoodType.values) _moodFilter(mood, dark),
            ],
          ),
        const SizedBox(height: AppDimensions.spacing8),
        if (provider.entries.isNotEmpty || provider.hasMore || _month != null)
          Flex(
            direction: compact ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: compact
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              if (compact) ...[
                _monthFilter(provider.entries, dark),
                const SizedBox(height: AppDimensions.spacing8),
                resultCount,
              ] else ...[
                Expanded(child: resultCount),
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: _monthFilter(provider.entries, dark),
                  ),
                ),
              ],
            ],
          ),
        const SizedBox(height: AppDimensions.spacing12),
        if (count == 0)
          if (provider.isLoading)
            SectionStatus.loading(context.l10n.loadingNotes)
          else if (provider.error case final error?)
            SectionStatus.retry(error, onRetry: provider.loadEntries)
          else if (provider.entries.isEmpty)
            const SectionStatus.empty(
              'Ton journal est encore vide',
              detail: 'Tu pourras retrouver tes notes ici dès que tu auras écrit la première.',
              icon: Symbols.menu_book_rounded,
            )
          else
            SectionStatus.empty(
              query.isEmpty
                  ? 'Aucune note avec ces filtres.'
                  : 'Aucune note avec ces mots.',
              detail: _month != null || _mood != null
                  ? 'Essaie un autre mois ou retire un filtre.'
                  : 'Essaie un autre mot ou une expression plus courte.',
              icon: Symbols.search_rounded,
            ),
      ],
    );
  }

  Widget _result(JournalEntry entry, String query) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.spacing12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(
              left: AppDimensions.spacing4,
              bottom: AppDimensions.spacing8,
            ),
            child: Text(
              AppDates.format(entry.createdAt.toLocal(), 'd MMMM yyyy'),
              style: AppTextStyles.bodySmall(color: context.textTertiary),
            ),
          ),
          JournalEntryCard(
            entry: entry,
            highlight: query,
            onTap: () => openJournalEntry(context, entry),
            onMore: () => showJournalEntryActions(
              context,
              provider: context.read<JournalProvider>(),
              entry: entry,
            ),
          ),
        ],
      ),
    );
  }

  Widget _moodFilter(MoodType mood, bool dark) {
    final on = _mood == mood;
    final tint = mood.colorFor(Theme.of(context).brightness);
    final ink = AppColors.readableAccent(tint, isDark: dark);
    void toggle() => setState(() => _mood = on ? null : mood);
    return Semantics(
      button: true,
      selected: on,
      label: context.l10n.filterMood(
        mood.localizedLabel(context).toLowerCase(),
      ),
      excludeSemantics: true,
      onTap: toggle,
      child: InkWell(
        onTap: toggle,
        customBorder: const CircleBorder(),
        child: Container(
          width: AppDimensions.controlSize,
          height: AppDimensions.controlSize,
          alignment: Alignment.center,
          child: Container(
            width: AppDimensions.journalTool,
            height: AppDimensions.journalTool,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: tint.withValues(alpha: on ? .24 : .1),
              border: Border.all(
                width: on
                    ? AppDimensions.borderWidthMedium
                    : AppDimensions.borderWidthThin,
                color: on ? ink : Colors.transparent,
              ),
            ),
            child: Icon(
              mood.icon,
              color: ink,
              fill: on ? 1 : 0,
              size: AppDimensions.iconMd,
            ),
          ),
        ),
      ),
    );
  }
}

final _searchBorder = OutlineInputBorder(
  borderRadius: BorderRadius.circular(AppDimensions.radius12),
  borderSide: BorderSide.none,
);
