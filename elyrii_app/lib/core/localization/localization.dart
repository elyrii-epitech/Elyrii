import 'package:flutter/widgets.dart';

import 'app_dates.dart';
import 'generated/app_localizations.dart';

export 'generated/app_localizations.dart' show AppLocalizations;

Locale appLocale(String? language) {
  final code = language?.trim().toLowerCase().split(RegExp('[-_]')).first;
  return AppLocalizations.supportedLocales.firstWhere(
    (locale) => locale.languageCode == code,
    orElse: () => const Locale('fr'),
  );
}

extension AppLocalizationContext on BuildContext {
  // Isolated widgets can be hosted without the application delegate.
  AppLocalizations get l10n =>
      AppLocalizations.of(this) ?? lookupAppLocalizations(const Locale('fr'));
}

extension LocalizedDates on AppLocalizations {
  String dayMonth(DateTime date) =>
      AppDates.format(date, 'd MMMM', locale: localeName);
  String fullDate(DateTime date) =>
      AppDates.format(date, 'd MMMM yyyy', locale: localeName);
}
