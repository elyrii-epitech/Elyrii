import 'package:flutter/material.dart';

import '../design_system/haptics/elyrii_haptics.dart';
import '../glass/elyrii_glass_surface.dart';
import '../localization/localization.dart';
import '../theme/app_colors.dart';
import '../theme/app_dimensions.dart';
import '../theme/app_motion.dart';
import '../theme/app_text_styles.dart';
import 'pressable.dart';

class GlassNavItem {
  final IconData icon;
  final String label;
  final int index;
  const GlassNavItem({
    required this.icon,
    required this.label,
    required this.index,
  });
}

class GlassNavigationBar extends StatelessWidget {
  final List<GlassNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onItemSelected;
  final bool isDark;
  const GlassNavigationBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onItemSelected,
    this.isDark = false,
  });

  @override
  Widget build(BuildContext context) => ElyriiGlassSurface(
    role: GlassRole.navigation,
    lifted: true,
    borderRadius: BorderRadius.circular(AppDimensions.dockHeight / 2),
    height: AppDimensions.dockHeight,
    padding: const EdgeInsets.symmetric(horizontal: AppDimensions.spacing4),
    child: Row(
      children: [
        for (final item in items)
          Expanded(
            child: _GlassNavItemView(
              item: item,
              isSelected: currentIndex == item.index,
              isDark: isDark,
              totalItems: items.length,
              onItemSelected: onItemSelected,
            ),
          ),
      ],
    ),
  );
}

class _GlassNavItemView extends StatelessWidget {
  final GlassNavItem item;
  final bool isSelected;
  final bool isDark;
  final int totalItems;
  final ValueChanged<int> onItemSelected;
  const _GlassNavItemView({
    required this.item,
    required this.isSelected,
    required this.isDark,
    required this.totalItems,
    required this.onItemSelected,
  });

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.highContrastOf(context);
    final tint = AppColors.primaryText(isDark);
    final label = context.textPrimary;
    final color = isSelected ? tint : label;
    return Pressable(
      selected: isSelected,
      label: context.l10n.tabPosition(item.label, item.index + 1, totalItems),
      onPressed: () => onItemSelected(item.index),
      haptic: ElyriiHaptics.selection,
      duration: AppMotion.dockPress,
      pressedScale: .96,
      curve: AppMotion.dockPressCurve,
      builder: (focused) => Center(
        child: Container(
          width: AppDimensions.dockItemWidth,
          constraints: const BoxConstraints(
            minHeight: AppDimensions.dockItemHeight,
          ),
          padding: const EdgeInsets.symmetric(
            vertical: AppDimensions.dockItemPadding,
          ),
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.dockSelection(isDark)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppDimensions.radius26),
            border: focused || (highContrast && isSelected)
                ? Border.all(
                    color: focused ? tint : label,
                    width: AppDimensions.borderWidthThin,
                  )
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                item.icon,
                fill: isSelected ? 1 : 0,
                size: AppDimensions.dockIcon,
                color: color,
              ),
              const SizedBox(height: AppDimensions.dockItemGap),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  item.label,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.dockLabel(color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
