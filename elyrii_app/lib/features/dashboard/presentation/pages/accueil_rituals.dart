part of 'dashboard_page.dart';

class _Rituals extends StatelessWidget {
  final CivilDay today;
  final AccueilActivities store;
  final Future<void> Function(AccueilAction) onAction;
  const _Rituals({
    required this.today,
    required this.store,
    required this.onAction,
  });
  @override
  Widget build(BuildContext context) {
    final snapshot = store.snapshot;
    final done =
        snapshot.rituals[today]?.completedAt ??
        const <AccueilRitual, DateTime>{};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: AppDimensions.spacing16),
        Row(
          children: [
            Expanded(
              child: Text(
                ritualsTitle,
                style: AppTextStyles.titleMedium(color: context.textPrimary),
              ),
            ),
            Text(
              ritualCounter(
                accueilRituals
                    .where((info) => done.containsKey(info.ritual))
                    .length,
              ),
              style: AppTextStyles.bodySmall(color: context.textTertiary),
            ),
          ],
        ),
        const SizedBox(height: AppDimensions.spacing8),
        for (final (index, ritual) in accueilRituals.indexed) ...[
          if (index > 0) const Divider(height: 1),
          _RitualRow(
            onAction: onAction,
            ritual: ritual,
            doneAt: done[ritual.ritual],
            onChanged: snapshot.isWriting || snapshot.error != null
                ? null
                : () async {
                    final saved = await store.setRitualDone(
                      day: today,
                      ritual: ritual.ritual,
                      done: !done.containsKey(ritual.ritual),
                    );
                    if (saved) ElyriiHaptics.success();
                  },
          ),
        ],
      ],
    );
  }
}

class _RitualRow extends StatelessWidget {
  final Future<void> Function(AccueilAction) onAction;
  const _RitualRow({
    required this.onAction,
    required this.ritual,
    required this.doneAt,
    required this.onChanged,
  });
  final AccueilRitualInfo ritual;
  final DateTime? doneAt;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (label, duration) = switch (ritual.ritual) {
      AccueilRitual.breathe => (context.l10n.breathe, '2 min'),
      AccueilRitual.gratitude => (context.l10n.recordMoment, '3 min'),
      AccueilRitual.walk => (context.l10n.walk, '10 min'),
      _ => (ritual.title, ritual.pendingDetail),
    };
    final detail = Text(
      doneAt == null ? duration : ritualDetail(ritual, doneAt),
      style: AppTextStyles.bodySmall(color: context.textSecondary),
    );
    final title = Text(
      label,
      style: AppTextStyles.titleSmall(color: context.textPrimary),
    );
    final compact =
        MediaQuery.textScalerOf(context).scale(14) > 17 ||
        MediaQuery.sizeOf(context).width < 370;
    final action = switch (ritual.ritual) {
      AccueilRitual.breathe => const Breathe(breathingRitualDuration),
      AccueilRitual.gratitude => const WriteJournal(gratitudePrompt),
      _ => null,
    };
    final name = switch (ritual.ritual) {
      AccueilRitual.breathe => context.l10n.breatheTwo,
      AccueilRitual.gratitude => context.l10n.recordMoment,
      AccueilRitual.walk => context.l10n.walkTen,
      _ => ritual.title,
    };
    final toggleLabel = doneAt != null
        ? context.l10n.uncheckRitual(name)
        : context.l10n.checkRitual(name);
    final row = AccessibleAction(
      label: action == null
          ? toggleLabel
          : doneAt == null
          ? context.l10n.startRitual(name)
          : context.l10n.repeatRitual(name),
      onPressed: action == null ? onChanged : () => onAction(action),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 55),
        child: Row(
          spacing: AppDimensions.spacing12,
          children: [
            _SectionIcon(icon: ritual.icon, color: ritual.color(dark)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppDimensions.spacing8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title, detail],
                ),
              ),
            ),
            if (action != null && doneAt != null)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.primaryText(dark).withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(AppDimensions.spacing24),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppDimensions.spacing8),
                  child: Row(
                    spacing: AppDimensions.spacing4,
                    children: [
                      Icon(
                        Icons.replay_rounded,
                        size: AppDimensions.iconSm,
                        color: AppColors.primaryText(dark),
                      ),
                      if (!compact)
                        Text(
                          'Refaire',
                          style: AppTextStyles.buttonSmall(
                            color: AppColors.primaryText(dark),
                          ),
                        ),
                    ],
                  ),
                ),
              )
            else if (action != null)
              Icon(
                Icons.chevron_right_rounded,
                color: AppColors.primaryText(dark),
              ),
            if (action == null)
              SizedBox(
                width: AppDimensions.spacing48,
                child: Center(child: _RitualCheck(done: doneAt != null)),
              ),
          ],
        ),
      ),
    );
    if (action == null) return row;
    return Row(
      children: [
        Expanded(child: row),
        const SizedBox(width: AppDimensions.spacing12),
        AccessibleAction(
          label: toggleLabel,
          onPressed: onChanged,
          child: SizedBox.square(
            dimension: AppDimensions.spacing48,
            child: Center(child: _RitualCheck(done: doneAt != null)),
          ),
        ),
      ],
    );
  }
}

class _RitualCheck extends StatelessWidget {
  final bool done;
  const _RitualCheck({required this.done});
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? AppColors.primaryText(dark) : Colors.transparent,
        border: Border.all(
          color: done ? AppColors.primaryText(dark) : context.textTertiary,
          width: 1.5,
        ),
      ),
      child: AnimatedSwitcher(
        duration: _motion(context, AppMotion.ritualCheck),
        switchInCurve: AppMotion.accueilPop,
        transitionBuilder: (child, animation) => ScaleTransition(
          scale: Tween(begin: .6, end: 1.0).animate(animation),
          child: child,
        ),
        child: done
            ? Icon(
                Symbols.check_rounded,
                key: const ValueKey(true),
                size: 15,
                color: AppColors.onTint(dark),
              )
            : const SizedBox.shrink(key: ValueKey(false)),
      ),
    );
  }
}
