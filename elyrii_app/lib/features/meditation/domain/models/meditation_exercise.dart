import 'breath_phase.dart';

enum MeditationStep {
  sit,
  findBreath,
  followBreath(3),
  returnToBreath(2),
  finishBreathing,
  settle,
  legs(2),
  belly(2),
  chest(2),
  hands(2),
  face(2),
  finishScan,
  ground,
  listen(3),
  trackSound(2),
  listenAgain(2),
  finishListening,
  rest,
  kindSelf(3),
  kindOther(3),
  allow(2),
  finishKindness,
  anchor,
  recognize(2),
  human(2),
  support(3),
  finishSupport;

  const MeditationStep([this.weight = 1]);
  final int weight;
}

class MeditationExercise {
  const MeditationExercise({
    required this.id,
    required this.title,
    this.breathingType,
    this.steps = const [],
    this.practiceTip = 'Installe-toi confortablement et avance à ton rythme.',
  });

  final String id;
  final String title;
  final BreathingType? breathingType;
  final List<MeditationStep> steps;
  final String practiceTip;

  bool get isBreathing => breathingType != null;
}
