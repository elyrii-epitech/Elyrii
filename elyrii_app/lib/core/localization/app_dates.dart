import 'package:intl/intl.dart';

abstract final class AppDates {
  static String format(DateTime date, String pattern, {String locale = 'fr'}) {
    String numericDate() =>
        "${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}";
    try {
      return DateFormat(pattern, locale).format(date);
    } on Exception {
      return numericDate();
    } on ArgumentError {
      return numericDate();
    }
  }
}
