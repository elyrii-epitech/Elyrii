import '../../features/gamification/data/models/gamification_models.dart';

/// Local development session adapted from Lucas's studio. Its data never
/// reaches the backend or another account's preferences.
abstract final class DevSession {
  static const userId = 'demo-user';
  static const email = 'demo@elyrii.local';
  static const firstName = 'Invité';
  static int get completedChallengeCount => 0;
  static int get jardinLevel => 1;
  static int get totalPoints => 0;
  static const streakDays = 0;

  /// The synthetic stats payload of the demo session, relative to [now].
  /// `DemoApi` serves it and the dashboard's demo shortcut parses it, so
  /// both expose the same days without inventing server fields.
  static Map<String, dynamic> statsPayload({
    required DateTime now,
    int journalCount = 0,
    int moodLogsCount = 0,
    int completedChallengesCount = 0,
    int streak = 0,
    String? latestMood,
    int rangeDays = 30,
  }) {
    String dayOf(DateTime date) =>
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    return {
      'rangeDays': rangeDays,
      'streak': streak,
      'completedChallengesCount': completedChallengesCount,
      'totalPoints': completedChallengesCount * 50,
      'moodLogsCount': moodLogsCount,
      'moodTrend7Days': moodLogsCount > 0
          ? [
              {'day': dayOf(now), 'count': moodLogsCount},
            ]
          : <Map<String, dynamic>>[],
      'moodDistribution': moodLogsCount > 0 && latestMood != null
          ? [
              {'moodType': latestMood, 'count': moodLogsCount},
            ]
          : <Map<String, dynamic>>[],
      'activityTimeline': (moodLogsCount > 0 || journalCount > 0)
          ? [
              {
                'day': dayOf(now),
                'moodLogs': moodLogsCount,
                'journalEntries': journalCount,
              },
            ]
          : <Map<String, dynamic>>[],
    };
  }

  /// Starter local SYSTEM challenge templates available in a fresh demo session.
  static List<ChallengeTemplate> demoChallengeTemplates(DateTime now) => [
    ChallengeTemplate(
      id: 'demo-tpl-mood-1',
      title: 'Premier pas',
      description: 'Enregistre ton humeur une fois.',
      source: 'SYSTEM',
      rewardPoints: 50,
      conditions: const [
        {'type': 'mood_count', 'target': 1},
      ],
      aggregator: 'ALL',
      createdAt: now,
      updatedAt: now,
    ),
    ChallengeTemplate(
      id: 'demo-tpl-journal-1',
      title: 'Première page',
      description: 'Écris une première note dans ton journal.',
      source: 'SYSTEM',
      rewardPoints: 50,
      conditions: const [
        {'type': 'journal_count', 'target': 1},
      ],
      aggregator: 'ALL',
      createdAt: now,
      updatedAt: now,
    ),
    ChallengeTemplate(
      id: 'demo-tpl-mood-3',
      title: 'À l’écoute',
      description: 'Enregistre ton humeur 3 fois.',
      source: 'SYSTEM',
      rewardPoints: 75,
      conditions: const [
        {'type': 'mood_count', 'target': 3},
      ],
      aggregator: 'ALL',
      createdAt: now,
      updatedAt: now,
    ),
    ChallengeTemplate(
      id: 'demo-tpl-journal-2',
      title: 'Plume régulière',
      description: 'Écris 2 notes dans ton journal.',
      source: 'SYSTEM',
      rewardPoints: 75,
      conditions: const [
        {'type': 'journal_count', 'target': 2},
      ],
      aggregator: 'ALL',
      createdAt: now,
      updatedAt: now,
    ),
  ];

  /// Deterministic demo completion dates: one finished challenge per day,
  /// the most recent today, so the week parterre, the older unlocks and the
  /// calendar all agree without a server.
  static DateTime challengeCompletedAt(int index, DateTime now) =>
      now.subtract(Duration(days: index));
}
