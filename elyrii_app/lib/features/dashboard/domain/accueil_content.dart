import 'package:flutter/widgets.dart';
import 'package:material_symbols_icons/material_symbols_icons.dart';

import '../../../../core/theme/app_colors.dart';
import '../../gamification/data/models/gamification_models.dart';
import '../../journal/data/models/journal_entry_model.dart';
import '../data/accueil_activities.dart';
import '../data/models/dashboard_models.dart';
import '../presentation/mood_presentation.dart';
import 'civil_day.dart';

enum DayPart { morning, afternoon, evening }

/// Morning before noon, afternoon from noon through 17:59, evening from 18:00.
DayPart dayPartOf(DateTime local) {
  if (local.hour < 12) return DayPart.morning;
  if (local.hour < 18) return DayPart.afternoon;
  return DayPart.evening;
}

extension on DayPart {
  String get thisPart => switch (this) {
    DayPart.morning => 'ce matin',
    DayPart.afternoon => 'cet après-midi',
    DayPart.evening => 'ce soir',
  };
}

String _capitalize(String text) =>
    text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

String moodQuestion(DateTime now) =>
    'Comment te sens-tu ${dayPartOf(now).thisPart} ?';

/// The actual effect of a Home action, executed by the page.
sealed class AccueilAction {
  const AccueilAction();
}

final class OpenChat extends AccueilAction {
  const OpenChat();
}

final class Breathe extends AccueilAction {
  final Duration duration;
  const Breathe(this.duration);
}

final class WriteJournal extends AccueilAction {
  final String initialPrompt;
  const WriteJournal(this.initialPrompt);
}

final class ContactSomeone extends AccueilAction {
  const ContactSomeone();
}

final class CallHelp extends AccueilAction {
  const CallHelp();
}

final class OpenReviews extends AccueilAction {
  const OpenReviews();
}

class AccueilAnswerAction {
  final String label;
  final AccueilAction action;
  final bool filled;
  final IconData icon;

  const AccueilAnswerAction({
    required this.label,
    required this.action,
    required this.filled,
    required this.icon,
  });
}

class AccueilAnswer {
  final String title;
  final String? body;
  final List<AccueilAnswerAction> actions;
  final bool isSoftPink;
  final bool showsHelp;

  const AccueilAnswer({
    required this.title,
    this.body,
    required this.actions,
    this.isSoftPink = false,
    this.showsHelp = false,
  });
}

/// Help line shown only for the distressed mood.
const helpLine = 'Besoin d\'aide maintenant · 3114, gratuit, jour et nuit';

/// Suggested text for sharing a message with someone close.
const contactShareText = 'Je pensais à toi.';

