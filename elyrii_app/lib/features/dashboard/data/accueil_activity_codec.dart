part of 'accueil_activities.dart';

class _Facts {
  final Map<CivilDay, RitualDay> rituals = {};
  final Map<CivilDay, SocialWeek> socialWeeks = {};
  final Map<String, ThreadAnswer> threadAnswers = {};
  final Map<CivilDay, MoodType> moodDays = {};
  MascotDecor decor = MascotDecor.arches;
  final Set<AccueilRitual> addedRituals = {};
  JournalQuestionPick? journalQuestion;

  _Facts();

  _Facts.of(AccueilActivitySnapshot snapshot) {
    for (final entry in snapshot.rituals.entries) {
      rituals[entry.key] = RitualDay(
        day: entry.value.day,
        completedAt: Map.of(entry.value.completedAt),
      );
    }
    for (final entry in snapshot.socialWeeks.entries) {
      socialWeeks[entry.key] = SocialWeek(
        monday: entry.value.monday,
        ideaIndex: entry.value.ideaIndex,
        completedAt: Map.of(entry.value.completedAt),
      );
    }
    threadAnswers.addAll(snapshot.threadAnswers);
    moodDays.addAll(snapshot.moodDays);
    decor = snapshot.decor;
    addedRituals.addAll(snapshot.addedRituals);
    journalQuestion = snapshot.journalQuestion;
  }

  AccueilActivitySnapshot snapshot({bool isWriting = false, String? error}) =>
      AccueilActivitySnapshot(
        rituals: rituals,
        socialWeeks: socialWeeks,
        threadAnswers: threadAnswers,
        moodDays: moodDays,
        decor: decor,
        addedRituals: addedRituals,
        journalQuestion: journalQuestion,
        isWriting: isWriting,
        error: error,
      );
}

_Facts _parseFacts(Map<String, dynamic> document) {
  final facts = _Facts()
    ..rituals.addAll(_parseRituals(document['ritualDays']))
    ..socialWeeks.addAll(_parseSocialWeeks(document['socialWeeks']))
    ..threadAnswers.addAll(_parseThreadAnswers(document['threadAnswers']))
    ..moodDays.addAll(_parseMoodDays(document['moodDays']))
    ..decor = AccueilActivities.parseDecor(document['decor'])
    ..journalQuestion = _parseJournalQuestion(document['journalQuestion']);
  final added = document['addedRituals'];
  if (added is List) {
    facts.addedRituals.addAll(
      AccueilRitual.values.where((ritual) => added.contains(ritual.name)),
    );
  }
  return facts;
}

Map<CivilDay, RitualDay> _parseRituals(dynamic raw) {
  final days = <CivilDay, RitualDay>{};
  if (raw is! Map) return days;
  for (final entry in raw.entries) {
    final day = CivilDay.tryParse(entry.key as String? ?? '');
    final value = entry.value;
    if (day == null || value is! Map) continue;
    final completedAt = <AccueilRitual, DateTime>{};
    for (final done in value.entries) {
      final ritual = AccueilRitual.values
          .where((ritual) => ritual.name == done.key)
          .firstOrNull;
      final at = DateTime.tryParse(done.value as String? ?? '');
      if (ritual != null && at != null) completedAt[ritual] = at.toUtc();
    }
    days[day] = RitualDay(day: day, completedAt: completedAt);
  }
  return days;
}

Map<CivilDay, SocialWeek> _parseSocialWeeks(dynamic raw) {
  final weeks = <CivilDay, SocialWeek>{};
  if (raw is! Map) return weeks;
  for (final entry in raw.entries) {
    final monday = CivilDay.tryParse(entry.key as String? ?? '');
    final value = entry.value;
    if (monday == null || value is! Map) continue;
    final completedAt = <CivilDay, DateTime>{};
    final rawDone = value['completedAt'];
    if (rawDone is Map) {
      for (final done in rawDone.entries) {
        final day = CivilDay.tryParse(done.key as String? ?? '');
        final at = DateTime.tryParse(done.value as String? ?? '');
        if (day != null && at != null) completedAt[day] = at.toUtc();
      }
    }
    weeks[monday] = SocialWeek(
      monday: monday,
      ideaIndex: value['ideaIndex'] as int? ?? 0,
      completedAt: completedAt,
    );
  }
  return weeks;
}

Map<String, ThreadAnswer> _parseThreadAnswers(dynamic raw) {
  final answers = <String, ThreadAnswer>{};
  if (raw is! Map) return answers;
  for (final entry in raw.entries) {
    final value = entry.value;
    if (value is! Map) continue;
    final reply = ThreadReply.values
        .where((reply) => reply.name == value['reply'])
        .firstOrNull;
    final at = DateTime.tryParse(value['answeredAt'] as String? ?? '');
    if (reply == null || at == null) continue;
    answers[entry.key as String] = ThreadAnswer(
      entryId: entry.key as String,
      reply: reply,
      answeredAt: at.toUtc(),
    );
  }
  return answers;
}

Map<CivilDay, MoodType> _parseMoodDays(dynamic raw) {
  final moods = <CivilDay, MoodType>{};
  if (raw is! Map) return moods;
  for (final entry in raw.entries) {
    final day = CivilDay.tryParse(entry.key as String? ?? '');
    final mood = MoodType.values
        .where((mood) => mood.name == entry.value)
        .firstOrNull;
    if (day != null && mood != null) moods[day] = mood;
  }
  return moods;
}

JournalQuestionPick? _parseJournalQuestion(dynamic raw) {
  if (raw is! Map) return null;
  final day = CivilDay.tryParse(raw['day'] as String? ?? '');
  final index = raw['index'];
  if (day == null || index is! int || index < 0) return null;
  return JournalQuestionPick(day: day, index: index);
}

Map<String, dynamic> _document(_Facts facts, String owner) {
  return {
    'version': AccueilActivities._documentVersion,
    'owner': owner,
    'ritualDays': {
      for (final entry in facts.rituals.entries)
        entry.key.isoDate: {
          for (final done in entry.value.completedAt.entries)
            done.key.name: done.value.toIso8601String(),
        },
    },
    'socialWeeks': {
      for (final entry in facts.socialWeeks.entries)
        entry.key.isoDate: {
          'ideaIndex': entry.value.ideaIndex,
          'completedAt': {
            for (final done in entry.value.completedAt.entries)
              done.key.isoDate: done.value.toIso8601String(),
          },
        },
    },
    'threadAnswers': {
      for (final entry in facts.threadAnswers.entries)
        entry.key: {
          'reply': entry.value.reply.name,
          'answeredAt': entry.value.answeredAt.toIso8601String(),
        },
    },
    'moodDays': {
      for (final entry in facts.moodDays.entries)
        entry.key.isoDate: entry.value.name,
    },
    'decor': facts.decor.name,
    'addedRituals': facts.addedRituals.map((ritual) => ritual.name).toList(),
    'journalQuestion': facts.journalQuestion == null
        ? null
        : {
            'day': facts.journalQuestion!.day.isoDate,
            'index': facts.journalQuestion!.index,
          },
  };
}
