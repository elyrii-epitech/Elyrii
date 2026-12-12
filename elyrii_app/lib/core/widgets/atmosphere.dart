import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

enum Landscape {
  meadow,
  garden,
  window,
  lake,
  trail,
  cove,
  canopy,
  dawn,
  stones,
}

/// Non-interactive background, independent of the scrolling foreground and
/// the live mascot. Decode once per size class, including during transitions.
class Atmosphere extends StatelessWidget {
  const Atmosphere(
    this.scene, {
    super.key,
    this.thumbnail = false,
    this.alignment,
  });

  final Alignment? alignment;

  final Landscape scene;
  final bool thumbnail;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final pixels =
        MediaQuery.sizeOf(context).width *
        MediaQuery.devicePixelRatioOf(context);
    return RepaintBoundary(
      child: ColoredBox(
        color: AppColors.sectionSky(dark),
        child: Image.asset(
          'assets/scenes/${scene.name}.webp',
          cacheWidth: thumbnail ? 360 : (pixels <= 800 ? 800 : 1170),
          width: double.infinity,
          height: double.infinity,
          fit: BoxFit.cover,
          alignment:
              alignment ??
              (scene == Landscape.window
                  ? Alignment.bottomCenter
                  : Alignment.center),
          excludeFromSemantics: true,
          gaplessPlayback: true,
          color: dark ? const Color(0x96110C38) : null,
          colorBlendMode: BlendMode.srcATop,
        ),
      ),
    );
  }
}
