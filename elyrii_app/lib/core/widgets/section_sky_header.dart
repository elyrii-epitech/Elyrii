import 'package:flutter/material.dart';

import '../glass/elyrii_glass_surface.dart';
import '../theme/app_colors.dart';
import '../theme/app_dimensions.dart';
import '../theme/app_motion.dart';
import '../theme/app_text_styles.dart';
import 'atmosphere.dart';

export 'atmosphere.dart';

class SectionSkyHeader extends StatelessWidget {
  final String title;
  final Landscape scene;
  final double height;
  const SectionSkyHeader({
    super.key,
    required this.title,
    required this.scene,
    this.height = AppDimensions.sectionSkyHeight,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Atmosphere(scene),
          Positioned(
            left: AppDimensions.pageHorizontalPadding,
            right: AppDimensions.pageHorizontalPadding,
            bottom: AppDimensions.sectionTitleBottom,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: AppTextStyles.pageTitle(
                    color: dark ? Colors.white : context.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SectionTitleBand extends StatelessWidget {
  const SectionTitleBand({
    super.key,
    required this.title,
    this.reserveActions = false,
  });

  final String title;
  final bool reserveActions;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: ElyriiGlassSurface(
          role: GlassRole.navigation,
          borderRadius: BorderRadius.zero,
          border: Border(
            bottom: BorderSide(
              color: dark ? AppColors.dividerDark : AppColors.dividerLight,
              width: AppDimensions.glassStroke,
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Container(
              height: AppDimensions.accueilBarHeight,
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(
                horizontal:
                    AppDimensions.pageHorizontalPadding +
                    (reserveActions ? AppDimensions.controlSize : 0),
              ),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.navTitle(color: context.textPrimary),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SectionSkyBar extends StatelessWidget {
  final ScrollController scroll;
  final String title;
  final Widget? trailing;
  const SectionSkyBar({
    super.key,
    required this.scroll,
    required this.title,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Stack(
        children: [
          AnimatedBuilder(
            animation: scroll,
            child: SectionTitleBand(
              title: title,
              reserveActions: trailing != null,
            ),
            builder: (context, child) => AnimatedOpacity(
              opacity:
                  scroll.hasClients &&
                      scroll.offset > AppDimensions.sectionScrollThreshold
                  ? 1
                  : 0,
              duration: reduced ? Duration.zero : AppMotion.bandFade,
              curve: AppMotion.accueilEase,
              child: child,
            ),
          ),
          if (trailing != null)
            SafeArea(
              bottom: false,
              child: Container(
                height: AppDimensions.accueilBarHeight,
                alignment: AlignmentDirectional.centerEnd,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.pageHorizontalPadding,
                ),
                child: trailing,
              ),
            ),
        ],
      ),
    );
  }
}

class SectionSkyBody extends StatelessWidget {
  final Widget child;
  final double bottomPadding;
  final double topPadding;
  final double horizontalPadding;
  const SectionSkyBody({
    super.key,
    required this.child,
    this.bottomPadding = AppDimensions.spacing32,
    this.topPadding = AppDimensions.accueilSectionGap,
    this.horizontalPadding = AppDimensions.pageHorizontalPadding,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.fromLTRB(
      horizontalPadding,
      topPadding,
      horizontalPadding,
      bottomPadding,
    ),
    decoration: BoxDecoration(
      color: AppColors.sectionBody(
        Theme.of(context).brightness == Brightness.dark,
      ),
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppDimensions.radius30),
      ),
    ),
    child: child,
  );
}
