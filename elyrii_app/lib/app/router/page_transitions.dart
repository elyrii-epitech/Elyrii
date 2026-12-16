import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_motion.dart';

abstract final class ElyriiPageTransitions {
  static Page<T> slideFromRight<T>({
    required Widget child,
    required LocalKey key,
    required BuildContext context,
    String? name,
  }) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return _fade(key: key, name: name, child: child);
    }
    return CupertinoPage<T>(key: key, name: name, child: child);
  }

  static Page<T> _fade<T>({
    required Widget child,
    required LocalKey key,
    String? name,
  }) => CustomTransitionPage<T>(
    key: key,
    name: name,
    transitionDuration: AppMotion.modalFade,
    reverseTransitionDuration: AppMotion.modalFade,
    child: child,
    transitionsBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );

  static Page<T> slideFromLeft<T>({
    required Widget child,
    required LocalKey key,
    required BuildContext context,
    String? name,
  }) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return _fade(key: key, name: name, child: child);
    }
    return CustomTransitionPage<T>(
      key: key,
      name: name,
      transitionDuration: AppMotion.pageSlide,
      reverseTransitionDuration: AppMotion.pageSlide,
      child: child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return SlideTransition(
          position: Tween(begin: Offset.zero, end: const Offset(-1 / 3, 0))
              .animate(
                CurvedAnimation(
                  parent: secondaryAnimation,
                  curve: Curves.linearToEaseOut,
                  reverseCurve: Curves.easeInToLinear,
                ),
              ),
          child: SlideTransition(
            position: Tween(begin: const Offset(-1, 0), end: Offset.zero)
                .animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.fastEaseInToSlowEaseOut,
                    reverseCurve: Curves.fastEaseInToSlowEaseOut.flipped,
                  ),
                ),
            child: child,
          ),
        );
      },
    );
  }
}
