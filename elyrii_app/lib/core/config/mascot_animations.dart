import 'package:flutter/foundation.dart';

enum MascotAnimationMode { loop, once, hold }

@immutable
class MascotAnimation {
  final String clipName;
  final MascotAnimationMode mode;
  final Duration duration;
  const MascotAnimation({
    required this.clipName,
    required this.mode,
    required this.duration,
  });

  @override
  bool operator ==(Object other) =>
      other is MascotAnimation && other.clipName == clipName;

  @override
  int get hashCode => clipName.hashCode;
}

abstract final class MascotAnimations {
  static const idle = MascotAnimation(
    clipName: 'idle',
    mode: MascotAnimationMode.loop,
    duration: Duration(milliseconds: 12000),
  );

  static const greet = MascotAnimation(
    clipName: 'greet',
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 3200),
  );

  static const attentive = MascotAnimation(
    clipName: 'attentive',
    mode: MascotAnimationMode.loop,
    duration: Duration(milliseconds: 6400),
  );

  static const thinking = MascotAnimation(
    clipName: 'thinking',
    mode: MascotAnimationMode.loop,
    duration: Duration(milliseconds: 4400),
  );

  static const celebrate = MascotAnimation(
    clipName: 'celebrate',
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 3400),
  );

  static const breathe = MascotAnimation(
    clipName: 'breathe',
    mode: MascotAnimationMode.loop,
    duration: Duration(milliseconds: 2000),
  );

  static const curious = MascotAnimation(
    clipName: 'curious',
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 7200),
  );

  static const cozy = MascotAnimation(
    clipName: 'cozy',
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 8000),
  );

  static const acknowledge = MascotAnimation(
    clipName: 'acknowledge',
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 2600),
  );

  static const reassure = MascotAnimation(
    clipName: 'reassure',
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 4800),
  );

  static const delight = MascotAnimation(
    clipName: 'delight',
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 3600),
  );

  static const nuzzle = MascotAnimation(
    clipName: 'nuzzle',
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 4000),
  );

  static const proud = MascotAnimation(
    clipName: 'proud',
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 3800),
  );

  static const stretch = MascotAnimation(
    clipName: 'stretch',
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 5600),
  );

  static const settle = MascotAnimation(
    clipName: 'settle',
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 5200),
  );

  static const invite = MascotAnimation(
    clipName: 'invite',
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 3400),
  );

  static const holdPose = MascotAnimation(
    clipName: '',
    mode: MascotAnimationMode.hold,
    duration: Duration.zero,
  );
}
