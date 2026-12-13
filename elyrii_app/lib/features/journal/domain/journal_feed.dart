import '../../dashboard/domain/civil_day.dart';
import '../../dashboard/domain/accueil_content.dart'
    show positiveMomentQuestion;
import '../../dashboard/presentation/mood_presentation.dart';
import '../data/models/journal_entry_model.dart';

const journalQuestions = [
  'Comment s’est passée ta journée ?',
  'Qu’est-ce qui t’a marqué aujourd’hui ?',
  'Qu’est-ce qui te préoccupe en ce moment ?',
  positiveMomentQuestion,
];

const journalPrompts = [
  'Comment s’est passée ta journée ?',
  'Qu’est-ce qui occupe tes pensées ?',
  'Qu’est-ce qui t’a marqué aujourd’hui ?',
  'De quoi as-tu envie pour la suite ?',
];

const journalFreePrompt = 'Écriture libre';

const journalFallbackTitle = 'Sans titre';

MoodType? parseJournalMood(String? raw) {
  final value = raw?.trim().toLowerCase();
  if (value == null || value.isEmpty) return null;
  for (final mood in MoodType.values) {
    if (mood.name.toLowerCase() == value || mood.label.toLowerCase() == value) {
      return mood;
    }
  }
  return switch (value) {
    'très triste' ||
    'tres triste' ||
    'éprouvé' ||
    'eprouve' => MoodType.verySad,
    'triste' || 'vulnérable' || 'vulnerable' => MoodType.sad,
    'neutre' || 'paisible' => MoodType.neutral,
    'joyeux' || 'content' || 'serein' => MoodType.happy,
    'très joyeux' ||
    'tres joyeux' ||
    'radieux' ||
    'rayonnant' => MoodType.veryHappy,
    _ => null,
  };
}

int journalWordCount(String text) {
  final trimmed = text.trim();
  return trimmed.isEmpty ? 0 : trimmed.split(RegExp(r'\s+')).length;
}

JournalEntryModel? journalMemory(
  List<JournalEntryModel> entries,
  CivilDay today,
) {
  final target = today.civilMonth.shifted(-1);
  final anchor = CivilDay(
    target.year,
    target.month,
    today.day.clamp(1, target.lastDay.day),
  );
  JournalEntryModel? best;
  var bestDistance = 8;
  for (final entry in entries) {
    final distance = anchor
        .daysUntil(CivilDay.fromLocal(entry.createdAt))
        .abs();
    if (distance < bestDistance) {
      best = entry;
      bestDistance = distance;
    }
  }
  return best;
}

List<JournalEntryModel> searchJournal(
  List<JournalEntryModel> entries, {
  String query = '',
  MoodType? mood,
  CivilMonth? month,
}) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty && mood == null && month == null) return entries;
  return [
    for (final entry in entries)
      if ((mood == null || parseJournalMood(entry.mood) == mood) &&
          (month == null ||
              CivilDay.fromLocal(entry.createdAt).civilMonth == month) &&
          (needle.isEmpty ||
              entry.title.toLowerCase().contains(needle) ||
              (entry.content ?? '').toLowerCase().contains(needle) ||
              (needle.contains(' ') &&
                  '${entry.title} ${entry.content ?? ''}'
                      .toLowerCase()
                      .contains(needle))))
        entry,
  ];
}

String journalExportText(
  List<JournalEntryModel> entries,
  String Function(DateTime) date, {
  List<Map<String, dynamic>> drafts = const [],
}) {
  final pages = [
    for (final entry in entries)
      '${date(entry.createdAt.toLocal())}\n${entry.title}\n\n${entry.content ?? ''}',
  ];
  for (final draft in drafts) {
    final data = draft['data'] as Map<String, dynamic>;
    final content = (data['content'] as String? ?? '').trim();
    if (content.isEmpty) continue;
    final title = (data['title'] as String? ?? '').trim();
    pages.add(
      'Brouillon\n${title.isEmpty ? journalFallbackTitle : title}\n\n$content',
    );
  }
  return pages.join('\n\n···\n\n');
}
