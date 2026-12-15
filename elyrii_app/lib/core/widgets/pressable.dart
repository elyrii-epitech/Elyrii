import 'package:flutter/material.dart';

import '../design_system/haptics/elyrii_haptics.dart';

class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onPressed,
    required this.label,
    required this.builder,
    required this.duration,
    required this.pressedScale,
    required this.curve,
    this.haptic = ElyriiHaptics.light,
    this.selected,
    this.value,
    this.hint,
    this.excludeChildSemantics = true,
    this.liveRegion = false,
  });

  final VoidCallback? onPressed;
  final String? label;
  final Widget Function(bool focused) builder;
  final Duration duration;
  final double pressedScale;
  final Curve curve;
  final VoidCallback haptic;
  final bool? selected;
  final String? value;
  final String? hint;
  final bool excludeChildSemantics;
  final bool liveRegion;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _pressed = false;
  bool _focused = false;

  void _activate() {
    final callback = widget.onPressed;
    if (callback == null) return;
    widget.haptic();
    callback();
  }

  void _setPressed(bool pressed) {
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  @override
  void didUpdateWidget(Pressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onPressed == null) _pressed = false;
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      container: widget.label != null || widget.excludeChildSemantics,
      excludeSemantics: widget.excludeChildSemantics,
      explicitChildNodes: widget.label != null && !widget.excludeChildSemantics,
      button: true,
      enabled: enabled,
      label: widget.label,
      selected: widget.selected,
      value: widget.value,
      hint: widget.hint,
      liveRegion: widget.liveRegion,
      onTap: enabled ? _activate : null,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => _activate(),
          ),
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
            onInvoke: (_) => _activate(),
          ),
        },
        child: GestureDetector(
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => _setPressed(true) : null,
          onTapUp: enabled ? (_) => _setPressed(false) : null,
          onTapCancel: enabled ? () => _setPressed(false) : null,
          onTap: enabled ? _activate : null,
          child: AnimatedScale(
            scale: _pressed && enabled && !reduceMotion
                ? widget.pressedScale
                : 1,
            duration: reduceMotion ? Duration.zero : widget.duration,
            curve: widget.curve,
            child: widget.builder(_focused && enabled),
          ),
        ),
      ),
    );
  }
}
