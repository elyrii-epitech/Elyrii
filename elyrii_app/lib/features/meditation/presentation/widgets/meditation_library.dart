import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../app/router/app_shell.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_sheet_route.dart';
import '../../../../core/widgets/section_sky_header.dart';
import '../controllers/meditation_controller.dart';
import '../meditation_practices.dart';
import 'meditation_practice_preview.dart';
import 'meditation_duration_capsule.dart';

class MeditationLibrary extends StatefulWidget {
  final MeditationController controller;
  const MeditationLibrary({super.key, required this.controller});

  @override
  State<MeditationLibrary> createState() => _MeditationLibraryState();
}

class _MeditationLibraryState extends State<MeditationLibrary> {
  int _duration = 5;
  final _offset = ValueNotifier(0.0);
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  // Only the first few pixels move the pinned controls.
  void _onScroll() =>
      _offset.value = _scroll.offset.clamp(0, AppDimensions.spacing8);

  @override
  void dispose() {
    _scroll.dispose();
    _offset.dispose();
    super.dispose();
  }

  Future<void> _open(MeditationPractice practice, BuildContext source) async {
    final box = source.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    final duration = _duration;
    final start = await Navigator.of(context, rootNavigator: true).push<bool>(
      AppSheetRoute<bool>(
        reduced: MediaQuery.disableAnimationsOf(context),
        cardOrigin: origin,
        builder: (_) =>
            MeditationPracticePreview(practice: practice, duration: duration),
      ),
    );
    if (!mounted || start != true) return;
    await _start(practice, duration);
  }

  Future<void> _start(MeditationPractice practice, int duration) async {
    if (widget.controller.isRunning) return;
    widget.controller.setExercise(practice.exercise);
    widget.controller.setDuration(duration);
    await widget.controller.startSession();
  }

