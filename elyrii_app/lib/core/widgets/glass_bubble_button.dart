import 'package:flutter/material.dart';

import '../glass/elyrii_glass_surface.dart';
import '../theme/app_colors.dart';
import '../theme/app_dimensions.dart';
import '../theme/app_motion.dart';
import 'pressable.dart';

class GlassBubbleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final Color? iconColor;
  final double size;
  final bool isDark;
  final bool isSelected;
  final String? tooltip;
  final String? iconAsset;
  final double iconAssetSize;
  const GlassBubbleButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.iconColor,
    this.size = 64,
    this.isDark = false,
    this.isSelected = false,
    this.tooltip,
    this.iconAsset,
    this.iconAssetSize = 28,
  });

  @override
  Widget build(BuildContext context) {
    final tint =
        iconColor ??
        (isSelected
            ? (isDark ? AppColors.primaryDark : AppColors.primary)
            : (isDark
                  ? AppColors.iconDefaultDark
                  : AppColors.iconDefaultLight));
    final Widget buttonContent = ElyriiGlassSurface(
      role: GlassRole.navigation,
      lifted: true,
      borderRadius: BorderRadius.circular(size / 2),
      width: size,
      height: size,
      border: isSelected
          ? Border.all(color: tint, width: AppDimensions.borderWidthMedium)
          : null,
      child: Center(
        child: iconAsset != null
            ? ClipOval(
                child: Image.asset(
                  iconAsset!,
                  width: iconAssetSize,
                  height: iconAssetSize,
                  fit: BoxFit.cover,
                ),
              )
            : Icon(icon, size: 26, color: tint),
      ),
    );

    final control = Pressable(
      onPressed: onTap,
      selected: isSelected,
      label: tooltip,
      pressedScale: .96,
      duration: AppMotion.dockBubblePress,
      curve: AppMotion.dockPressCurve,
      builder: (focused) => DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: focused ? Border.all(color: tint, width: 2) : null,
        ),
        child: buttonContent,
      ),
    );
    return tooltip == null
        ? control
        : Tooltip(message: tooltip!, child: control);
  }
}
