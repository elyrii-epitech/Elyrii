import '../../../core/config/dev_session.dart';
import 'models/gamification_models.dart';

class DemoChallenges {
  DemoChallenges({required this._now, this._moods, this._notes});

  final DateTime Function() _now;
  final int Function()? _moods;
  final int Function()? _notes;
  final _started = <String, ({DateTime at, int baseline})>{};
  final _completed = <UserChallenge>[];
  late final _ideas = [
    (
      count: _moods,
      id: 'demo-tpl-mood-1',
      title: 'Premier pas',
      description: 'Enregistre ton humeur une fois.',
      goal: 1,
    ),
    (
      count: _notes,
      id: 'demo-tpl-journal-1',
      title: 'Première page',
      description: 'Écris une première note dans ton journal.',
      goal: 1,
    ),
    (
      count: _moods,
      id: 'demo-tpl-mood-3',
      title: 'À l’écoute',
      description: 'Enregistre ton humeur 3 fois.',
      goal: 3,
    ),
    (
      count: _notes,
      id: 'demo-tpl-journal-2',
      title: 'Plume régulière',
      description: 'Écris 2 notes dans ton journal.',
      goal: 2,
    ),
  ];
  late final _templates = {
    for (final idea in _ideas)
      idea.id: (
        count: idea.count,
        goal: idea.goal,
        template: ChallengeTemplate(
          id: idea.id,
          title: idea.title,
          description: idea.description,
          source: 'SYSTEM',
          rewardPoints: idea.goal == 1 ? 50 : 75,
          aggregator: 'ALL',
          createdAt: _now(),
          updatedAt: _now(),
        ),
      ),
  };

  List<ChallengeTemplate> get available => List.unmodifiable([
    for (final item in _templates.values)
      if (!_started.containsKey(item.template.id)) item.template,
  ]);
  List<UserChallenge> get completed => List.unmodifiable(_completed);
  List<UserChallenge> get active => List.unmodifiable([
    for (final item in _templates.values)
      if (_started.containsKey(item.template.id) &&
          !_completed.any((done) => done.challengeId == item.template.id))
        _assignment(item.template, item.goal),
  ]);

  int _count(String id) => _templates[id]?.count?.call() ?? 0;

  bool start(String id) {
    if (!_templates.containsKey(id) || _started.containsKey(id)) return false;
    _started[id] = (at: _now(), baseline: _count(id));
    return true;
  }

  bool complete(String id) {
    final item = active.where((item) => item.id == id).firstOrNull;
    if (item == null || !item.isReadyToComplete) return false;
    final now = _now();
    _completed.add(
      UserChallenge(
        id: item.id,
        userId: item.userId,
        challengeId: item.challengeId,
        status: 'COMPLETED',
        progress: item.progress,
        createdAt: item.createdAt,
        updatedAt: now,
        completedAt: now,
        template: item.template,
      ),
    );
    return true;
  }

  UserChallenge _assignment(ChallengeTemplate item, int goal) {
    final start = _started[item.id]!;
    final count = (_count(item.id) - start.baseline).clamp(0, goal);
    return UserChallenge(
      id: 'demo-active-${item.id}',
      userId: DevSession.userId,
      challengeId: item.id,
      status: 'ACTIVE',
      progress: {
        'condition_0': {
          'current': count,
          'target': goal,
          'completed': count >= goal,
        },
      },
      createdAt: start.at,
      updatedAt: _now(),
      template: item,
    );
  }
}