  Widget _play(MeditationPractice practice, {bool featured = false}) =>
      IconButton(
        onPressed: () => _start(practice, _duration),
        tooltip: 'Démarrer ${practice.title} · $_duration min',
        style: IconButton.styleFrom(
          minimumSize: const Size.square(AppDimensions.spacing48),
          backgroundColor: featured ? Colors.white : null,
          foregroundColor: featured
              ? AppColors.meditationPlay
              : AppColors.primaryText(
                  Theme.of(context).brightness == Brightness.dark,
                ),
        ),
        icon: const Icon(Symbols.play_arrow_rounded, fill: 1),
      );

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final curation = MeditationPractice.curation[_duration]!;
    final featured = MeditationPractice.forId(curation.featured)!;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final media = MediaQuery.of(context);
    final contentWidth =
        math.min(media.size.width, AppDimensions.maxContentWidth) -
        2 * AppDimensions.pageHorizontalPadding;
    final inlineDuration =
        media.textScaler.scale(13) > 17 ||
        !MeditationDurationCapsule.fitsOneRow(contentWidth, media.textScaler);
    final pinned = media.padding.top + AppDimensions.accueilCapsulePinnedTop;
    final rest = pinned + AppDimensions.spacing8;
    Widget duration({bool compact = false}) => MeditationDurationCapsule(
      selected: _duration,
      compact: compact,
      onChanged: (value) => setState(() => _duration = value),
    );
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AppDimensions.maxContentWidth,
        ),
        child: Stack(
          children: [
            CustomScrollView(
              key: const Key('meditation-library-scroll'),
              controller: _scroll,
              slivers: [
                SliverToBoxAdapter(
                  child: Stack(
                    children: [
                      const Positioned.fill(child: Atmosphere(Landscape.lake)),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              AppDimensions.pageHorizontalPadding,
                              media.padding.top + AppDimensions.spacing6,
                              AppDimensions.pageHorizontalPadding,
                              0,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Semantics(
                                  header: true,
                                  child: Text(
                                    'Méditer',
                                    style: AppTextStyles.pageTitle(
                                      color: context.textPrimary,
                                    ),
                                  ),
                                ),
                                if (inlineDuration) ...[
                                  const SizedBox(
                                    height: AppDimensions.spacing16,
                                  ),
                                  duration(),
                                ],
                              ],
                            ),
                          ),
                          SizedBox(
                            height: inlineDuration
                                ? AppDimensions.spacing48
                                : (media.size.height * .25).clamp(125, 220),
                          ),
                          _featured(featured),
                        ],
                      ),
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: Container(
                          height: AppDimensions.sectionBodyOverlap,
                          decoration: BoxDecoration(
                            color: AppColors.sectionBody(dark),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(AppDimensions.radius30),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    AppDimensions.pageHorizontalPadding,
                    0,
                    AppDimensions.pageHorizontalPadding,
                    AppShell.bottomClearanceOf(context),
                  ),
                  sliver: SliverList.builder(
                    itemCount: curation.shelves.length,
                    itemBuilder: (_, i) => _shelf(
                      const [
                        'Pour dormir',
                        'Pour te calmer',
                        'Pour te concentrer',
                      ][i],
                      curation.shelves[i],
                    ),
                  ),
                ),
              ],
            ),
            if (!inlineDuration) ...[
              ValueListenableBuilder<double>(
                valueListenable: _offset,
                builder: (context, offset, _) {
                  final compact = offset >= rest - pinned;
                  return IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: compact ? 1 : 0,
                      duration: reduced ? Duration.zero : AppMotion.bandFade,
                      curve: AppMotion.accueilEase,
                      child: ClipRect(
                        child: BackdropFilter(
                          filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                          child: Container(
                            height:
                                MediaQuery.paddingOf(context).top +
                                AppDimensions.accueilBarHeight,
                            alignment: Alignment.bottomCenter,
                            padding: const EdgeInsets.only(
                              bottom: AppDimensions.spacing12,
                            ),
                            decoration: BoxDecoration(
                              color: dark
                                  ? AppColors.glassBackgroundDark
                                  : AppColors.glassBackgroundLight,
                              border: Border(
                                bottom: BorderSide(
                                  color: dark
                                      ? AppColors.dividerDark
                                      : AppColors.dividerLight,
                                  width: .5,
                                ),
                              ),
                            ),
                            child: Text(
                              'Méditer',
                              style: AppTextStyles.navTitle(
                                color: context.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              ValueListenableBuilder<double>(
                valueListenable: _offset,
                builder: (context, offset, _) => Positioned(
                  top: math.max(pinned, rest - offset),
                  left: AppDimensions.pageHorizontalPadding,
                  right: AppDimensions.pageHorizontalPadding,
                  child: duration(compact: offset >= rest - pinned),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _featured(MeditationPractice practice) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Color(0xB01B2954), Color(0xDA1B2954)],
        stops: [0, .34, 1],
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.pageHorizontalPadding,
        AppDimensions.spacing48,
        AppDimensions.pageHorizontalPadding,
        AppDimensions.spacing48 + AppDimensions.spacing8,
      ),
      child: Builder(
        builder: (source) => Material(
          color: Colors.transparent,
          child: InkWell(
            key: const Key('meditation-featured'),
            borderRadius: BorderRadius.circular(AppDimensions.radius20),
            onTap: () => _open(practice, source),
            child: Row(
              spacing: AppDimensions.spacing8,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppDimensions.spacing4,
                    children: [
                      Text(
                        'Pour ce soir',
                        style: AppTextStyles.bodyMedium(color: Colors.white),
                      ),
                      Text(
                        practice.title,
                        style: AppTextStyles.titleLarge(color: Colors.white),
                      ),
                      Text(
                        '$_duration min · avant le coucher',
                        style: AppTextStyles.bodyMedium(color: Colors.white),
                      ),
                    ],
                  ),
                ),
                _play(practice, featured: true),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _shelf(String title, List<String> ids) => Padding(
    padding: const EdgeInsets.only(bottom: AppDimensions.spacing24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: AppTextStyles.titleLarge(color: context.textPrimary),
          ),
        ),
        const SizedBox(height: AppDimensions.spacing8),
        for (final (index, id) in ids.indexed) ...[
          if (index > 0) const Divider(height: 1),
          _practiceRow(MeditationPractice.forId(id)!),
        ],
      ],
    ),
  );

  Widget _practiceRow(MeditationPractice practice) => Builder(
    builder: (source) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _open(practice, source),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              vertical: AppDimensions.spacing12,
            ),
            child: Row(
              spacing: AppDimensions.spacing12,
              children: [
                Container(
                  height: 52,
                  width: 52,
                  decoration: BoxDecoration(
                    color: practice.color.withValues(alpha: dark ? .32 : .13),
                    borderRadius: BorderRadius.circular(AppDimensions.radius18),
                  ),
                  child: Icon(
                    practice.icon,
                    color: dark ? context.textPrimary : practice.color,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppDimensions.spacing4,
                    children: [
                      Text(
                        practice.title,
                        style: AppTextStyles.titleSmall(
                          color: context.textPrimary,
                        ),
                      ),
                      Text(
                        practice.subtitle,
                        style: AppTextStyles.bodySmall(
                          color: context.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                _play(practice),
              ],
            ),
          ),
        ),
      );
    },
  );
}
