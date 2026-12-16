import '../../../../core/data/json_contract.dart';

class ChallengeTemplate {
  final String id;
  final String title;
  final String? description;
  final String source;
  final int rewardPoints;
  final Object? conditions;
  final String aggregator;
  final Object? constraints;
  final DateTime createdAt;
  final DateTime updatedAt;

  ChallengeTemplate({
    required this.id,
    required this.title,
    this.description,
    required this.source,
    required this.rewardPoints,
    Object? conditions,
    required this.aggregator,
    Object? constraints,
    required this.createdAt,
    required this.updatedAt,
  }) : conditions = freezeJson(conditions),
       constraints = freezeJson(constraints);

  factory ChallengeTemplate.fromJson(Map<String, dynamic> json) {
    return ChallengeTemplate(
      id: requiredJsonString(json['id'], 'id'),
      title: json['title'] as String? ?? '',
      description: json['description'] as String?,
      source: json['source'] as String? ?? 'SYSTEM',
      rewardPoints: _parseInt(json['rewardPoints'] ?? json['reward_points']),
      conditions: json['conditions'],
      aggregator: json['aggregator'] as String? ?? 'ALL',
      constraints: json['constraints'],
      createdAt: requiredJsonDate(
        json['createdAt'] ?? json['created_at'],
        'createdAt',
      ),
      updatedAt: requiredJsonDate(
        json['updatedAt'] ?? json['updated_at'],
        'updatedAt',
      ),
    );
  }

  static int _parseInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 50;
    return 50;
  }
}

class UserChallenge {
  final String id;
  final String userId;
  final String challengeId;
  final String status;
  final Object? progress;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? completedAt;
  final ChallengeTemplate? template;

  UserChallenge({
    required this.id,
    required this.userId,
    required this.challengeId,
    required this.status,
    Object? progress,
    required this.createdAt,
    required this.updatedAt,
    this.completedAt,
    this.template,
  }) : progress = freezeJson(progress);

  factory UserChallenge.fromJson(Map<String, dynamic> json) {
    ChallengeTemplate? tpl;
    if (json['challenge'] is Map<String, dynamic>) {
      tpl = ChallengeTemplate.fromJson(
        json['challenge'] as Map<String, dynamic>,
      );
    }
    return UserChallenge(
      id: requiredJsonString(json['id'], 'id'),
      userId: requiredJsonString(json['userId'] ?? json['user_id'], 'userId'),
      challengeId: requiredJsonString(
        json['challengeId'] ?? json['challenge_id'],
        'challengeId',
      ),
      status: json['status'] as String? ?? 'PENDING',
      progress: json['progress'],
      createdAt: requiredJsonDate(
        json['createdAt'] ?? json['created_at'],
        'createdAt',
      ),
      updatedAt: requiredJsonDate(
        json['updatedAt'] ?? json['updated_at'],
        'updatedAt',
      ),
      completedAt: json['completedAt'] != null || json['completed_at'] != null
          ? requiredJsonDate(
              json['completedAt'] ?? json['completed_at'],
              'completedAt',
            )
          : null,
      template: tpl,
    );
  }

  String get displayTitle => template?.title ?? 'Défi';
  String get displayDescription => template?.description ?? '';

  bool get isActive => status == 'ACTIVE';
  bool get isCompleted => status == 'COMPLETED';
  late final _conditions = _readProgress(progress);

  static List<_ConditionProgress> _readProgress(Object? raw) {
    if (raw is! Map) return const [];
    return [
      for (final value in raw.values)
        if (value is Map) _ConditionProgress(value),
    ];
  }

  bool get isReadyToComplete {
    if (!isActive || _conditions.isEmpty) return false;
    if (template?.aggregator == 'ANY') {
      return _conditions.any((item) => item.done);
    }
    final expected = template?.conditions;
    if (expected is List && expected.length > _conditions.length) return false;
    return _conditions.every((item) => item.done);
  }

  double get progressFraction {
    if (isCompleted) return 1;
    if (_conditions.isEmpty) return 0;
    final fractions = _conditions.map((item) => item.fraction);
    if (template?.aggregator == 'ANY') {
      return fractions.reduce((a, b) => a > b ? a : b);
    }
    return fractions.reduce((a, b) => a + b) / _conditions.length;
  }

  String get progressText {
    if (_conditions.isEmpty) return '';
    if (_conditions.length == 1) {
      final item = _conditions.single;
      return '${item.current} / ${item.target}';
    }
    final completed = _conditions.where((item) => item.done).length;
    return '$completed / ${_conditions.length}';
  }
}

class _ConditionProgress {
  final num current;
  final num target;
  final bool? _confirmed;

  _ConditionProgress(Map value)
    : current = value['current'] is num ? value['current'] : 0,
      target = value['target'] is num ? value['target'] : 0,
      _confirmed = value['completed'] is bool ? value['completed'] : null;

  bool get done => _confirmed ?? (target > 0 && current >= target);
  double get fraction => done
      ? 1
      : target > 0
      ? (current / target).clamp(0.0, 1.0)
      : 0;
}