AccueilAnswer answerForMood(MoodType? mood, DateTime now) {
  switch (mood) {
    case null:
      return const AccueilAnswer(title: 'Dis-moi comment tu vas.', actions: []);
    case MoodType.verySad:
      return const AccueilAnswer(
        title: 'Tu veux en parler ?',
        body: 'Tu peux discuter avec Elyrii ou essayer un exercice de respiration.',
        actions: [
          AccueilAnswerAction(
            label: 'Parler à Elyrii',
            action: OpenChat(),
            filled: true,
            icon: Symbols.chat_bubble_rounded,
          ),
          AccueilAnswerAction(
            label: 'Respirer 1 min',
            action: Breathe(Duration(minutes: 1)),
            filled: false,
            icon: Symbols.air_rounded,
          ),
        ],
        isSoftPink: true,
        showsHelp: true,
      );
    case MoodType.sad:
      return const AccueilAnswer(
        title: 'Merci de me le dire.',
        actions: [
          AccueilAnswerAction(
            label: 'Écrire 3 lignes',
            action: WriteJournal('Ce qui me préoccupe'),
            filled: true,
            icon: Symbols.edit_rounded,
          ),
          AccueilAnswerAction(
            label: 'En parler',
            action: OpenChat(),
            filled: false,
            icon: Symbols.chat_bubble_rounded,
          ),
        ],
        isSoftPink: true,
      );
    case MoodType.neutral:
      return const AccueilAnswer(
        title: 'Envie de faire une pause ?',
        body: 'Essaie un exercice de respiration de 2 min.',
        actions: [
          AccueilAnswerAction(
            label: 'Respirer 2 min',
            action: Breathe(Duration(minutes: 2)),
            filled: true,
            icon: Symbols.air_rounded,
          ),
        ],
      );
    case MoodType.happy:
      return const AccueilAnswer(
        title: 'Envie de noter ce qui va bien aujourd’hui ?',
        body: 'Note ce qui t’a marqué aujourd’hui.',
        actions: [
          AccueilAnswerAction(
            label: 'Noter un bon moment',
            action: WriteJournal(gratitudePrompt),
            filled: true,
            icon: Symbols.edit_rounded,
          ),
          AccueilAnswerAction(
            label: 'Respirer',
            action: Breathe(Duration(minutes: 2)),
            filled: false,
            icon: Symbols.air_rounded,
          ),
        ],
      );
    case MoodType.veryHappy:
      return const AccueilAnswer(
        title: 'Ça fait plaisir à lire.',
        body: 'Partage un peu de cette énergie avec quelqu’un.',
        actions: [
          AccueilAnswerAction(
            label: 'Écrire à un proche',
            action: ContactSomeone(),
            filled: true,
            icon: Symbols.favorite_rounded,
          ),
          AccueilAnswerAction(
            label: 'Écrire une note',
            action: WriteJournal(positiveDayPrompt),
            filled: false,
            icon: Symbols.edit_rounded,
          ),
        ],
      );
  }
}

/// Sections displayed below the mood. Support comes first for
/// distressed/vulnerable moods; social connection is hidden only for the
/// distressed mood. Follow-up and insight do not depend on mood.
class AccueilMoodLayout {
  final bool showsRituals;
  final bool showsRest;
  final bool showsSocial;

  const AccueilMoodLayout({
    required this.showsRituals,
    required this.showsRest,
    required this.showsSocial,
  });
}

AccueilMoodLayout layoutForMood(MoodType? mood) => switch (mood) {
  MoodType.verySad => const AccueilMoodLayout(
    showsRituals: true,
    showsRest: true,
    showsSocial: true,
  ),
  MoodType.sad => const AccueilMoodLayout(
    showsRituals: true,
    showsRest: true,
    showsSocial: true,
  ),
  _ => const AccueilMoodLayout(
    showsRituals: true,
    showsRest: false,
    showsSocial: true,
  ),
};

const restTitle = 'Besoin d’une pause ?';

class AccueilRitualInfo {
  final AccueilRitual ritual;
  final String title;
  final String pendingDetail;
  final IconData icon;
  final Color Function(bool isDark) color;

  const AccueilRitualInfo({
    required this.ritual,
    required this.title,
    required this.pendingDetail,
    required this.icon,
    required this.color,
  });
}

const gratitudePrompt = 'Un bon moment de ma journée';
const positiveMomentQuestion = 'Quel bon moment veux-tu garder ?';
const positiveDayPrompt = 'Ce qui va bien aujourd’hui';
const breathingRitualDuration = Duration(minutes: 2);

const ritualsTitle = 'Activités du jour';

const accueilRituals = [
  AccueilRitualInfo(
    ritual: AccueilRitual.breathe,
    title: 'Respirer 2 minutes',
    pendingDetail: '2 min · Respiration',
    icon: Symbols.air_rounded,
    color: AppColors.teal,
  ),
  AccueilRitualInfo(
    ritual: AccueilRitual.gratitude,
    title: 'Noter un bon moment',
    pendingDetail: '3 min · Journal',
    icon: Symbols.edit_rounded,
    color: AppColors.yellow,
  ),
  AccueilRitualInfo(
    ritual: AccueilRitual.walk,
    title: 'Marcher 10 minutes',
    pendingDetail: '10 min · Dehors',
    icon: Symbols.directions_walk_rounded,
    color: AppColors.green,
  ),
];

