import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../../app/router/app_shell.dart';
import '../../../../core/localization/localization.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/section_sky_header.dart';
import '../../../../core/widgets/section_status.dart';
import '../../../../routes/app_routes.dart';
import '../../domain/journey.dart';
import '../providers/journey_provider.dart';
import '../widgets/journey_sheets.dart';
import '../widgets/journey_widgets.dart';

class ParcoursPage extends StatefulWidget {
  const ParcoursPage({super.key});

  @override
  State<ParcoursPage> createState() => _ParcoursPageState();
}

class _ParcoursPageState extends State<ParcoursPage> {
  JourneyTopic? _topic;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(context.read<JourneyProvider>().load());
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _pauseOrResume(
    JourneyProvider provider, {
    required bool resume,
  }) async {
    if (!provider.canWrite) return;
    final result = await (resume ? provider.resume() : provider.pause());
    if (!mounted || result != JourneyCommandResult.changed) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          resume
              ? 'Programme repris à la même étape.'
              : 'Programme en pause. Ta position est conservée.',
        ),
      ),
      snackBarAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<JourneyProvider>();
    final dark = Theme.of(context).brightness == Brightness.dark;
    const bodyTop =
        AppDimensions.sectionSkyHeight - AppDimensions.sectionBodyOverlap;
    return Scaffold(
      backgroundColor: AppColors.sectionBody(dark),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppDimensions.maxContentWidth,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => Stack(
              children: [
                SingleChildScrollView(
                  controller: _scroll,
                  child: Stack(
                    children: [
                      const SectionSkyHeader(
                        title: 'Coach',
                        scene: Landscape.trail,
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: bodyTop),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: math.max(
                              0,
                              constraints.maxHeight - bodyTop,
                            ),
                          ),
                          child: SectionSkyBody(
                            bottomPadding: AppShell.bottomClearanceOf(context),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: AppDimensions.spacing16,
                              children: [
                                if (!provider.hasLoadedData)
                                  if (provider.isLoading)
                                    SectionStatus.loading(
                                      context.l10n.loadingPrograms,
                                    )
                                  else
                                    SectionStatus.retry(
                                      provider.error ?? 'Tes programmes ne sont pas disponibles pour le moment.',
                                      onRetry: () => provider.load(force: true),
                                    )
                                else ...[
                                  if (provider.isLoading ||
                                      provider.isWriting ||
                                      provider.error != null)
                                    JourneyFeedback(
                                      error: provider.error,
                                      loading: provider.isLoading,
                                      writing: provider.isWriting,
                                      onRetry: () => provider.load(force: true),
                                    ),
                                  if (provider.current case final current?)
                                    _currentBoard(context, provider, current)
                                  else
                                    _catalog(context, provider),
                                ],
                                _secondary(context, provider),
                                JourneyNote(provider.persistenceNote),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SectionSkyBar(scroll: _scroll, title: 'Coach'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _catalog(BuildContext context, JourneyProvider provider) {
    final paths = provider.catalog
        .where((path) => _topic == null || path.topic == _topic)
        .toList();
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppDimensions.spacing16,
      children: [
        Text(
          'Choisis un programme',
          style: AppTextStyles.titleMedium(color: context.textPrimary),
        ),
        Wrap(
          spacing: AppDimensions.spacing8,
          runSpacing: AppDimensions.spacing4,
          children: [
            for (final topic in <JourneyTopic?>[null, ...JourneyTopic.values])
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppDimensions.controlSize,
                ),
                child: ChoiceChip(
                  label: Text(
                    switch (topic) {
                      null => context.l10n.allTopics,
                      JourneyTopic.connection => context.l10n.connection,
                      JourneyTopic.calm => context.l10n.calm,
                      JourneyTopic.sleep => context.l10n.sleep,
                    },
                    semanticsLabel: switch (topic) {
                      null => context.l10n.allTopics,
                      JourneyTopic.connection => context.l10n.connectionTopic,
                      JourneyTopic.calm => context.l10n.calmTopic,
                      JourneyTopic.sleep => context.l10n.sleepTopic,
                    },
                  ),
                  showCheckmark: false,
                  shape: const StadiumBorder(),
                  side: BorderSide.none,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimensions.spacing6,
                    vertical: AppDimensions.spacing8,
                  ),
                  backgroundColor: dark ? AppColors.surfaceDark : Colors.white,
                  selected: _topic == topic,
                  onSelected: (_) => setState(() => _topic = topic),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  labelStyle: AppTextStyles.labelMedium(
                    color: _topic == topic
                        ? AppColors.onTint(dark)
                        : context.textSecondary,
                  ),
                  selectedColor: AppColors.primaryText(dark),
                ),
              ),
          ],
        ),
        if (provider.catalog.isEmpty)
          JourneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppDimensions.spacing8,
              children: [
                const JourneyNote('Aucun programme disponible pour le moment.'),
                JourneyButton(
                  label: context.l10n.refreshCatalogue,
                  primary: false,
                  onPressed: provider.isLoading || provider.isWriting
                      ? null
                      : () => provider.load(force: true),
                ),
              ],
            ),
          )
        else if (paths.isEmpty)
          JourneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppDimensions.spacing8,
              children: [
                const JourneyNote(
                  'Aucun programme ne correspond à ce besoin pour le moment.',
                ),
                JourneyButton(
                  label: context.l10n.clearFilter,
                  primary: false,
                  onPressed: () => setState(() => _topic = null),
                ),
              ],
            ),
          )
        else
          for (final path in paths)
            JourneyPathTile(
              path: path,
              onTap: provider.isWriting
                  ? null
                  : () async {
                      final chosen = await showJourneyDetail(
                        context,
                        provider,
                        path,
                      );
                      final current = provider.current;
                      if (!context.mounted ||
                          chosen != true ||
                          current == null ||
                          current.path.pathId != path.pathId ||
                          current.completedStepCount != 0 ||
                          linkedPractice(current.currentStep) == null) {
                        return;
                      }
                      await startJourneyPractice(context, provider, current);
                    },
            ),
      ],
    );
  }

  Widget _currentBoard(
    BuildContext context,
    JourneyProvider provider,
    JourneyEnrollment current,
  ) {
    final paused = current.status == JourneyStatus.paused;
    final completed = current.status == JourneyStatus.completed;
    final writable = provider.canWrite;
    final step = current.currentStep;
    final linked = linkedPractice(step) != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppDimensions.spacing16,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    current.path.title,
                    style: AppTextStyles.titleLarge(color: context.textPrimary),
                  ),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      completed
                          ? context.l10n.programComplete
                          : paused
                          ? context.l10n.programPaused
                          : context.l10n.programProgress(
                              current.currentStepNumber,
                              current.path.steps.length,
                            ),
                      style: AppTextStyles.bodyMedium(
                        color: context.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: context.l10n.programOptions,
              icon: CircleAvatar(
                radius: AppDimensions.spacing16,
                backgroundColor: AppColors.primaryText(
                  Theme.of(context).brightness == Brightness.dark,
                ).withValues(alpha: .09),
                child: Icon(
                  Icons.more_horiz_rounded,
                  color: context.textPrimary,
                ),
              ),
              enabled: !provider.isWriting,
              onSelected: (choice) {
                if (choice == 'pause') {
                  _pauseOrResume(provider, resume: false);
                } else {
                  showJourneyPicker(context, provider);
                }
              },
              itemBuilder: (_) => [
                if (!paused && !completed)
                  PopupMenuItem(
                    value: 'pause',
                    enabled: writable,
                    child: Text(context.l10n.pause),
                  ),
                PopupMenuItem(
                  value: 'change',
                  child: Text(context.l10n.changeProgram),
                ),
              ],
            ),
          ],
        ),
        JourneyCard(
          accented: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppDimensions.spacing12,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: JourneyTopicMark(topic: current.path.topic),
              ),
              if (completed) ...[
                const JourneyNote(
                  'Programme terminé. Tu peux revoir les étapes ou en choisir un autre.',
                ),
                JourneyButton(
                  label: context.l10n.viewChallenges,
                  onPressed: () => context.go(AppRoutes.challenges),
                ),
              ] else if (paused) ...[
                const JourneyNote(
                  'Ta progression est conservée. Reprends quand tu veux.',
                ),
                if (step != null)
                  Text(
                    step.title,
                    style: AppTextStyles.titleSmall(color: context.textPrimary),
                  ),
                JourneyButton(
                  label: context.l10n.resume,
                  onPressed: writable
                      ? () => _pauseOrResume(provider, resume: true)
                      : null,
                ),
              ] else if (step != null) ...[
                Text(
                  step.title,
                  style: AppTextStyles.titleMedium(color: context.textPrimary),
                ),
                Text(
                  step.stepId == 'calm-natural-breath'
                      ? 'Installe-toi confortablement. Laisse ton souffle suivre son rythme.'
                      : step.instructions,
                  style: AppTextStyles.bodyMedium(color: context.textPrimary),
                ),
                if (step.action is JourneyJournalAction)
                  JourneyButton(
                    label: context.l10n.openJournal,
                    icon: Icons.edit_outlined,
                    onPressed: provider.isWriting
                        ? null
                        : () => openJourneyJournal(context, current),
                  ),
                if (linked)
                  JourneyButton(
                    label: context.l10n.startMinutes(step.durationMinutes),
                    icon: Icons.play_arrow_rounded,
                    onPressed: writable
                        ? () => startJourneyPractice(context, provider, current)
                        : null,
                  )
                else if (step.action is JourneyMeditationAction)
                  JourneyButton(
                    label: context.l10n.continueAction,
                    onPressed: provider.isWriting
                        ? null
                        : () => showJourneyStep(context, provider),
                  )
                else
                  JourneyButton(
                    label: context.l10n.completeStep,
                    primary: step.action is! JourneyJournalAction,
                    onPressed: writable
                        ? () => provider.completeStep(step.stepId)
                        : null,
                  ),
                if (linked)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: AppDimensions.spacing4,
                    children: [
                      Icon(
                        Icons.check_rounded,
                        color: context.textSecondary,
                        size: AppDimensions.iconSm,
                      ),
                      const Flexible(
                        child: JourneyNote('Étape validée en fin de séance'),
                      ),
                    ],
                  ),
              ],
            ],
          ),
        ),
        Material(
          color: Colors.transparent,
          child: ListTile(
            iconColor: AppColors.primaryText(
              Theme.of(context).brightness == Brightness.dark,
            ),
            textColor: AppColors.primaryText(
              Theme.of(context).brightness == Brightness.dark,
            ),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.format_list_bulleted_rounded),
            title: const Text('Voir les étapes'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => showJourneySteps(context, provider),
          ),
        ),
        _link(
          label: context.l10n.talkElyrii,
          onPressed: () => context.go(AppRoutes.chatbot),
        ),
      ],
    );
  }

  Widget _link({required String label, required VoidCallback? onPressed}) =>
      TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: const Size(
            AppDimensions.controlSize,
            AppDimensions.controlSize,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.spacing12,
            vertical: AppDimensions.spacing8,
          ),
          textStyle: AppTextStyles.buttonSmall(),
        ),
        child: Text(label),
      );

  Widget _secondary(BuildContext context, JourneyProvider provider) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppDimensions.spacing8,
      children: [
        const Divider(),
        JourneyButton(
          label: context.l10n.myChallenges,
          primary: false,
          onPressed: () => showJourneyChallenges(context),
        ),
        if (provider.current == null)
          JourneyButton(
            label: context.l10n.talkOptional,
            primary: false,
            onPressed: () => context.go(AppRoutes.chatbot),
          ),
        TextButton.icon(
          onPressed: () => showJourneyHelp(context),
          style: TextButton.styleFrom(
            minimumSize: const Size.fromHeight(AppDimensions.controlSize),
            padding: const EdgeInsets.all(AppDimensions.spacing12),
            backgroundColor: AppColors.pink(dark).withValues(alpha: .10),
            foregroundColor: context.textPrimary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppDimensions.radius16),
            ),
          ),
          icon: const Icon(Symbols.support_agent_rounded),
          label: Text(context.l10n.helpNow),
        ),
      ],
    );
  }
}
