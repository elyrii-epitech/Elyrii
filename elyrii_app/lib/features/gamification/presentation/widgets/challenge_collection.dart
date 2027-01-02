import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/design_system/haptics/elyrii_haptics.dart';
import '../../../../core/localization/localization.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_sheet_route.dart';
import '../../../../core/widgets/section_status.dart';
import '../../data/models/gamification_models.dart';
import '../../domain/challenge_rewards.dart';
import '../providers/gamification_provider.dart';

class ChallengeCollection extends StatefulWidget {
  final GamificationProvider provider;
  final ValueChanged<String>? onCompleting;
  final Future<void> Function(UserChallenge challenge, {required bool saved})?
  onCompleted;

  const ChallengeCollection({
    super.key,
    required this.provider,
    this.onCompleting,
    this.onCompleted,
  });

  @override
  State<ChallengeCollection> createState() => _ChallengeCollectionState();
}

class _ChallengeCollectionState extends State<ChallengeCollection> {
  bool _busy = false;
  String Function(AppLocalizations)? _feedback;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.provider.loadAll());
    });
  }

  Future<void> _perform(
    Future<bool> Function() command,
    String Function(AppLocalizations)? success,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _feedback = null;
    });
    final provider = widget.provider;
    final session = provider.sessionRevision;
    try {
      final saved = await command();
      if (!mounted ||
          !identical(provider, widget.provider) ||
          session != provider.sessionRevision) {
        return;
      }
      _feedback = saved
          ? success
          : provider.error == null
          ? (strings) => strings.changeFailed
          : null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _completeChallenge(UserChallenge challenge) async {
    if (_busy) return;
    final provider = widget.provider;
    final session = provider.sessionRevision;
    bool isCurrent() =>
        mounted &&
        identical(provider, widget.provider) &&
        session == provider.sessionRevision;
    final before = provider.completedChallenges.length;
    setState(() {
      _busy = true;
      _feedback = null;
    });
    widget.onCompleting?.call(challenge.id);
    var saved = false;
    var notifiedCompleted = false;
    try {
      saved = await provider.completeChallenge(challenge.id);
      if (!isCurrent()) {
        notifiedCompleted = true;
        await widget.onCompleted?.call(challenge, saved: false);
        return;
      }
      if (!saved) {
        notifiedCompleted = true;
        await widget.onCompleted?.call(challenge, saved: false);
        if (!isCurrent()) return;
        setState(() {
          _feedback = provider.error == null
              ? (strings) => strings.changeFailed
              : null;
        });
        return;
      }
      provider.dismissCelebration();
      notifiedCompleted = true;
      await widget.onCompleted?.call(challenge, saved: true);
    } finally {
      if (!notifiedCompleted) {
        await widget.onCompleted?.call(challenge, saved: false);
      }
      if (mounted) {
        setState(() => _busy = false);
      }
    }
    if (!mounted || !isCurrent()) return;
    final rewards = ChallengeRewards.between(
      before,
      provider.completedChallenges.length,
    );
    ElyriiHaptics.success();
    final message =
        'Bravo ! « ${challenge.displayTitle} » est terminé. Une nouvelle fleur pousse dans ton jardin.';
    await Navigator.of(context, rootNavigator: true).push<void>(
      AppSheetRoute<void>(
        reduced: MediaQuery.disableAnimationsOf(context),
        builder: (sheetContext) {
          final sheetDark =
              Theme.of(sheetContext).brightness == Brightness.dark;
          return AppSheetPanel(
            title: sheetContext.l10n.challengeComplete,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppDimensions.spacing16,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppDimensions.spacing12,
                  children: [
                    Icon(
                      Symbols.eco_rounded,
                      size: AppDimensions.iconMd,
                      color: AppColors.green(sheetDark),
                    ),
                    Expanded(
                      child: Text(
                        message,
                        style: AppTextStyles.bodyLarge(
                          color: sheetContext.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (rewards.hasUnlocks)
                  Container(
                    padding: const EdgeInsets.all(AppDimensions.spacing12),
                    decoration: BoxDecoration(
                      color: AppColors.gardenGroup(sheetDark),
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radius16,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppDimensions.spacing8,
                      children: [
                        Text(
                          'Tu as débloqué',
                          style: AppTextStyles.titleSmall(
                            color: sheetContext.textPrimary,
                          ),
                        ),
                        for (final label in rewards.unlockedLabels)
                          Text(
                            label,
                            style: AppTextStyles.bodyMedium(
                              color: sheetContext.textPrimary,
                            ),
                          ),
                      ],
                    ),
                  )
                else if (rewards.nextHint != null)
                  Text(
                    rewards.nextHint!,
                    style: AppTextStyles.bodySmall(
                      color: sheetContext.textSecondary,
                    ),
                  ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primaryText(sheetDark),
                    foregroundColor: AppColors.onTint(sheetDark),
                    minimumSize: const Size(0, AppDimensions.buttonHeight),
                  ),
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: const Text('Super'),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (isCurrent()) provider.dismissCelebration();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.provider,
    builder: (context, child) {
      final provider = widget.provider;
      final dark = Theme.of(context).brightness == Brightness.dark;
      final commandsDisabled =
          _busy || provider.isLoading || provider.error != null;
      return Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppDimensions.spacing16,
          children: [
            Text(
              'Défis à réaliser',
              style: AppTextStyles.titleLarge(color: context.textPrimary),
            ),
            if (_feedback != null && provider.error == null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _feedback!(context.l10n),
                  style: AppTextStyles.bodySmall(color: context.textPrimary),
                ),
              ),
            if (provider.isLoading)
              SectionStatus.loading(context.l10n.loadingChallenges)
            else if (provider.error case final error?)
              SectionStatus.retry(
                error,
                onRetry: () => provider.loadAll(force: true),
              ),
            if (provider.hasLoadedData) ...[
              if (provider.activeChallenges.isNotEmpty)
                Text(
                  'En cours',
                  style: AppTextStyles.titleMedium(color: context.textPrimary),
                ),
              if (provider.activeChallenges.isEmpty)
                Text(
                  provider.proposals.isEmpty &&
                          provider.availableChallenges.isEmpty
                      ? 'Aucun défi à réaliser pour le moment.'
                      : 'Aucun défi en cours. Choisis un défi pour commencer.',
                  style: AppTextStyles.bodySmall(color: context.textSecondary),
                ),
              for (final challenge in provider.activeChallenges)
                _ChallengeIdea(
                  title: challenge.displayTitle,
                  description: challenge.displayDescription,
                  progress: challenge,
                  badge: challenge.isReadyToComplete ? 'Prêt à valider' : null,
                  action: challenge.isReadyToComplete
                      ? FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.green(dark),
                            foregroundColor: AppColors.onTint(true),
                            minimumSize: const Size(
                              0,
                              AppDimensions.buttonHeight,
                            ),
                          ),
                          onPressed: commandsDisabled
                              ? null
                              : () => _completeChallenge(challenge),
                          icon: const Icon(Symbols.check_circle_rounded),
                          label: Text(context.l10n.validateChallenge),
                        )
                      : null,
                ),
              if (provider.proposals.isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  initiallyExpanded: provider.proposals.length <= 3,
                  title: Text(
                    'Défis suggérés par Elyrii (${provider.proposals.length})',
                    style: AppTextStyles.titleMedium(
                      color: context.textPrimary,
                    ),
                  ),
                  children: [
                    for (final proposal in provider.proposals)
                      _ChallengeIdea(
                        title: proposal.displayTitle,
                        description: proposal.displayDescription,
                        action: Wrap(
                          alignment: WrapAlignment.end,
                          spacing: AppDimensions.spacing8,
                          children: [
                            TextButton(
                              onPressed: commandsDisabled
                                  ? null
                                  : () => _perform(
                                      () =>
                                          provider.rejectChallenge(proposal.id),
                                      (strings) => strings.proposalRemoved,
                                    ),
                              child: const Text('Refuser'),
                            ),
                            FilledButton.tonal(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.primaryText(dark),
                                foregroundColor: AppColors.onTint(dark),
                              ),
                              onPressed: commandsDisabled
                                  ? null
                                  : () => _perform(
                                      () =>
                                          provider.acceptChallenge(proposal.id),
                                      (strings) => strings.challengeAdded,
                                    ),
                              child: const Text('Accepter'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              if (provider.availableChallenges.isNotEmpty)
                Theme(
                  data: Theme.of(context)
                      .copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: EdgeInsets.zero,
                    initiallyExpanded: false,
                    title: Text(
                      'Idées de défis (${provider.availableChallenges.length})',
                      style: AppTextStyles.titleMedium(
                        color: context.textPrimary,
                      ),
                    ),
                    children: [
                      for (final challenge in provider.availableChallenges)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: AppDimensions.spacing8,
                          ),
                          child: _ChallengeIdea(
                            title: challenge.title,
                            description: challenge.description ?? '',
                            action: TextButton.icon(
                              onPressed: commandsDisabled
                                  ? null
                                  : () => _perform(
                                      () =>
                                          provider.startChallenge(challenge.id),
                                      (strings) => strings.challengeAdded,
                                    ),
                              icon: const Icon(Symbols.add_rounded),
                              label: Text(context.l10n.begin),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      );
    },
  );
}

class _ChallengeIdea extends StatelessWidget {
  final String title;
  final String description;
  final UserChallenge? progress;
  final String? badge;
  final Widget? action;
  const _ChallengeIdea({
    required this.title,
    required this.description,
    this.progress,
    this.badge,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final challenge = progress;
    return Material(
      color: AppColors.gardenGroup(dark),
      borderRadius: BorderRadius.circular(AppDimensions.radius16),
      child: Padding(
        padding: const EdgeInsets.all(AppDimensions.spacing12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppDimensions.spacing8,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: AppDimensions.spacing2),
                  child: Icon(
                    Symbols.eco_rounded,
                    size: AppDimensions.iconSm,
                    color: AppColors.green(dark),
                  ),
                ),
                const SizedBox(width: AppDimensions.spacing8),
                Expanded(
                  child: Wrap(
                    spacing: AppDimensions.spacing8,
                    runSpacing: AppDimensions.spacing4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        title,
                        style: AppTextStyles.titleSmall(
                          color: context.textPrimary,
                        ),
                      ),
                      if (badge != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppDimensions.spacing8,
                            vertical: AppDimensions.spacing2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.green(dark),
                            borderRadius: BorderRadius.circular(
                              AppDimensions.radiusPill,
                            ),
                          ),
                          child: Text(
                            badge!,
                            style: AppTextStyles.labelSmall(
                              color: AppColors.onTint(true),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (description.isNotEmpty)
              Text(
                description,
                style: AppTextStyles.bodySmall(color: context.textSecondary),
              ),
            if (challenge != null && challenge.progress != null) ...[
              Text(
                challenge.progressText,
                style: AppTextStyles.bodySmall(color: context.textSecondary),
              ),
              LinearProgressIndicator(
                value: challenge.progressFraction,
                color: AppColors.green(dark),
                backgroundColor: AppColors.track(dark),
              ),
            ],
            if (action != null)
              Align(alignment: Alignment.centerRight, child: action),
          ],
        ),
      ),
    );
  }
}
