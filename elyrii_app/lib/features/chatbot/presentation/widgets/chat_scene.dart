import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/config/mascot_3d_config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/widgets/mascot_poster.dart';
import '../../../../core/widgets/mascot_with_accessories.dart';
import '../../../../core/widgets/section_sky_header.dart';
import '../../../mascot/presentation/providers/mascot_provider.dart';

class ChatScene extends StatelessWidget {
  const ChatScene({
    super.key,
    required this.showWelcomeScene,
    required this.keyboardHeight,
    required this.restingBottomInset,
    required this.barHeight,
    required this.minBodyHeight,
    required this.motion,
    required this.header,
    required this.child,
  });

  final bool showWelcomeScene;
  final double keyboardHeight;
  final double restingBottomInset;
  final double barHeight;
  final double minBodyHeight;
  final Duration motion;
  final Widget header;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final statusBarTop = MediaQuery.paddingOf(context).top;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final welcomeReserve =
            AppDimensions.chatWelcomeContentHeight +
            (constraints.maxWidth < AppDimensions.dockMinWidth
                ? AppDimensions.controlSize
                : 0);
        // Keep the landscape's starting geometry stable as the IME rises.
        final fullHeight = height + keyboardHeight;
        final expandedHeight = (fullHeight * .54).clamp(
          0.0,
          (fullHeight - restingBottomInset - welcomeReserve).clamp(
            0.0,
            fullHeight,
          ),
        );
        final compactHeight = barHeight + AppDimensions.spacing24;
        final hideHeader = height < barHeight + minBodyHeight;
        final preferredBodyHeight = math.max(
          AppDimensions.controlSize * 2,
          minBodyHeight,
        );
        final mascotSize =
            (expandedHeight - barHeight - AppDimensions.spacing16).clamp(
              0.0,
              AppDimensions.chatMascotSize,
            );
        final liveMascot = _ChatMascot(size: mascotSize, live: true);
        final posterMascot = _ChatMascot(size: mascotSize, live: false);
        return Stack(
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(end: showWelcomeScene ? 1.0 : 0.0),
              duration: motion,
              curve: Curves.easeInOutCubic,
              child: SectionSkyBody(
                key: const ValueKey('chat-surface'),
                horizontalPadding: 0,
                topPadding: 0,
                bottomPadding: 0,
                child: child,
              ),
              builder: (context, expansion, body) {
                // Leave the composer room as the keyboard contracts the
                // viewport, including mid-transition. Never let the panel
                // slide underneath the visible header bar.
                final panelTop = hideHeader
                    ? statusBarTop.clamp(
                        0.0,
                        (height - minBodyHeight).clamp(0.0, height),
                      )
                    : lerpDouble(
                        compactHeight,
                        expandedHeight.clamp(compactHeight, double.infinity),
                        expansion,
                      )!.clamp(
                        barHeight,
                        (height - preferredBodyHeight).clamp(barHeight, height),
                      );
                final mascotOpacity = ((expansion - .35) / .65).clamp(0.0, 1.0);
                final showLiveMascot = showWelcomeScene && expansion >= 1.0;
                return Stack(
                  children: [
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: panelTop + AppDimensions.sectionBodyOverlap,
                      child: _ChatLandscape(
                        expansion: expansion,
                        isDark: isDark,
                      ),
                    ),
                    if (!hideHeader &&
                        mascotOpacity > 0 &&
                        mascotSize >= AppDimensions.controlSize)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: barHeight,
                        height: (panelTop - barHeight).clamp(0.0, height),
                        child: ClipRect(
                          child: OverflowBox(
                            alignment: const Alignment(-.62, 1),
                            minWidth: mascotSize,
                            maxWidth: mascotSize,
                            minHeight: mascotSize,
                            maxHeight: mascotSize,
                            child: ExcludeSemantics(
                              child: showLiveMascot
                                  ? liveMascot
                                  : Opacity(
                                      opacity: mascotOpacity,
                                      child: posterMascot,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    Positioned.fill(
                      key: const ValueKey('chat-panel-position'),
                      top: panelTop,
                      child: body!,
                    ),
                  ],
                );
              },
            ),
            if (!hideHeader)
              Positioned(top: 0, left: 0, right: 0, child: header),
          ],
        );
      },
    );
  }
}

class _ChatLandscape extends StatelessWidget {
  const _ChatLandscape({required this.expansion, required this.isDark});

  final double expansion;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final tint = isDark
        ? AppColors.sectionSky(true).withValues(alpha: .82)
        : null;
    return ExcludeSemantics(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (expansion < 1)
            Image.asset(
              'assets/optimized/chat_horizon.webp',
              fit: BoxFit.cover,
              alignment: const Alignment(.45, .6),
              color: tint,
              colorBlendMode: BlendMode.srcATop,
            ),
          if (expansion > 0)
            Opacity(
              opacity: expansion,
              child: Image.asset(
                'assets/optimized/chat_shore.webp',
                fit: BoxFit.cover,
                alignment: Alignment.bottomCenter,
                color: tint,
                colorBlendMode: BlendMode.srcATop,
              ),
            ),
        ],
      ),
    );
  }
}

class _ChatMascot extends StatelessWidget {
  const _ChatMascot({required this.size, required this.live});

  final double size;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final hasMascot = context.select<MascotProvider?, bool>(
      (provider) => provider != null,
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      alignment: Alignment.bottomCenter,
      children: [
        Positioned(
          bottom: size * .09,
          width: size * .36,
          height: AppDimensions.spacing8,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppDimensions.radiusPill),
              boxShadow: [
                BoxShadow(
                  color: (isDark ? Colors.black : AppColors.primary).withValues(
                    alpha: .23,
                  ),
                  blurRadius: AppDimensions.spacing8,
                  spreadRadius: AppDimensions.spacing2,
                ),
              ],
            ),
          ),
        ),
        hasMascot
            ? MascotWithAccessories(
                config: const Mascot3DConfig.chatbotFull(),
                width: size,
                height: size,
                live: live,
              )
            : MascotPoster(width: size, height: size),
      ],
    );
  }
}
