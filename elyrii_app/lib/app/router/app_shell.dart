import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/design_system/haptics/elyrii_haptics.dart';
import '../../core/localization/localization.dart';
import '../../core/widgets/glass_bubble_button.dart';
import '../../core/widgets/glass_navigation_bar.dart';
import '../../core/theme/app_dimensions.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';

class AppShell extends StatelessWidget {
  final StatefulNavigationShell navigationShell;
  const AppShell({super.key, required this.navigationShell});

  static bool usesAccessibleDock(BuildContext context) =>
      MediaQuery.sizeOf(context).width < AppDimensions.dockMinWidth ||
      MediaQuery.textScalerOf(context).scale(11) >
          AppDimensions.dockMaxLabelSize;

  static double bottomClearanceOf(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + AppDimensions.spacing24;

  static Widget _chatIcon(double size) => Transform.rotate(
    // Level the eyes and ears of the tilted mascot artwork.
    angle: 0.14,
    child: Image.asset(
      'assets/brand/mascot_head.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
    ),
  );

  static List<GlassNavItem> _navItems(BuildContext context) => <GlassNavItem>[
    GlassNavItem(
      icon: Symbols.home_rounded,
      label: context.l10n.home,
      index: 0,
    ),
    GlassNavItem(
      icon: Symbols.yard_rounded,
      label: context.l10n.challenges,
      index: 1,
    ),
    GlassNavItem(
      icon: Symbols.book_2_rounded,
      label: context.l10n.journal,
      index: 2,
    ),
    GlassNavItem(
      icon: Symbols.spa_rounded,
      label: context.l10n.meditate,
      index: 3,
    ),
    GlassNavItem(
      icon: Icons.route_rounded,
      label: context.l10n.coach,
      index: 4,
    ),
  ];

  void _onTabSelected(int index) {
    ElyriiHaptics.selection();
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  Widget _accessibleDock(BuildContext context, int currentIndex, bool dark) {
    final items = [
      ..._navItems(context),
      GlassNavItem(
        icon: Icons.chat_bubble_rounded,
        label: context.l10n.chat,
        index: 5,
      ),
    ];
    final media = MediaQuery.of(context);
    final grid =
        media.size.height >= 640 &&
        media.size.width >= 360 &&
        media.textScaler.scale(11) <= 22;
    final ink = AppColors.primaryText(dark);
    Widget destination(GlassNavItem item) {
      final selected = item.index == currentIndex;
      final style = TextButton.styleFrom(
        minimumSize: const Size.square(AppDimensions.spacing48),
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.spacing4,
          vertical: AppDimensions.spacing4,
        ),
        foregroundColor: ink,
        backgroundColor: selected ? ink.withValues(alpha: .1) : null,
      );
      void select() => _onTabSelected(item.index);
      if (grid) {
        return Expanded(
          child: Semantics(
            selected: selected,
            child: TextButton(
              style: style,
              onPressed: select,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (item.index == 5)
                    _chatIcon(AppDimensions.iconSm)
                  else
                    Icon(item.icon, size: AppDimensions.iconSm),
                  Text(
                    item.index == 5 ? 'Chat' : item.label,
                    semanticsLabel: item.label,
                    style: AppTextStyles.dockLabel(),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      return _DockDestination(
        selected: selected,
        child: TextButton.icon(
          style: style,
          onPressed: select,
          icon: item.index == 5
              ? _chatIcon(AppDimensions.spacing24)
              : Icon(item.icon),
          label: Text(item.label),
        ),
      );
    }

    const key = ValueKey('accessible-dock');
    if (grid) {
      return Column(
        key: key,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final start in [0, 3])
            Row(children: items.skip(start).take(3).map(destination).toList()),
        ],
      );
    }
    return SingleChildScrollView(
      key: key,
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: AppDimensions.spacing8,
        children: items.map(destination).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentIndex = navigationShell.currentIndex;
    final accessibleDock = AppShell.usesAccessibleDock(context);

    return Scaffold(
      extendBody: !accessibleDock || currentIndex == 5,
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
                        ? _accessibleDock(context, currentIndex, isDark)
                        : Row(
                            children: [
                              Expanded(
                                child: GlassNavigationBar(
                                  items: _navItems(context),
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
                                tooltip: context.l10n.chat,
                                child: _chatIcon(AppDimensions.dockAvatar),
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

class _DockDestination extends StatefulWidget {
  final bool selected;
  final Widget child;
  const _DockDestination({required this.selected, required this.child});
  @override
  State<_DockDestination> createState() => _DockDestinationState();
}

class _DockDestinationState extends State<_DockDestination> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.sizeOf(context);
    _reveal();
  }

  @override
  void didUpdateWidget(_DockDestination oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.selected) _reveal();
  }

  void _reveal() {
    if (!widget.selected) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.selected) {
        Scrollable.ensureVisible(context, alignment: .5);
      }
    });
  }

  @override
  Widget build(BuildContext context) =>
      Semantics(selected: widget.selected, child: widget.child);
}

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
