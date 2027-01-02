import 'package:flutter/widgets.dart';

import '../../../core/config/mascot_themes.dart';
import '../../../core/localization/localization.dart';
import '../data/accueil_activities.dart';

extension LocalizedDecor on MascotDecor {
  String localizedName(BuildContext context) => switch (this) {
    MascotDecor.arches => context.l10n.arches,
    MascotDecor.hills => context.l10n.hills,
    MascotDecor.waves => context.l10n.waves,
    MascotDecor.clearing => context.l10n.clearing,
  };
}

extension LocalizedMascotTheme on MascotTheme {
  String localizedName(BuildContext context) => switch (id) {
    'nature' => context.l10n.themeNature,
    'halloween' => context.l10n.themeHalloween,
    'panda' => context.l10n.themePanda,
    'noel' => context.l10n.themeNoel,
    'cosmic' => context.l10n.themeCosmic,
    'ocean' => context.l10n.themeOcean,
    'zen' => context.l10n.themeZen,
    'sakura' => context.l10n.themeSakura,
    _ => name,
  };
}
