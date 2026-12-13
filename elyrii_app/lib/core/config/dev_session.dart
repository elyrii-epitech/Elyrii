abstract final class DevSession {
  static const userId = 'demo-user';
  static const email = 'demo@elyrii.local';
  static const firstName = 'Invité';
  static Map<String, dynamic> statsPayload({
    required DateTime now,
    int journalCount = 0,
    int moodLogsCount = 0,
    int streak = 0,
    String? latestMood,
    int rangeDays = 30,
  }) {
    String dayOf(DateTime date) =>
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    return {
      'rangeDays': rangeDays,
      'streak': streak,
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
}
