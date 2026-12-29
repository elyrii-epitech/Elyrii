import 'package:flutter/material.dart';

import '../localization/localization.dart';
import '../theme/app_colors.dart';
import '../theme/app_dimensions.dart';
import '../theme/app_text_styles.dart';

class SectionStatus extends StatelessWidget {
  const SectionStatus.loading(this.message, {super.key})
    : onRetry = null,
      icon = null,
      detail = null;

  const SectionStatus.retry(
    this.message, {
    super.key,
    required VoidCallback this.onRetry,
  }) : icon = Icons.info_outline_rounded,
       detail = null;

  const SectionStatus.empty(
    this.message, {
    super.key,
    required IconData this.icon,
    required String this.detail,
  }) : onRetry = null;

  final String message;
  final IconData? icon;
  final String? detail;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.primaryText(dark);
    if (icon == null) {
      return Semantics(
        liveRegion: true,
        label: message,
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: AppDimensions.spacing16,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: AppDimensions.spacing12,
            children: [
              if (MediaQuery.disableAnimationsOf(context))
                Icon(
                  Icons.hourglass_empty_rounded,
                  color: accent,
                  size: AppDimensions.iconSm,
                )
              else
                SizedBox.square(
                  dimension: AppDimensions.iconSm,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: accent,
                  ),
                ),
              Flexible(
                child: Text(
                  message,
                  style: AppTextStyles.bodyMedium(color: context.textSecondary),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? AppColors.surfaceDark : AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(AppDimensions.radius20),
        border: Border.all(
          color: dark ? AppColors.borderDark : AppColors.borderLight,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppDimensions.spacing16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppDimensions.spacing8,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.tintSoft(dark),
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppDimensions.spacing8),
                child: Icon(icon, size: AppDimensions.iconMd, color: accent),
              ),
            ),
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: detail != null
                    ? AppTextStyles.titleMedium(color: context.textPrimary)
                    : AppTextStyles.bodyMedium(color: context.textPrimary),
              ),
            ),
            if (detail != null)
              Text(
                detail!,
                style: AppTextStyles.bodyMedium(color: context.textSecondary),
              ),
            if (onRetry != null)
              TextButton.icon(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  backgroundColor: AppColors.tintSoft(dark),
                  foregroundColor: accent,
                  minimumSize: const Size(0, AppDimensions.controlSize),
                ),
                icon: const Icon(
                  Icons.refresh_rounded,
                  size: AppDimensions.iconSm,
                ),
                label: Text(context.l10n.retry),
              ),
          ],
        ),
      ),
    );
  }
}
