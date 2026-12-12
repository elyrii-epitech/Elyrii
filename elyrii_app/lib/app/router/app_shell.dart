import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/design_system/haptics/elyrii_haptics.dart';
import '../../core/widgets/glass_bubble_button.dart';
import '../../core/widgets/glass_navigation_bar.dart';
import '../../core/theme/app_dimensions.dart';
import '../../core/theme/app_colors.dart';

class AppShell extends StatelessWidget {
  final StatefulNavigationShell navigationShell;
  const AppShell({super.key, required this.navigationShell});

  static bool usesAccessibleDock(BuildContext context) =>
      MediaQuery.sizeOf(context).width < AppDimensions.dockMinWidth ||
      MediaQuery.textScalerOf(context).scale(11) >
          AppDimensions.dockMaxLabelSize;

  // Scaffold already exposes the floating dock height in MediaQuery.padding.
  // With a non-overlapping selector the bottom padding is zero.
  static double bottomClearanceOf(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + AppDimensions.spacing24;

  static const _navItems = <GlassNavItem>[
    GlassNavItem(icon: Symbols.home_rounded, label: 'Accueil', index: 0),
    GlassNavItem(icon: Symbols.yard_rounded, label: 'Défis', index: 1),
    GlassNavItem(icon: Symbols.book_2_rounded, label: 'Journal', index: 2),
    GlassNavItem(icon: Symbols.spa_rounded, label: 'Méditer', index: 3),
    GlassNavItem(icon: Icons.route_rounded, label: 'Coach', index: 4),
  ];

  void _onTabSelected(int index) {
    ElyriiHaptics.selection();
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentIndex = navigationShell.currentIndex;
    final accessibleDock = AppShell.usesAccessibleDock(context);

    return Scaffold(
      // Chat needs the measured dock inset to keep the composer stationary
      // while the keyboard replaces the dock, including at large text sizes.
      extendBody: !accessibleDock || currentIndex == 5,
      // Chat owns keyboard avoidance so nested scaffolds do not resize twice.
      resizeToAvoidBottomInset: currentIndex != 5,
      body: navigationShell,
      bottomNavigationBar:
          currentIndex == 5 && MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : _DockBackdrop(
              fade: !accessibleDock && currentIndex != 5,
              surface: AppColors.sectionBody(isDark),
              child: Align(
                heightFactor: 1,
                alignment: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppDimensions.maxContentWidth,
                  ),
                  child: SafeArea(
                    top: false,
                    minimum: const EdgeInsets.fromLTRB(
                      AppDimensions.spacing16,
                      0,
                      AppDimensions.spacing16,
                      AppDimensions.spacing20,
                    ),
                    child: accessibleDock
                        ? DropdownButtonFormField<int>(
                            key: ValueKey(currentIndex),
                            initialValue: currentIndex,
                            itemHeight: null,
                            isExpanded: true,
                            isDense: false,
                            decoration: const InputDecoration(
                              prefixIcon: Icon(
                                Icons.explore_outlined,
                                semanticLabel: 'Navigation',
                              ),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: AppDimensions.spacing12,
                              ),
                            ),
                            items: [
                              for (var i = 0; i < 6; i++)
                                DropdownMenuItem(
                                  value: i,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: AppDimensions.spacing12,
                                    ),
                                    child: Text(
                                      i == 5
                                          ? 'Chat Elyrii'
                                          : _navItems[i].label,
                                    ),
                                  ),
                                ),
                            ],
                            onChanged: (value) {
                              if (value != null) _onTabSelected(value);
                            },
                          )
                        : Row(
                            children: [
                              Expanded(
                                child: GlassNavigationBar(
                                  items: _navItems,
                                  currentIndex: currentIndex < 5
                                      ? currentIndex
                                      : -1,
                                  onItemSelected: _onTabSelected,
                                  isDark: isDark,
                                ),
                              ),
                              const SizedBox(width: AppDimensions.spacing8),
                              GlassBubbleButton(
                                icon: Icons.chat_bubble_rounded,
                                onTap: () => _onTabSelected(5),
                                size: AppDimensions.dockHeight,
                                isDark: isDark,
                                isSelected: currentIndex == 5,
                                tooltip: 'Chat Elyrii',
                                iconAsset: 'assets/brand/mascot_nav.png',
                                iconAssetSize: AppDimensions.dockAvatar,
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Let scrolling content fade before it reaches the floating controls.
/// The chat composer and the accessible selector already have their own space.
class _DockBackdrop extends StatelessWidget {
  const _DockBackdrop({
    required this.fade,
    required this.surface,
    required this.child,
  });

  final bool fade;
  final Color surface;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(
        top: fade ? -AppDimensions.spacing24 : 0,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  surface.withValues(alpha: fade ? 0 : 1),
                  surface,
                ],
                stops: const [0, .35],
              ),
            ),
          ),
        ),
      ),
      child,
    ],
  );
}