/// Completion time once done; ritual details otherwise.
String ritualDetail(AccueilRitualInfo info, DateTime? completedAt) {
  if (completedAt == null) return info.pendingDetail;
  final local = completedAt.toLocal();
  final hours = local.hour.toString().padLeft(2, '0');
  final minutes = local.minute.toString().padLeft(2, '0');
  return 'Fait à $hours:$minutes';
}

String ritualCounter(int done) => '$done sur ${accueilRituals.length}';

const socialTitle = 'Garder le contact';
const socialWeeklyGoal = 3;

const socialIdeas = [
  'Écris à quelqu\'un qui compte pour toi.',
  'Remercie quelqu\'un pour un geste de cette semaine.',
  'Prends des nouvelles d\'une personne.',
  'Propose un appel de cinq minutes à un proche.',
  'Partage un souvenir heureux avec quelqu\'un qui y était.',
];

String socialIdeaAt(int index) => socialIdeas[index % socialIdeas.length];

/// The goal is three steps; four remains an accurate measurement.
String socialCounter(int steps) =>
    '$steps actions sur $socialWeeklyGoal cette semaine';

class AccueilThread {
  final String entryId;
  final String preamble;
  final String quote;
  final String question;
  final ThreadAnswer? answer;

  const AccueilThread({
    required this.entryId,
    required this.preamble,
    required this.quote,
    required this.question,
    required this.answer,
  });
}

const threadQuestion = 'Comment tu te sens depuis ?';

String threadReplyLabel(ThreadReply reply) => switch (reply) {
  ThreadReply.ratherGood => 'Plutôt bien',
  ThreadReply.notGreat => 'Bof',
};

/// Elyrii's line after an answer; it does not claim to know the outcome of a
/// private event.
String threadReplyLine(ThreadReply reply) => switch (reply) {
  ThreadReply.ratherGood => 'Tant mieux.',
  ThreadReply.notGreat => 'On peut en parler.',
};

const _weekdayNames = [
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
];

/// Follow-up uses the most recent journal entry from the last three days,
/// regardless of Journal display order.
AccueilThread? projectThread({
  required List<JournalEntryModel> entries,
  required DateTime now,
  required AccueilActivitySnapshot activities,
}) {
  JournalEntryModel? latest;
  for (final entry in entries) {
    final age = now.difference(entry.createdAt);
    if (age.isNegative || age > const Duration(days: 3)) continue;
    if (latest == null || entry.createdAt.isAfter(latest.createdAt)) {
      latest = entry;
    }
  }
  if (latest == null) return null;
  final quote = _quoteOf(latest);
  if (quote == null) return null;
  return AccueilThread(
    entryId: latest.id,
    preamble: _relativePhrase(latest.createdAt, now),
    quote: quote,
    question: threadQuestion,
    answer: activities.threadAnswers[latest.id],
  );
}

String? _quoteOf(JournalEntryModel entry) {
  final title = entry.title.trim();
  if (title.isNotEmpty) return title;
  final content = entry.content?.trim() ?? '';
  if (content.isEmpty) return null;
  final end = RegExp(r'[.!?…]').firstMatch(content);
  return end == null ? content : content.substring(0, end.end);
}

String _relativePhrase(DateTime createdAt, DateTime now) {
  final local = createdAt.toLocal();
  final day = CivilDay.fromLocal(local);
  final today = CivilDay.fromLocal(now);
  final part = dayPartOf(local);
  final gap = day.daysUntil(today);
  if (gap == 0) return _capitalize(part.thisPart);
  if (gap == 1) {
    return switch (part) {
      DayPart.morning => 'Hier matin',
      DayPart.afternoon => 'Hier après-midi',
      DayPart.evening => 'Hier soir',
    };
  }
  return _capitalize(_weekdayNames[day.weekday - 1]);
}

