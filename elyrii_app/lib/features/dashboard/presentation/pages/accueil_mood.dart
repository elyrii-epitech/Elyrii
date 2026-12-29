part of 'dashboard_page.dart';

class _MoodPicker extends StatelessWidget {
  final String question;
  final MoodType? mood;
  final bool busy;
  final Future<bool> Function(MoodType) onSelect;
  const _MoodPicker({
    required this.question,
    required this.mood,
    required this.busy,
    required this.onSelect,
  });
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          question,
          style: AppTextStyles.titleMedium(color: context.textPrimary),
        ),
        const SizedBox(height: AppDimensions.spacing12),
        LayoutBuilder(
          builder: (context, constraints) {
            final large = MediaQuery.textScalerOf(context).scale(11) > 16.5;
            final items = [
              for (final value in MoodType.values)
                SizedBox(
                  width: large ? null : constraints.maxWidth / 5,
                  child: Semantics(
                    selected: mood == value,
                    child: AccessibleAction(
                      label: value.localizedLabel(context),
                      excludeChildSemantics: true,
                      onPressed: busy
                          ? null
                          : () {
                              ElyriiHaptics.selection();
                              onSelect(value);
                            },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedScale(
                            scale: mood == value
                                ? AppDimensions.accueilMoodFaceSelectedScale
                                : 1,
                            duration: _motion(context, AppMotion.moodFaceTap),
                            curve: AppMotion.accueilEase,
                            child: Container(
                              width: AppDimensions.accueilMoodFace,
                              height: AppDimensions.accueilMoodFace,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: value
                                    .colorFor(Theme.of(context).brightness)
                                    .withValues(alpha: mood == value ? 1 : .18),
                                boxShadow: mood == value
                                    ? [
                                        BoxShadow(
                                          color: value
                                              .colorFor(
                                                Theme.of(context).brightness,
                                              )
                                              .withValues(alpha: .3),
                                          spreadRadius: 3,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Icon(
                                value.icon,
                                size: 28,
                                color: mood == value
                                    ? const Color(0xFF1B1530)
                                    : value.colorFor(
                                        Theme.of(context).brightness,
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppDimensions.spacing8),
                          Text(
                            value.localizedLabel(context),
                            style: mood == value
                                ? AppTextStyles.moodLabelSelected(
                                    color: context.textPrimary,
                                  )
                                : AppTextStyles.moodLabel(
                                    color: context.textPrimary,
                                  ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ];
            return large
                ? Wrap(
                    alignment: WrapAlignment.center,
                    spacing: AppDimensions.spacing16,
                    runSpacing: AppDimensions.spacing12,
                    children: items,
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: items,
                  );
          },
        ),
      ],
    );
  }
}

class _AnswerCard extends StatelessWidget {
  final AccueilAnswer answer;
  final MoodType mood;
  final Future<void> Function(AccueilAction) onAction;
  const _AnswerCard({
    required this.answer,
    required this.mood,
    required this.onAction,
  });
  @override
  Widget build(BuildContext context) => _MotionSize(
    duration: AppMotion.answerSize,
    child: _Surface(
      soft: answer.isSoftPink,
      child: AnimatedSwitcher(
        duration: _motion(context, AppMotion.answerTextFade),
        switchInCurve: AppMotion.accueilEase,
        switchOutCurve: AppMotion.accueilEase,
        transitionBuilder: (child, animation) =>
            FadeTransition(opacity: animation, child: child),
        child: Column(
          key: ValueKey(mood),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ElyriiMark(size: 36),
                const SizedBox(width: AppDimensions.spacing12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        answer.title,
                        style: AppTextStyles.titleSmall(
                          color: context.textPrimary,
                        ),
                      ),
                      if (answer.body case final body?) ...[
                        const SizedBox(height: AppDimensions.spacing2),
                        Text(
                          body,
                          style: AppTextStyles.bodyMedium(
                            color: context.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (answer.actions.isNotEmpty) ...[
              const SizedBox(height: AppDimensions.spacing12),
              Wrap(
                spacing: AppDimensions.spacing8,
                runSpacing: AppDimensions.spacing8,
                children: [
                  for (final action in answer.actions)
                    _SmallButton(
                      onSoft: answer.isSoftPink,
                      label: switch (action.label) {
                        AnswerLabel.talkElyrii => context.l10n.talkElyrii,
                        AnswerLabel.breatheOne => context.l10n.breatheShort(1),
                        AnswerLabel.writeLines => context.l10n.writeLines,
                        AnswerLabel.talk => context.l10n.talk,
                        AnswerLabel.breatheTwo => context.l10n.breatheShort(2),
                        AnswerLabel.recordMoment => context.l10n.recordMoment,
                        AnswerLabel.breathe => context.l10n.breathe,
                        AnswerLabel.contactSomeone =>
                          context.l10n.contactSomeone,
                        AnswerLabel.writeNote => context.l10n.writeNote,
                      },
                      icon: action.icon,
                      filled: action.filled,
                      onTap: () => onAction(action.action),
                    ),
                ],
              ),
            ],
            if (answer.showsHelp) ...[
              const SizedBox(height: AppDimensions.spacing12),
              AccessibleAction(
                label: context.l10n.helpLine,
                excludeChildSemantics: true,
                onPressed: () => onAction(const CallHelp()),
                child: Row(
                  children: [
                    Icon(
                      Symbols.call_rounded,
                      size: 18,
                      color: AppColors.helpInk(
                        Theme.of(context).brightness == Brightness.dark,
                      ),
                    ),
                    const SizedBox(width: AppDimensions.spacing8),
                    Expanded(
                      child: Text(
                        context.l10n.helpLine,
                        style: AppTextStyles.labelMedium(
                          color: AppColors.helpInk(
                            Theme.of(context).brightness == Brightness.dark,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
