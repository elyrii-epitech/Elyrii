import 'package:flutter/material.dart';

enum BreathAction { expand, hold, contract }

class BreathPhase {
  const BreathPhase(this.seconds, this.label, this.action);
  final int seconds;
  final String label;
  final BreathAction action;

  IconData get icon {
    switch (action) {
      case BreathAction.expand:
        return Icons.arrow_outward_rounded;
      case BreathAction.contract:
        return Icons.arrow_downward_rounded;
      case BreathAction.hold:
        return Icons.pause_rounded;
    }
  }
}

enum BreathingType {
  relaxation478(
    'Respiration 4-7-8',
    [
      BreathPhase(4, 'Inspire', BreathAction.expand),
      BreathPhase(7, 'Retiens', BreathAction.hold),
      BreathPhase(8, 'Expire', BreathAction.contract),
    ],
    'Quatre cycles guidés, puis un retour au souffle naturel.',
    'Dr. Andrew Weil',
    Icons.nights_stay_rounded,
    Color(0xFF7E6AD8),
  ),

  carree(
    'Respiration carrée',
    [
      BreathPhase(4, 'Inspire', BreathAction.expand),
      BreathPhase(4, 'Retiens', BreathAction.hold),
      BreathPhase(4, 'Expire', BreathAction.contract),
      BreathPhase(4, 'Retiens', BreathAction.hold),
    ],
    'Équilibrante, utilisée pour la concentration.',
    'Respiration rythmée avec rétentions',
    Icons.crop_square_rounded,
    Color(0xFFA8D5BA),
  ),

  coherence(
    'Cohérence cardiaque',
    [
      BreathPhase(5, 'Inspire', BreathAction.expand),
      BreathPhase(5, 'Expire', BreathAction.contract),
    ],
    'Un rythme régulier de six respirations par minute.',
    '6 respirations/min · rythme 5–5',
    Icons.favorite_rounded,
    Color(0xFFFFB5A8),
  ),

  diaphragmatique(
    'Respiration diaphragmatique',
    [
      BreathPhase(4, 'Inspire', BreathAction.expand),
      BreathPhase(6, 'Expire', BreathAction.contract),
    ],
    'Observe le mouvement du ventre, sans forcer le souffle.',
    'Respiration ventrale · repère 4–6',
    Icons.air_rounded,
    Color(0xFF93B8DA),
  ),

  ujjayi(
    'Respiration Ujjayi',
    [
      BreathPhase(6, 'Inspire', BreathAction.expand),
      BreathPhase(6, 'Expire', BreathAction.contract),
    ],
    'Un souffle doux et sonore, inspiré du yoga.',
    'Pranayama · repère 6–6',
    Icons.waves_rounded,
    Color(0xFFFDD876),
  ),

  facile(
    'Respiration douce',
    [
      BreathPhase(3, 'Inspire', BreathAction.expand),
      BreathPhase(3, 'Expire', BreathAction.contract),
    ],
    'Un repère court pour découvrir le guidage, sans rétention.',
    'Adaptation douce · rythme 3–3',
    Icons.spa_rounded,
    Color(0xFFA8D5BA),
  ),

  expirationLongue(
    'Expiration prolongée',
    [
      BreathPhase(4, 'Inspire', BreathAction.expand),
      BreathPhase(6, 'Expire', BreathAction.contract),
    ],
    'Laisse un peu plus de place à l’expiration, sans forcer.',
    'Repère 4–6 · sans rétention',
    Icons.air_rounded,
    Color(0xFF93B8DA),
  );

  const BreathingType(
    this.label,
    this.phases,
    this.description,
    this.origin,
    this.icon,
    this.color,
  );

  final String label;
  final List<BreathPhase> phases;
  final String description;
  final String origin;
  final IconData icon;
  final Color color;

  int get cycleDuration => phases.fold(0, (prev, p) => prev + p.seconds);
}
