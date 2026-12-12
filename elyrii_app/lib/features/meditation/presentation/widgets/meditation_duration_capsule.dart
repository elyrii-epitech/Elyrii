import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../meditation_practices.dart';

class MeditationDurationCapsule extends StatelessWidget {
  final int selected;
  final bool compact;
  final ValueChanged<int> onChanged;
  const MeditationDurationCapsule({
    super.key,
    required this.selected,
    required this.compact,
    required this.onChanged,
  });

  // Use the same cell width for wrapping and for deciding whether the
  // selector fits in the pinned header, including the expanded border.
  static int columnsFor(double availableWidth, TextScaler scaler) {
    final cellWidth = scaler.scale(13) * 4.7;
    if (availableWidth >=
        cellWidth * MeditationPractice.durationsAvailable.length) {
      return MeditationPractice.durationsAvailable.length;
    }
    return availableWidth >= cellWidth * 2 ? 2 : 1;
  }

  static bool fitsOneRow(double width, TextScaler scaler) =>
      columnsFor(
        width - 2 * (AppDimensions.spacing2 + AppDimensions.glassStroke),
        scaler,
      ) ==
      MeditationPractice.durationsAvailable.length;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppMotion.capsuleCompact;
    final radius = BorderRadius.circular(AppDimensions.radius26);
    return ClipRRect(
      borderRadius: radius,
      child: AnimatedContainer(
        duration: duration,
        curve: AppMotion.accueilEase,
        padding: EdgeInsets.all(compact ? 0 : AppDimensions.spacing2),
        decoration: BoxDecoration(
          color: AppColors.sheetSurface(dark),
          borderRadius: radius,
          border: Border.all(
            color: dark
                ? AppColors.glassBorderDark
                : AppColors.glassBorderLight,
            width: AppDimensions.glassStroke,
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final columns = columnsFor(
              constraints.maxWidth,
              MediaQuery.textScalerOf(context),
            );
            return Wrap(
              children: [
                for (final minutes in MeditationPractice.durationsAvailable)
                  SizedBox(
                    width: constraints.maxWidth / columns,
                    child: Semantics(
                      button: true,
                      selected: selected == minutes,
                      child: Material(
                        color: selected == minutes
                            ? AppColors.primaryText(dark)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusPill,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => onChanged(minutes),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: AppDimensions.controlSize,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppDimensions.spacing4,
                                vertical: AppDimensions.spacing8,
                              ),
                              child: Center(
                                child: Text(
                                  '$minutes min',
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.labelMedium(
                                    color: selected == minutes
                                        ? AppColors.onTint(dark)
                                        : context.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