enum CalendarCellState {
  presentWithMood,
  presentWithoutMood,
  absent,
  uncovered,
  future,
}

class CalendarCell {
  final CivilDay day;
  final CalendarCellState state;
  final MoodType? mood;
  final bool isToday;
  final int journalEntries;

  /// Rituals known on this device; null when the store has no knowledge of the
  /// day.
  final int? ritualsDone;

  const CalendarCell({
    required this.day,
    required this.state,
    required this.mood,
    required this.isToday,
    required this.journalEntries,
    required this.ritualsDone,
  });

  bool get isPresent =>
      state == CalendarCellState.presentWithMood ||
      state == CalendarCellState.presentWithoutMood;
}

class CalendarMonth {
  final CivilMonth month;

  /// Empty cells before the first day, with weeks starting on Monday.
  final int leadingBlanks;
  final List<CalendarCell> cells;
  final int presentDays;
  final int elapsedDays;

  const CalendarMonth({
    required this.month,
    required this.leadingBlanks,
    required this.cells,
    required this.presentDays,
    required this.elapsedDays,
  });
}

CalendarCellState _stateOf(
  CivilDay day, {
  required CivilDay today,
  required Map<CivilDay, ActivityTimelinePoint> history,
  required CalendarCoverage? coverage,
  required AccueilActivitySnapshot activities,
}) {
  if (day.isAfter(today)) return CalendarCellState.future;
  if (activities.moodDays.containsKey(day)) {
    return CalendarCellState.presentWithMood;
  }
  final point = history[day];
  if (point != null && (point.moodLogs > 0 || point.journalEntries > 0)) {
    return CalendarCellState.presentWithoutMood;
  }
  if (coverage != null && coverage.contains(day)) {
    return CalendarCellState.absent;
  }
  return CalendarCellState.uncovered;
}

CalendarMonth buildCalendarMonth({
  required CivilMonth month,
  required CivilDay today,
  required Map<CivilDay, ActivityTimelinePoint> history,
  required CalendarCoverage? coverage,
  required AccueilActivitySnapshot activities,
}) {
  final cells = [
    for (final day in month.days)
      CalendarCell(
        day: day,
        state: _stateOf(
          day,
          today: today,
          history: history,
          coverage: coverage,
          activities: activities,
        ),
        mood: activities.moodDays[day],
        isToday: day == today,
        journalEntries: history[day]?.journalEntries ?? 0,
        ritualsDone: activities.rituals[day]?.completedAt.length,
      ),
  ];
  return CalendarMonth(
    month: month,
    leadingBlanks: month.firstDay.weekday - 1,
    cells: cells,
    presentDays: cells.where((cell) => cell.isPresent).length,
    elapsedDays: cells.where((cell) => !cell.day.isAfter(today)).length,
  );
}

enum StreakDayState { done, missed, upcoming }

class StreakDay {
  final CivilDay day;
  final StreakDayState state;
  final bool isToday;

  const StreakDay({
    required this.day,
    required this.state,
    required this.isToday,
  });
}

/// Monday-to-Sunday week. Server streak days are completed; [todayCounted]
/// indicates whether today already contributes to the streak.
List<StreakDay> buildStreakWeek({
  required CivilDay today,
  required int currentStreak,
  bool todayCounted = true,
}) {
  final monday = AccueilActivities.mondayOf(today);
  final last = todayCounted ? today : today.addDays(-1);
  final first = last.addDays(-(currentStreak - 1));
  return [
    for (var offset = 0; offset < 7; offset++)
      () {
        final day = monday.addDays(offset);
        final inStreak =
            currentStreak > 0 && !day.isBefore(first) && !day.isAfter(last);
        final state = inStreak
            ? StreakDayState.done
            : day.isBefore(today)
            ? StreakDayState.missed
            : StreakDayState.upcoming;
        return StreakDay(day: day, state: state, isToday: day == today);
      }(),
  ];
}

