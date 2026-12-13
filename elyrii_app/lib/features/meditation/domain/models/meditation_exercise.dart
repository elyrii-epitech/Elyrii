import 'breath_phase.dart';

class MeditationStep {
  const MeditationStep(this.title, this.instruction, {this.weight = 1});
  final String title;
  final String instruction;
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
