import 'package:flutter/material.dart';

import '../theme/app_dimensions.dart';
import 'pressable.dart';

class AccessibleAction extends StatelessWidget {
  const AccessibleAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.onLongPress,
    this.borderRadius = const BorderRadius.all(
      Radius.circular(AppDimensions.radius12),
    ),
    this.selected,
    this.value,
    this.hint,
    this.excludeChildSemantics = false,
    this.liveRegion = false,
    required this.child,
  });

  final String? label;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final BorderRadius borderRadius;
  final Widget child;
  final bool? selected;
  final String? value;
  final String? hint;
  final bool excludeChildSemantics;
  final bool liveRegion;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    onLongPress: onLongPress,
    label: label,
    selected: selected,
    value: value,
    hint: hint,
    liveRegion: liveRegion,
    excludeChildSemantics: excludeChildSemantics,
    pressedScale: .97,
    duration: const Duration(milliseconds: 150),
    curve: Curves.easeOutCubic,
    builder: (focused) => DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: focused
            ? [
                BoxShadow(
                  blurStyle: BlurStyle.outer,
                  color: Theme.of(context).colorScheme.onSurface,
                  spreadRadius: 4,
                ),
                BoxShadow(
                  blurStyle: BlurStyle.outer,
                  color: Theme.of(context).colorScheme.surface,
                  spreadRadius: 2,
                ),
              ]
            : null,
        border: focused
            ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2)
            : null,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: child,
      ),
    ),
  );
}
