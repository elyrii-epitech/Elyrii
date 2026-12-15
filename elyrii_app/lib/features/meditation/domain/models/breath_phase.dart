enum BreathAction { expand, hold, contract }

class BreathPhase {
  const BreathPhase(this.seconds, this.label, this.action);
  final int seconds;
  final String label;
  final BreathAction action;
}

enum BreathingType {
  relaxation478([
    BreathPhase(4, 'Inspire', BreathAction.expand),
    BreathPhase(7, 'Retiens', BreathAction.hold),
    BreathPhase(8, 'Expire', BreathAction.contract),
  ]),

  carree([
    BreathPhase(4, 'Inspire', BreathAction.expand),
    BreathPhase(4, 'Retiens', BreathAction.hold),
    BreathPhase(4, 'Expire', BreathAction.contract),
    BreathPhase(4, 'Retiens', BreathAction.hold),
  ]),

  coherence([
    BreathPhase(5, 'Inspire', BreathAction.expand),
    BreathPhase(5, 'Expire', BreathAction.contract),
  ]),

  diaphragmatique([
    BreathPhase(4, 'Inspire', BreathAction.expand),
    BreathPhase(6, 'Expire', BreathAction.contract),
  ]),

  ujjayi([
    BreathPhase(6, 'Inspire', BreathAction.expand),
    BreathPhase(6, 'Expire', BreathAction.contract),
  ]),

  facile([
    BreathPhase(3, 'Inspire', BreathAction.expand),
    BreathPhase(3, 'Expire', BreathAction.contract),
  ]),

  expirationLongue([
    BreathPhase(4, 'Inspire', BreathAction.expand),
    BreathPhase(6, 'Expire', BreathAction.contract),
  ]);

  const BreathingType(this.phases);
  final List<BreathPhase> phases;

  int get cycleDuration => phases.fold(0, (prev, p) => prev + p.seconds);
}
