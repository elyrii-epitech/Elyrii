import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/config/mascot_3d_config.dart';
import '../../../../core/config/mascot_animations.dart';
import '../../../../core/localization/localization.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/glass_bar_button.dart';
import '../../../../core/widgets/text_fit.dart';
import '../../../../core/widgets/mascot_with_accessories.dart';
import '../../domain/models/breath_phase.dart';
import '../controllers/meditation_controller.dart';
import '../meditation_practices.dart';

class MeditationSessionView extends StatelessWidget {
  final MeditationController controller;
  final VoidCallback onExit;
  final VoidCallback onFinish;
  const MeditationSessionView({
    super.key,
    required this.controller,
    required this.onExit,
    required this.onFinish,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final exercise = controller.selectedExercise!;
    final title =
        MeditationPractice.forId(exercise.id)?.localizedTitle(context) ??
        exercise.title;
    final titleStyle = AppTextStyles.titleSmall(color: context.textPrimary);
    // Keep pause, sound and exit pinned. Let the title scroll with the
    // exercise if it would otherwise be cropped by those controls.
    final media = MediaQuery.of(context);
    final barWidth =
        media.size.width.clamp(0.0, AppDimensions.maxContentWidth) -
        media.padding.horizontal;
    const reserved =
        2 * AppDimensions.pageHorizontalPadding +
        3 * AppDimensions.controlSize +
        2 * AppDimensions.spacing12 +
        AppDimensions.spacing8;
    final inlineTitle = fitsOnOneLine(
      context,
      title,
      titleStyle,
      barWidth - reserved,
      maxHeight: AppDimensions.accueilBarHeight,
    );
    final heading = Semantics(
      header: true,
      child: Text(title, style: titleStyle, textAlign: TextAlign.center),
    );
    // On constrained screens, prioritize the breathing cue and timer.
    // Scale only the illustration. The user can scroll to the full title.
    final bodyHeight =
        media.size.height -
        media.padding.vertical -
        AppDimensions.accueilBarHeight;
    final cueFirst = bodyHeight < 360 || media.textScaler.scale(28) > 56;
    final compact =
        cueFirst || bodyHeight < 540 || media.textScaler.scale(28) > 42;
    final circle = MeditationBreathingCircle(controller: controller);
    final illustration = compact
        ? SizedBox.square(
            dimension: (bodyHeight * .28).clamp(
              96.0,
              AppDimensions.meditationCircle,
            ),
            child: FittedBox(fit: BoxFit.scaleDown, child: circle),
          )
        : circle;
    final guidance = controller.isGuidedPractice
        ? controller.currentGuidanceStep.localized(context.l10n)
        : null;
    final type = controller.selectedBreathingType;
    final free = type == null || controller.isBreathingRecovery;
    final paused = controller.isPaused || controller.isFinished;
    final phase = controller.isFinished
        ? context.l10n.finished
        : paused
        ? context.l10n.paused
        : free
        ? context.l10n.observe
        : meditationPhaseLabel(
            context,
            type.phases,
            controller.currentPhaseIndex,
          );
    final count = free
        ? context.l10n.breath
        : '${controller.phaseSecondsRemaining} s';
    final totalCycles = type == null
        ? 0
        : type == BreathingType.relaxation478
        ? 4
        : controller.selectedDurationMinutes * 60 ~/ type.cycleDuration;
    final cycle = (controller.completedCycles + 1).clamp(
      1,
      totalCycles == 0 ? 1 : totalCycles,
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AppDimensions.maxContentWidth,
        ),
        child: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.pageHorizontalPadding,
                ),
                child: SizedBox(
                  height: AppDimensions.accueilBarHeight,
                  child: Row(
                    children: [
                      GlassBarButton(
                        tooltip: context.l10n.closeSession,
                        icon: Symbols.close_rounded,
                        onPressed: onExit,
                      ),
                      const SizedBox(width: AppDimensions.spacing12),
                      Expanded(
                        child: inlineTitle ? heading : const SizedBox.shrink(),
                      ),
                      const SizedBox(width: AppDimensions.spacing12),
                      if (!controller.isFinished) ...[
                        GlassBarButton(
                          tooltip: controller.soundEnabled
                              ? context.l10n.mute
                              : context.l10n.unmute,
                          icon: controller.soundEnabled
                              ? Symbols.volume_up_rounded
                              : Symbols.volume_off_rounded,
                          onPressed: () => unawaited(controller.toggleSound()),
                        ),
                        const SizedBox(width: AppDimensions.spacing8),
                      ],
                      GlassBarButton(
                        tooltip: controller.isFinished
                            ? context.l10n.showSummary
                            : paused
                            ? context.l10n.resume
                            : context.l10n.pause,
                        icon: controller.isFinished
                            ? Symbols.check_rounded
                            : paused
                            ? Symbols.play_arrow_rounded
                            : Symbols.pause_rounded,
                        onPressed: controller.isFinished
                            ? onFinish
                            : paused
                            ? controller.resumeSession
                            : controller.pauseSession,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        AppDimensions.pageHorizontalPadding,
                        0,
                        AppDimensions.pageHorizontalPadding,
                        MediaQuery.paddingOf(context).bottom +
                            AppDimensions.spacing48,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: compact
                                  ? AppDimensions.spacing12
                                  : AppDimensions.spacing32,
                            ),
                            child: Column(
                              children: [
                                if (!inlineTitle && !cueFirst) ...[
                                  heading,
                                  const SizedBox(
                                    height: AppDimensions.spacing16,
                                  ),
                                ],
                                if (!cueFirst) ...[
                                  illustration,
                                  SizedBox(
                                    height: compact
                                        ? AppDimensions.spacing16
                                        : AppDimensions.meditationPhaseGap,
                                  ),
                                ],
                                // Announce the change of phase, not each timer tick.
                                Semantics(
                                  container: true,
                                  liveRegion: true,
                                  child: Text(
                                    phase,
                                    style: cueFirst
                                        ? AppTextStyles.titleLarge(
                                            color: context.textPrimary,
                                          )
                                        : AppTextStyles.headlineMedium(
                                            color: context.textPrimary,
                                          ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                const SizedBox(height: AppDimensions.spacing8),
                                Text(
                                  count,
                                  style: AppTextStyles.headlineSmall(
                                    color: AppColors.meditationCount(dark),
                                  ),
                                ),
                                if (cueFirst) ...[
                                  const SizedBox(
                                    height: AppDimensions.spacing16,
                                  ),
                                  illustration,
                                  if (!inlineTitle) ...[
                                    const SizedBox(
                                      height: AppDimensions.spacing16,
                                    ),
                                    heading,
                                  ],
                                ],
                                if (guidance != null) ...[
                                  const SizedBox(
                                    height: AppDimensions.spacing20,
                                  ),
                                  Text(
                                    guidance.title,
                                    style: AppTextStyles.titleSmall(
                                      color: context.textPrimary,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(
                                    height: AppDimensions.spacing8,
                                  ),
                                  Semantics(
                                    container: true,
                                    liveRegion: true,
                                    child: Text(
                                      guidance.instruction,
                                      key: const Key(
                                        'meditation-guidance-instruction',
                                      ),
                                      style: AppTextStyles.bodyMedium(
                                        color: context.textPrimary,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  AppDimensions.radius4,
                                ),
                                child: LinearProgressIndicator(
                                  value: controller.progressRatio,
                                  minHeight:
                                      AppDimensions.meditationProgressHeight,
                                  color: AppColors.teal(dark),
                                  backgroundColor: dark
                                      ? AppColors.cardDark
                                      : AppColors.cardLight,
                                  semanticsLabel: context.l10n.progress,
                                ),
                              ),
                              const SizedBox(height: AppDimensions.spacing12),
                              Text(
                                free
                                    ? context.l10n.remaining(
                                        controller.formattedRemainingTime,
                                      )
                                    : context.l10n.remainingCycles(
                                        controller.formattedRemainingTime,
                                        cycle,
                                        totalCycles,
                                      ),
                                style: AppTextStyles.bodySmall(
                                  color: context.textPrimary,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: AppDimensions.spacing16),
                              Center(
                                child: TextButton(
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppColors.meditationAction(
                                      dark,
                                    ),
                                    textStyle: AppTextStyles.buttonSmall(),
                                    minimumSize: const Size(
                                      0,
                                      AppDimensions.meditationChipHeight,
                                    ),
                                  ),
                                  onPressed: onFinish,
                                  child: Text(
                                    controller.isFinished
                                        ? context.l10n.showSummary
                                        : context.l10n.finishSession,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MeditationBreathingCircle extends StatefulWidget {
  final MeditationController controller;
  const MeditationBreathingCircle({super.key, required this.controller});

  @override
  State<MeditationBreathingCircle> createState() =>
      _MeditationBreathingCircleState();
}

class _MeditationBreathingCircleState extends State<MeditationBreathingCircle>
    with SingleTickerProviderStateMixin {
  late final _breath = AnimationController(vsync: this);
  int? _phase;
  bool? _running;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced != reduced) {
      _reduced = reduced;
      _phase = null;
    }
    _sync();
  }

  @override
  void didUpdateWidget(MeditationBreathingCircle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
      _phase = null;
      _running = null;
      _sync();
    }
  }

  void _sync() {
    final controller = widget.controller;
    final type = controller.selectedBreathingType;
    if (type == null ||
        controller.isBreathingRecovery ||
        _reduced ||
        controller.isSetup) {
      _breath.stop();
      _breath.value = .5;
      return;
    }
    final changed = _phase != controller.currentPhaseIndex;
    if (!changed && _running == controller.isRunning) return;
    _phase = controller.currentPhaseIndex;
    _running = controller.isRunning;
    _breath.stop();
    final phase = controller.currentPhase;
    if (changed) {
      final elapsed = 1 - controller.phaseSecondsRemaining / phase.seconds;
      _breath.value = switch (phase.action) {
        BreathAction.expand => elapsed,
        BreathAction.contract => 1 - elapsed,
        BreathAction.hold =>
          type
                      .phases[(controller.currentPhaseIndex - 1) %
                          type.phases.length]
                      .action ==
                  BreathAction.expand
              ? 1
              : 0,
      };
    }
    if (!controller.isRunning || phase.action == BreathAction.hold) return;
    final expanding = phase.action == BreathAction.expand;
    final remainingFraction = expanding ? 1 - _breath.value : _breath.value;
    _breath.animateTo(
      expanding ? 1 : 0,
      duration: Duration(
        microseconds:
            (phase.seconds * Duration.microsecondsPerSecond * remainingFraction)
                .round(),
      ),
      curve: Curves.linear,
    );
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final natural =
        widget.controller.isGuidedPractice ||
        widget.controller.isBreathingRecovery;
    return SizedBox.square(
      dimension: AppDimensions.meditationCircle,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          AnimatedBuilder(
            animation: _breath,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.tealDark.withValues(alpha: .2),
              ),
              child: const SizedBox.expand(),
            ),
            builder: (_, child) => Transform.scale(
              scale: _reduced || natural
                  ? 1
                  : AppDimensions.meditationCircleMinScale +
                        (1 - AppDimensions.meditationCircleMinScale) *
                            AppMotion.meditationBreath.transform(_breath.value),
              child: child,
            ),
          ),
          Positioned(
            left:
                (AppDimensions.meditationCircle -
                    AppDimensions.meditationMascotWidth) /
                2,
            top:
                (AppDimensions.meditationCircle -
                    AppDimensions.meditationMascotHeight) /
                2,
            width: AppDimensions.meditationMascotWidth,
            height: AppDimensions.meditationMascotHeight,
            child: Semantics(
              label: context.l10n.mascotOutfit,
              image: true,
              child: MascotWithAccessories(
                config: const Mascot3DConfig(
                  interactionEnabled: false,
                  autoRotate: false,
                ),
                width: AppDimensions.meditationMascotWidth,
                height: AppDimensions.meditationMascotHeight,
                animation: natural
                    ? MascotAnimations.idle
                    : MascotAnimations.breathe,
                breathProgress: natural ? null : _breath,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