class WeekFlower {
  final String challengeId;
  final String title;
  final CivilDay day;
  final MoodType? mood;

  const WeekFlower({
    required this.challengeId,
    required this.title,
    required this.day,
    required this.mood,
  });
}

class WeekFlowers {
  final CivilDay monday;

  /// Flowers grouped by weekday, with Monday numbered 1.
  final Map<int, List<WeekFlower>> byWeekday;
  final List<WeekFlower> all;

  const WeekFlowers({
    required this.monday,
    required this.byWeekday,
    required this.all,
  });
}

/// One dated flower per completed challenge, deduplicated by ID.
List<WeekFlower> buildGardenFlowers({
  required List<UserChallenge> completedChallenges,
  required AccueilActivitySnapshot activities,
  CivilDay? start,
  CivilDay? end,
}) {
  final seen = <String>{};
  final flowers = <WeekFlower>[];
  for (final challenge in completedChallenges) {
    final completedAt = challenge.completedAt;
    if (completedAt == null || !seen.add(challenge.id)) continue;
    final day = CivilDay.fromLocal(completedAt);
    if (start != null && day.isBefore(start) ||
        end != null && day.isAfter(end)) {
      continue;
    }
    flowers.add(
      WeekFlower(
        challengeId: challenge.id,
        title: challenge.displayTitle,
        day: day,
        mood: activities.moodDays[day],
      ),
    );
  }
  flowers.sort((a, b) => a.day.compareTo(b.day));
  return List.unmodifiable(flowers);
}

/// An undated challenge counts toward Garden, but not toward the week.
WeekFlowers buildWeekFlowers({
  required CivilDay today,
  required List<UserChallenge> completedChallenges,
  required AccueilActivitySnapshot activities,
}) {
  final monday = AccueilActivities.mondayOf(today);
  final sunday = monday.addDays(6);
  final all = buildGardenFlowers(
    completedChallenges: completedChallenges,
    activities: activities,
    start: monday,
    end: sunday,
  );
  return WeekFlowers(
    monday: monday,
    byWeekday: {
      for (var weekday = 1; weekday <= 7; weekday++)
        weekday: [
          for (final flower in all)
            if (flower.day.weekday == weekday) flower,
        ],
    },
    all: List.unmodifiable(all),
  );
}

class AccueilInsight {
  final String title;
  final String sentence;
  final int journalMoodDays;
  final int otherMoodDays;

  const AccueilInsight({
    required this.title,
    required this.sentence,
    required this.journalMoodDays,
    required this.otherMoodDays,
  });
}

const _insightMinimumDays = 5;
const _insightMinimumGap = 0.5;

/// Association rather than causation: average ordinal mood on writing days
/// versus non-writing days within the covered range. Absent with fewer than
/// five days per group or a difference below half a level.
AccueilInsight? deriveInsight({
  required Map<CivilDay, ActivityTimelinePoint> history,
  required CalendarCoverage? coverage,
  required AccueilActivitySnapshot activities,
}) {
  if (coverage == null) return null;
  final withJournal = <int>[];
  final without = <int>[];
  for (final entry in activities.moodDays.entries) {
    if (!coverage.contains(entry.key)) continue;
    final wrote = (history[entry.key]?.journalEntries ?? 0) > 0;
    (wrote ? withJournal : without).add(entry.value.index);
  }
  if (withJournal.length < _insightMinimumDays ||
      without.length < _insightMinimumDays) {
    return null;
  }
  double mean(List<int> values) =>
      values.reduce((a, b) => a + b) / values.length;
  if (mean(withJournal) - mean(without) < _insightMinimumGap) return null;
  return AccueilInsight(
    title: 'Humeur et journal',
    sentence: 'Sur cette période, tu as noté de meilleures humeurs les jours où tu as écrit.',
    journalMoodDays: withJournal.length,
    otherMoodDays: without.length,
  );
}
