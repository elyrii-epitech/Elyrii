import 'package:flutter/material.dart';

import '../constants/avatar_options.dart';
import '../theme/app_colors.dart';
import '../theme/app_dimensions.dart';
import '../theme/app_text_styles.dart';
import 'elyrii_mark.dart';
import 'local_avatar_image.dart';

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
          child: ClipOval(child: _portrait(context)),
        ),
      ),
    );
  }

  Widget _portrait(BuildContext context) {
    final path = pfp;
    if (name != null && (path == null || path.isEmpty)) {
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

      return Center(
        child: initials.isEmpty
            ? const Icon(Icons.person_outline_rounded)
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  initials,
                  style: size > AppDimensions.spacing48
                      ? AppTextStyles.titleLarge(color: context.textPrimary)
                      : AppTextStyles.titleSmall(color: context.textPrimary),
                ),
              ),
      );
    }
    if (path == null || isMascotAvatar(path)) return ElyriiMark(size: size);
    final decodeSize = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    if (isLocalAvatarPath(path)) {
      return LocalAvatarImage(
        path: localAvatarFilePath(path),
        decodeSize: decodeSize,
      );
    }
    final asset = avatarOptionFromPfp(path)?.asset;
    if (asset != null) {
      return Image.asset(
        asset,
        cacheWidth: decodeSize,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
      );
    }
    return Image.network(
      path,
      cacheWidth: decodeSize,
      cacheHeight: decodeSize,
      fit: BoxFit.cover,
      frameBuilder: (context, child, frame, sync) =>
          frame == null ? ElyriiMark(size: size) : child,
      errorBuilder: (_, _, _) => ElyriiMark(size: size),
    );
  }
}
