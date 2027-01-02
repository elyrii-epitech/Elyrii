import 'package:flutter/widgets.dart' show Locale;
import 'package:intl/intl.dart';

import 'generated/app_localizations.dart';

abstract final class AppDates {
  static final _formats = <(String, String), DateFormat>{};

  static String chatDay(
    DateTime instant,
    DateTime now, {
    bool history = false,
    AppLocalizations? strings,
  }) {
    final l10n = strings ?? lookupAppLocalizations(const Locale('fr'));
    final date = instant.toLocal();
    final today = now.toLocal();
    DateTime day(DateTime local) =>
        DateTime.utc(local.year, local.month, local.day);
    final days = day(today).difference(day(date)).inDays;
    if (days == 0) return l10n.today;
    if (days == 1) return l10n.yesterday;
    if (!history) return '${date.day}/${date.month}/${date.year}';
    if (days > 1 && days < 7) return l10n.daysAgo(days);
    return format(date, 'd MMMM', locale: l10n.localeName);
  }

  static String format(DateTime date, String pattern, {String locale = 'fr'}) {
    String numericDate() =>
        "${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}";
    try {
      final formatter = _formats[(pattern, locale)] ??= DateFormat(
        pattern,
        locale,
      );
      return formatter.format(date);
    } on Exception {
      return numericDate();
    } on ArgumentError {
      return numericDate();
    }
  }
}
