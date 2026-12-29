import 'breath_phase.dart';
import 'meditation_exercise.dart';

class MeditationExercises {
  MeditationExercises._();

  static final List<MeditationExercise> all = List.unmodifiable([
    _breathing(BreathingType.facile, 'Découverte'),
    _breathing(BreathingType.coherence, 'Équilibre'),
    _breathing(BreathingType.expirationLongue, 'Ralentir'),
    _breathing(BreathingType.diaphragmatique, 'Ventre détendu'),
    _breathing(
      BreathingType.carree,
      'Focus',
      tip: 'Les rétentions restent confortables. Tu peux choisir une pratique sans rétention.',
    ),
    _breathing(
      BreathingType.relaxation478,
      'Pause 4–7–8',
      tip: 'Quatre cycles maximum par séance, suivis d’un temps de respiration libre. Les secondes sont un repère adapté pour Elyrii.',
    ),
    _breathing(
      BreathingType.ujjayi,
      'Souffle océan',
      tip: 'Le rythme 6–6 est une adaptation pour le guidage. Garde un souffle facile, sans serrer la gorge.',
    ),
    const MeditationExercise(
      id: 'mindful-breathing',
      title: 'Souffle conscient',
      steps: [
        MeditationStep.sit,
        MeditationStep.findBreath,
        MeditationStep.followBreath,
        MeditationStep.returnToBreath,
        MeditationStep.finishBreathing,
      ],
    ),
    const MeditationExercise(
      id: 'body-scan',
      title: 'Scan corporel',
      steps: [
        MeditationStep.settle,
        MeditationStep.legs,
        MeditationStep.belly,
        MeditationStep.chest,
        MeditationStep.hands,
        MeditationStep.face,
        MeditationStep.finishScan,
      ],
    ),
    const MeditationExercise(
      id: 'sound-awareness',
      title: 'Écoute des sons',
      steps: [
        MeditationStep.ground,
        MeditationStep.listen,
        MeditationStep.trackSound,
        MeditationStep.listenAgain,
        MeditationStep.finishListening,
      ],
    ),
    const MeditationExercise(
      id: 'loving-kindness',
      title: 'Bienveillance',
      steps: [
        MeditationStep.rest,
        MeditationStep.kindSelf,
        MeditationStep.kindOther,
        MeditationStep.allow,
        MeditationStep.finishKindness,
      ],
    ),
    const MeditationExercise(
      id: 'self-compassion',
      title: 'Auto-compassion',
      steps: [
        MeditationStep.anchor,
        MeditationStep.recognize,
        MeditationStep.human,
        MeditationStep.support,
        MeditationStep.finishSupport,
      ],
    ),
  ]);

  static MeditationExercise _breathing(
    BreathingType type,
    String title, {
    String tip = 'Le rythme est un repère : garde un souffle confortable, sans chercher à remplir les poumons au maximum.',
  }) => MeditationExercise(
    id: type.name,
    title: title,
    breathingType: type,
    practiceTip: tip,
  );

  static MeditationExercise forBreathingType(BreathingType type) =>
      all.firstWhere((exercise) => exercise.breathingType == type);
}
