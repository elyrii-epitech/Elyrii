import 'local_avatar_image.dart';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../constants/avatar_options.dart';
import '../theme/app_dimensions.dart';

/// Supply [name] to use initials when a profile image is missing.
class UserAvatar extends StatelessWidget {
  final String? pfp;
  final String? name;
  final double size;
  final bool showBorder;

  const UserAvatar({
    super.key,
    this.pfp,
    this.name,
    this.size = 48,
    this.showBorder = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final useMascot = isMascotAvatar(pfp);
    final isLocalFile = pfp != null && isLocalAvatarPath(pfp!);
    final decodeSize = (size * MediaQuery.devicePixelRatioOf(context)).ceil();

    final words = name
        ?.trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final initials = words == null || words.isEmpty
        ? ''
        : [
            words.first,
            if (words.last != words.first) words.last,
          ].map((w) => w.characters.first).join().toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: showBorder
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppColors.primary.withValues(alpha: 0.3),
                  AppColors.secondary.withValues(alpha: 0.3),
                ],
              )
            : null,
      ),
      child: Padding(
        padding: EdgeInsets.all(showBorder ? AppDimensions.spacing2 : 0),
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
          ),
          child: ClipOval(
            child: name != null && (pfp == null || pfp!.isEmpty)
                ? Center(
                    child: initials.isEmpty
                        ? const Icon(Icons.person_outline_rounded)
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              initials,
                              style: size > AppDimensions.spacing48
                                  ? AppTextStyles.titleLarge(
                                      color: context.textPrimary,
                                    )
                                  : AppTextStyles.titleSmall(
                                      color: context.textPrimary,
                                    ),
                            ),
                          ),
                  )
                : useMascot
                ? Image.asset(
                    'assets/splash_icon.png',
                    fit: BoxFit.cover,
                    cacheWidth: decodeSize,
                    cacheHeight: decodeSize,
                  )
                : isLocalFile
                ? LocalAvatarImage(
                    path: localAvatarFilePath(pfp!),
                    decodeSize: decodeSize,
                  )
                : Image.network(
                    pfp!,
                    cacheWidth: decodeSize,
                    cacheHeight: decodeSize,
                    fit: BoxFit.cover,
                    loadingBuilder: (context, child, progress) {
                      if (progress == null) return child;
                      return Center(
                        child: SizedBox(
                          width: size * 0.3,
                          height: size * 0.3,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(
                              AppColors.primary,
                            ),
                          ),
                        ),
                      );
                    },
                    errorBuilder: (context, error, stackTrace) {
                      return Image.asset(
                        'assets/splash_icon.png',
                        fit: BoxFit.cover,
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}
