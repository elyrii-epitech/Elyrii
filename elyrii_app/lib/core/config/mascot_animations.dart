import 'package:flutter/foundation.dart';

enum MascotAnimationMode { loop, once, hold }

@immutable
class MascotAnimation {
  final String clipName;
  final String label;
  final MascotAnimationMode mode;
  final Duration duration;
  const MascotAnimation({
    required this.clipName,
    required this.label,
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
    label: "Présence",
    mode: MascotAnimationMode.loop,
    duration: Duration(milliseconds: 12000),
  );

  static const greet = MascotAnimation(
    clipName: 'greet',
    label: "Bonjour !",
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 3200),
  );

  static const attentive = MascotAnimation(
    clipName: 'attentive',
    label: "Je t’écoute",
    mode: MascotAnimationMode.loop,
    duration: Duration(milliseconds: 6400),
  );

  static const thinking = MascotAnimation(
    clipName: 'thinking',
    label: "Je réfléchis",
    mode: MascotAnimationMode.loop,
    duration: Duration(milliseconds: 4400),
  );

  static const celebrate = MascotAnimation(
    clipName: 'celebrate',
    label: "Bravo !",
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 3400),
  );

  static const breathe = MascotAnimation(
    clipName: 'breathe',
    label: "Respirons",
    mode: MascotAnimationMode.loop,
    duration: Duration(milliseconds: 2000),
  );

  static const curious = MascotAnimation(
    clipName: 'curious',
    label: "Tiens, tiens…",
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 7200),
  );

  static const cozy = MascotAnimation(
    clipName: 'cozy',
    label: "Bien installé",
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 8000),
  );

  static const acknowledge = MascotAnimation(
    clipName: 'acknowledge',
    label: "Je suis là",
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 2600),
  );

  static const reassure = MascotAnimation(
    clipName: 'reassure',
    label: "À ton rythme",
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 4800),
  );

  static const delight = MascotAnimation(
    clipName: 'delight',
    label: "Petit bonheur",
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 3600),
  );

  static const nuzzle = MascotAnimation(
    clipName: 'nuzzle',
    label: "Un peu de douceur",
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 4000),
  );

  static const proud = MascotAnimation(
    clipName: 'proud',
    label: "Ça me va ?",
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 3800),
  );

  static const stretch = MascotAnimation(
    clipName: 'stretch',
    label: "Petite pause",
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 5600),
  );

  static const settle = MascotAnimation(
    clipName: 'settle',
    label: "Tout doucement",
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 5200),
  );

  static const invite = MascotAnimation(
    clipName: 'invite',
    label: "On y va ?",
    mode: MascotAnimationMode.once,
    duration: Duration(milliseconds: 3400),
  );

  static const holdPose = MascotAnimation(
    clipName: '',
    label: 'Pose tenue',
    mode: MascotAnimationMode.hold,
    duration: Duration.zero,
  );

  static const all = <MascotAnimation>[
    idle,
    greet,
    attentive,
    thinking,
    celebrate,
    breathe,
    curious,
    cozy,
    acknowledge,
    reassure,
    delight,
    nuzzle,
    proud,
    stretch,
    settle,
    invite,
  ];
}
