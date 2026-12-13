part of 'dashboard_page.dart';

class _AccueilSections extends StatelessWidget {
  final DateTime now;
  final Future<void> Function(AccueilAction) onAction;
  const _AccueilSections({required this.now, required this.onAction});

  @override
  Widget build(BuildContext context) {
    final dashboard = context.watch<DashboardProvider>();
    final store = context.watch<AccueilActivities>();
    final activities = store.snapshot;
    final journal = context.watch<JournalProvider>();
    final mood = dashboard.selectedMood;
    final layout = layoutForMood(mood);
    final today = CivilDay.fromLocal(now);
    final thread = projectThread(
      entries: journal.entries,
      now: now,
      activities: activities,
    );
    final insight = deriveInsight(
      history: dashboard.history,
      coverage: dashboard.coverage,
      activities: activities,
    );
    final monday = today.addDays(1 - today.weekday);
    final social = activities.socialWeeks[monday];
    final parts = <Widget>[
      _MoodPicker(
        question: moodQuestion(now),
        mood: mood,
        busy: dashboard.isSavingMood,
        onSelect: dashboard.selectMood,
      ),
      if (mood != null)
        _Rise(
          key: const ValueKey('answer'),
          index: 1,
          child: _AnswerCard(
            answer: answerForMood(mood, now),
            mood: mood,
            onAction: onAction,
          ),
        ),
      if (dashboard.isSavingMood)
        Semantics(
          liveRegion: true,
          child: const Text('Enregistrement de ton humeur…'),
        ),
      if (dashboard.error != null)
        _InlineError(message: dashboard.error!, retry: dashboard.refresh),
      if (dashboard.cachedAt != null)
        Text(
          'Données hors ligne du ${DateFormat('d MMMM à HH:mm', 'fr_FR').format(dashboard.cachedAt!.toLocal())}.',
          style: AppTextStyles.bodySmall(color: context.textSecondary),
        ),
      if (activities.error != null)
        _InlineError(message: activities.error!, retry: store.reload),
      if (layout.showsRest)
        _Surface(
          child: Row(
            children: [
              _SectionIcon(
                icon: Symbols.bedtime_rounded,
                color: AppColors.violet(
                  Theme.of(context).brightness == Brightness.dark,
                ),
              ),
              const SizedBox(width: AppDimensions.spacing12),
              Expanded(
                child: Text(
                  restTitle,
                  style: AppTextStyles.titleSmall(color: context.textPrimary),
                ),
              ),
            ],
          ),
        ),
      if (layout.showsRituals)
        _Rise(
          key: const ValueKey('rituals'),
          index: 2,
          child: activities.isLoading
              ? const Center(child: CircularProgressIndicator())
              : _Rituals(today: today, store: store, onAction: onAction),
        ),
      if (thread != null)
        _Rise(
          key: const ValueKey('thread'),
          index: 3,
          child: _ThreadCard(
            thread: thread,
            store: store,
            onChat: () => onAction(const OpenChat()),
          ),
        ),
      if (layout.showsSocial &&
          !activities.isLoading &&
          activities.error == null)
        _Rise(
          key: const ValueKey('social'),
          index: 4,
          child: _Surface(
            soft: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SectionIcon(
                      icon: Symbols.favorite_rounded,
                      color: AppColors.pink(
                        Theme.of(context).brightness == Brightness.dark,
                      ),
                    ),
                    const SizedBox(width: AppDimensions.spacing12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            socialTitle,
                            style: AppTextStyles.titleSmall(
                              color: context.textPrimary,
                            ),
                          ),
                          const SizedBox(height: AppDimensions.spacing2),
                          Text(
                            socialIdeaAt(social?.ideaIndex ?? 0),
                            style: AppTextStyles.bodyMedium(
                              color: context.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppDimensions.spacing12),
                Wrap(
                  spacing: AppDimensions.spacing8,
                  runSpacing: AppDimensions.spacing8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _SmallButton(
                      onSoft: true,
                      label: social?.isDone(today) == true
                          ? 'Fait aujourd’hui'
                          : 'C’est fait',
                      onTap:
                          activities.isWriting || social?.isDone(today) == true
                          ? null
                          : () async {
                              if (await store.completeSocialStep(day: today)) {
                                ElyriiHaptics.success();
                              }
                            },
                    ),
                    _SmallButton(
                      label: 'Une autre idée',
                      plain: true,
                      onTap: activities.isWriting
                          ? null
                          : () => store.nextSocialIdea(day: today),
                    ),
                    Text(
                      socialCounter(social?.completedAt.length ?? 0),
                      style: AppTextStyles.bodySmall(
                        color: context.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      if (insight != null)
        _Rise(
          key: const ValueKey('insight'),
          index: 5,
          child: AccessibleAction(
            label: 'Humeur et journal, ouvrir le bilan',
            onPressed: () => onAction(const OpenReviews()),
            child: _Surface(
              child: Row(
                children: [
                  _SectionIcon(
                    icon: Symbols.lightbulb_rounded,
                    color: AppColors.yellow(
                      Theme.of(context).brightness == Brightness.dark,
                    ),
                  ),
                  const SizedBox(width: AppDimensions.spacing12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Humeur et journal',
                          style: AppTextStyles.titleSmall(
                            color: context.textPrimary,
                          ),
                        ),
                        Text(
                          insight.sentence,
                          style: AppTextStyles.bodySmall(
                            color: context.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Symbols.chevron_right_rounded,
                    color: context.textTertiary,
                  ),
                ],
              ),
            ),
          ),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          if (i > 0) const SizedBox(height: AppDimensions.accueilSectionGap),
          parts[i],
        ],
      ],
    );
  }
}

class _Surface extends StatelessWidget {
  final Widget child;
  final bool soft;
  const _Surface({required this.child, this.soft = false});
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: _motion(context, AppMotion.answerBackground),
    curve: AppMotion.accueilEase,
    padding: const EdgeInsets.all(AppDimensions.spacing16),
    decoration: _cardDecoration(
      context,
      soft ? AppDimensions.accueilSectionGap : AppDimensions.radius20,
      soft: soft,
    ),
    child: child,
  );
}

class _SectionIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  const _SectionIcon({required this.icon, required this.color});
  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: color.withValues(alpha: .18),
      shape: BoxShape.circle,
    ),
    child: Icon(icon, size: 22, color: color, fill: 1),
  );
}

class _SmallButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool filled;
  final bool plain;
  final bool onSoft;
  const _SmallButton({
    required this.label,
    this.icon,
    this.onTap,
    this.filled = false,
    this.plain = false,
    this.onSoft = false,
  });
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = filled
        ? AppColors.onTint(dark)
        : onSoft && dark && !plain
        ? context.textPrimary
        : AppColors.primaryText(dark);
    return AccessibleAction(
      label: label,
      excludeChildSemantics: true,
      onPressed: onTap,
      child: Align(
        widthFactor: 1,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.spacing12 + AppDimensions.spacing2,
            vertical: AppDimensions.spacing4,
          ),
          decoration: BoxDecoration(
            color: plain
                ? Colors.transparent
                : filled
                ? AppColors.primaryText(dark)
                : AppColors.tintSoft(dark),
            borderRadius: BorderRadius.circular(AppDimensions.radius18),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: color),
                const SizedBox(width: AppDimensions.spacing4),
              ],
              Flexible(
                child: Text(
                  label,
                  style: AppTextStyles.buttonSmall(
                    color: onTap == null ? context.textTertiary : color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  final String message;
  final VoidCallback? retry;
  const _InlineError({required this.message, this.retry});
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Column(
      children: [
        Text(
          message,
          style: AppTextStyles.bodySmall(
            color: Theme.of(context).colorScheme.error,
          ),
        ),
        if (retry != null)
          TextButton(onPressed: retry, child: const Text('Actualiser')),
      ],
    ),
  );
}
