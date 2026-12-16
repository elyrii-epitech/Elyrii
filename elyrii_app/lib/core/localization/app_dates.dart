import 'package:intl/intl.dart';

abstract final class AppDates {
  static final _formats = <(String, String), DateFormat>{};

  static String chatDay(
    DateTime instant,
    DateTime now, {
    bool history = false,
  }) {
    final date = instant.toLocal();
    final today = now.toLocal();
    DateTime day(DateTime local) =>
        DateTime.utc(local.year, local.month, local.day);
    final days = day(today).difference(day(date)).inDays;
    if (days == 0) return 'Aujourd’hui';
    if (days == 1) return 'Hier';
    if (!history) return '${date.day}/${date.month}/${date.year}';
    if (days > 1 && days < 7) return 'Il y a $days jours';
    return format(date, 'd MMMM');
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
