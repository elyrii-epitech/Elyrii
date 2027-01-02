import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_dimensions.dart';
import '../theme/app_text_styles.dart';
import 'atmosphere.dart';
import 'glass/elyrii_back_button.dart';

export 'atmosphere.dart' show Landscape;

class PushedPage extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final Widget? trailing;
  final VoidCallback? onBack;
  final Landscape scene;
  const PushedPage({
    super.key,
    required this.title,
    required this.children,
    this.scene = Landscape.canopy,
    this.trailing,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = AppColors.sectionBody(dark);
    final media = MediaQuery.of(context);
    // Material caps AppBar title scaling. Move the title into the scroll
    // content when the requested size exceeds that cap.
    final largeTitle = media.textScaler.scale(17) > 17 * 1.34;
    final heading = Text(
      title,
      style: AppTextStyles.navTitle(color: context.textPrimary),
    );
    return Scaffold(
      backgroundColor: surface,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppDimensions.maxContentWidth,
          ),
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverAppBar(
                pinned: true,
                backgroundColor: surface,
                surfaceTintColor: Colors.transparent,
                scrolledUnderElevation: 0,
                expandedHeight: 150,
                toolbarHeight: AppDimensions.accueilBarHeight,
                leadingWidth: 80,
                leading: Center(child: ElyriiBackButton(onPressed: onBack)),
                actions: [
                  if (trailing != null)
                    Padding(
                      padding: const EdgeInsets.only(
                        right: AppDimensions.spacing12,
                      ),
                      child: trailing!,
                    ),
                ],
                titleSpacing: 0,
                title: largeTitle ? null : heading,
                flexibleSpace: FlexibleSpaceBar(
                  collapseMode: CollapseMode.pin,
                  background: Stack(
                    fit: StackFit.expand,
                    children: [
                      Atmosphere(scene),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          height: AppDimensions.sectionBodyOverlap,
                          decoration: BoxDecoration(
                            color: surface,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(AppDimensions.radius30),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  AppDimensions.pageHorizontalPadding,
                  0,
                  AppDimensions.pageHorizontalPadding,
                  media.padding.bottom + AppDimensions.spacing48,
                ),
                sliver: SliverList.list(
                  children: [
                    if (largeTitle)
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: AppDimensions.spacing16,
                        ),
                        child: Semantics(header: true, child: heading),
                      ),
                    ...children,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
