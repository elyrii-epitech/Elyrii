import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../../core/widgets/text_fit.dart';
import '../../../../core/glass/elyrii_glass_surface.dart';
import '../../../../core/localization/app_dates.dart';
import '../../../../core/localization/localization.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/glass_bar_button.dart';
import '../../../dashboard/presentation/mood_presentation.dart';
import '../../domain/journal_feed.dart';
import '../providers/journal_provider.dart';
import '../widgets/journal_sheets.dart';

Future<void> pushJournalPage(BuildContext context, Widget page) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MediaQuery.disableAnimationsOf(context)
          ? PageRouteBuilder<void>(
              transitionDuration: AppMotion.modalFade,
              reverseTransitionDuration: AppMotion.modalFade,
              pageBuilder: (_, _, _) => page,
              transitionsBuilder: (_, animation, _, child) =>
                  FadeTransition(opacity: animation, child: child),
            )
          : CupertinoPageRoute<void>(builder: (_) => page),
    );

Future<void> openJournalEntry(BuildContext context, JournalEntry entry) =>
    pushJournalPage(context, JournalEntryPage(entry: entry));

class JournalEntryPage extends StatelessWidget {
  final JournalEntry entry;
  const JournalEntryPage({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<JournalProvider>();
    final shown =
        provider.entries.where((e) => e.id == entry.id).firstOrNull ?? entry;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final mood = parseJournalMood(shown.mood);
    final created = shown.createdAt.toLocal();
    final paragraphs = (shown.content ?? '')
        .trim()
        .split(RegExp(r'\n\s*\n'))
        .where((p) => p.trim().isNotEmpty);
    final safe = MediaQuery.paddingOf(context);
    final fullDate = context.l10n.dayMonth(created);
    final titleSpace =
        MediaQuery.sizeOf(context).width -
        safe.horizontal -
        2 * (AppDimensions.controlSize + AppDimensions.spacing12);
    final compactDate = !fitsOnOneLine(
      context,
      fullDate,
      AppTextStyles.navTitle(),
      titleSpace,
    );
    return Scaffold(
      backgroundColor: AppColors.sectionBody(dark),
      body: Stack(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppDimensions.maxContentWidth,
              ),
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  AppDimensions.pageHorizontalPadding,
                  safe.top +
                      JournalBar.heightOf(context) +
                      AppDimensions.spacing12,
                  AppDimensions.pageHorizontalPadding,
                  safe.bottom + AppDimensions.spacing48,
                ),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      constraints: const BoxConstraints(
                        minHeight: AppDimensions.journalPill,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppDimensions.spacing8,
                      ),
                      decoration: BoxDecoration(
                        color: dark ? AppColors.cardDark : AppColors.cardLight,
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radius12,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: AppDimensions.spacing4,
                        children: [
                          if (mood != null) JournalMoodDot(mood),
                          Flexible(
                            child: Text(
                              [
                                ?mood?.localizedLabel(context),
                                AppDates.format(created, 'HH:mm'),
                              ].join(' · '),
                              style: AppTextStyles.pillLabel(
                                color: context.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppDimensions.spacing20),
                  Semantics(
                    header: true,
                    child: Text(
                      shown.title,
                      style: AppTextStyles.titleLarge(
                        color: context.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppDimensions.spacing20),
                  SelectionArea(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppDimensions.spacing16,
                      children: [
                        for (final paragraph in paragraphs)
                          Text(
                            paragraph.trim(),
                            style: AppTextStyles.readingBody(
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
          JournalBar(
            title: compactDate ? AppDates.format(created, 'dd/MM') : fullDate,
            dateLabel: context.l10n.fullDate(created),
            leading: GlassBarButton(
              icon: Symbols.chevron_left_rounded,
              tooltip: context.l10n.backJournal,
              onPressed: () => Navigator.of(context).pop(),
            ),
            trailing: GlassBarButton(
              icon: Symbols.more_horiz_rounded,
              tooltip: context.l10n.journalActions,
              onPressed: () => showJournalEntryActions(
                context,
                provider: provider,
                entry: shown,
                includePrivacy: true,
                onDeleted: () {
                  if (context.mounted) Navigator.of(context).pop();
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class JournalBar extends StatelessWidget {
  static double heightOf(BuildContext context) {
    final line = MediaQuery.textScalerOf(context).scale(16) * 1.5;
    return (line + AppDimensions.spacing16).clamp(
      AppDimensions.accueilBarHeight,
      double.infinity,
    );
  }

  final String? title;
  final String? dateLabel;
  final Widget? leading;
  final Widget? trailing;
  final Widget? child;
  const JournalBar({
    super.key,
    this.title,
    this.dateLabel,
    this.leading,
    this.trailing,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: ElyriiGlassSurface(
        role: GlassRole.navigation,
        borderRadius: BorderRadius.zero,
        border: const Border(),
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: heightOf(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.spacing12,
              ),
              child:
                  child ??
                  Row(
                    children: [
                      SizedBox(
                        width: AppDimensions.controlSize,
                        child: leading,
                      ),
                      Expanded(
                        child: Text(
                          title ?? '',
                          semanticsLabel: dateLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: AppTextStyles.navTitle(
                            color: context.textPrimary,
                          ),
                        ),
                      ),
                      trailing ??
                          const SizedBox(width: AppDimensions.controlSize),
                    ],
                  ),
            ),
          ),
        ),
      ),
    );
  }
}
