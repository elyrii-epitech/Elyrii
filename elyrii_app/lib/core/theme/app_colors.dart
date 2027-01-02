import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  static const Color primary = Color(0xFF6050A5);
  static const Color primaryLight = Color(0xFFEDE8FF);
  static const Color primaryDark = Color(0xFFA99AF0);
  static const Color secondary = Color(0xFFFFB5A8);
  static const Color secondaryLight = Color(0xFFFFE4DD);
  static const Color secondaryDark = Color(0xFFFFCCBF);
  static const Color accent = Color(0xFFA8D5BA);
  static const Color accentLight = Color(0xFFD4EFE0);
  static const Color accentDark = Color(0xFFC2E3D2);
  static const Color error = Color(0xFFA73550);
  static const Color errorLight = Color(0xFFF5CCCC);
  static const Color errorDark = Color(0xFFFFB4AB);

  static Color successText(bool isDark) =>
      isDark ? const Color(0xFF8DD5A8) : const Color(0xFF286B41);
  static Color errorText(bool isDark) => isDark ? errorDark : error;
  static Color primaryText(bool isDark) => isDark ? primaryDark : primary;

  static Color onTint(bool isDark) =>
      isDark ? const Color(0xFF1B1530) : Colors.white;

  static Color tintSoft(bool isDark) =>
      isDark ? const Color(0x29A99AF0) : const Color(0x1A6050A5);

  static const Color controlOutlineLight = Color(0xFF6B6481);
  static const Color controlOutlineDark = Color(0xFFA49DBB);
  static Color controlOutline(bool isDark) =>
      isDark ? controlOutlineDark : controlOutlineLight;

  static Color track(bool isDark) =>
      isDark ? const Color(0x3D767680) : const Color(0x1F767680);
  static const Color warning = Color(0xFFFFCFA8);
  static const Color warningLight = Color(0xFFFFE7D1);
  static const Color warningDark = Color(0xFFFFB888);
  static const Color orangeDark = Color(0xFFE76418);
  static const Color orangeLight = Color(0xFFE76418);
  static const Color greenDark = Color(0xFF43C97E);
  static const Color greenLight = Color(0xFF22A863);
  static const Color yellowDark = Color(0xFFFFC94D);
  static const Color yellowLight = Color(0xFFE8A800);
  static const Color tealDark = Color(0xFF3EC1E0);
  static const Color tealLight = Color(0xFF139CC4);
  static const Color pinkDark = Color(0xFFFF7A9C);
  static const Color pinkLight = Color(0xFFE5527A);
  static const Color violetDark = Color(0xFF8F7CF5);
  static const Color violetLight = Color(0xFF6E5BD8);

  static Color orange(bool isDark) => isDark ? orangeDark : orangeLight;
  static Color green(bool isDark) => isDark ? greenDark : greenLight;
  static Color yellow(bool isDark) => isDark ? yellowDark : yellowLight;
  static Color teal(bool isDark) => isDark ? tealDark : tealLight;
  static Color pink(bool isDark) => isDark ? pinkDark : pinkLight;
  static Color violet(bool isDark) => isDark ? violetDark : violetLight;

  static Color sectionBody(bool dark) =>
      dark ? const Color(0xFF15121F) : const Color(0xFFFAF8FD);
  static Color sectionSky(bool dark) =>
      dark ? const Color(0xFF1B1538) : const Color(0xFFE9E4FB);

  static Color gardenBorder(bool dark) =>
      dark ? const Color(0xFF399A68) : borderLight;
  static Color gardenGroup(bool dark) =>
      dark ? const Color(0xFF192D29) : surfaceLight;

  static Color helpInk(bool isDark) =>
      isDark ? pinkDark : const Color(0xFFBC4159);

  static Color journalPaper(bool dark) =>
      dark ? const Color(0xFF694661) : const Color(0xFF784E70);
  static Color journalToolInk(bool dark) =>
      dark ? const Color(0xFFF5E6F2) : Colors.white;

  static const Color journalSquareInk = Color(0xFF30263A);
  static Color journalTool(bool dark) =>
      dark ? const Color(0xFF39334E) : const Color(0xFFF2EFFA);
  static Color journalThread(bool dark) =>
      dark ? const Color(0xFF6C4C67) : const Color(0xFFCEB5C8);

  static Color journalAccent(bool dark) =>
      dark ? const Color(0xFFDAB4D2) : const Color(0xFF875677);
  static Color journalEntry(bool dark) =>
      dark ? const Color(0xFF2D2331) : const Color(0xFFF6EDF4);
  static Color journalEntryBorder(bool dark) =>
      dark ? const Color(0xFF503A53) : const Color(0xFFDAC4D6);
  static Color journalPrompt(bool dark) =>
      dark ? const Color(0xFF322538) : const Color(0xFFF0E3ED);
  static Color journalMark(bool dark) =>
      dark ? const Color(0xFF49334B) : const Color(0xFFEEDDE9);
  static Color journalToast(bool dark) =>
      dark ? const Color(0xFF302A40) : Colors.white;

  static Color profileAvatar(bool dark) =>
      dark ? const Color(0xFF29213E) : const Color(0xFFEDE9FD);
  static Color profileMoodCard(bool dark) =>
      dark ? const Color(0xFF252030) : const Color(0xFFEDE9FD);
  static Color profileCalmCard(bool dark) =>
      dark ? const Color(0xFF172D3A) : const Color(0xFFE0F5FA);
  static Color profileJournalCard(bool dark) =>
      dark ? const Color(0xFF342A26) : const Color(0xFFFFF4D6);
  static Color profileDanger(bool dark) =>
      dark ? const Color(0xFFF08BA0) : const Color(0xFFB03A55);
  static const Color profileToggle = Color(0xFF7C66F0);
  static Color profileToast(bool dark) =>
      dark ? const Color(0xFF3B3154) : Colors.white;

  static Color rose(bool dark) =>
      dark ? const Color(0xFFF08BA0) : const Color(0xFFC9506A);

  static const Color backgroundLight = Color(0xFFF3F2F8);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color cardLight = Color(0xFFECEAF3);
  static const Color textPrimaryLight = Color(0xFF1C1A24);
  static const Color textSecondaryLight = Color(0xFF4A4560);
  static const Color textTertiaryLight = Color(0xFF57516B);
  static const Color dividerLight = Color(0x171C1A24);
  static const Color borderLight = Color(0x0F1C1A24);
  static const Color shadowLight = Color(0x1A1E1A2B);
  static const Color backgroundDark = Color(0xFF0D0B13);
  static const Color surfaceDark = Color(0x0EFFFFFF);
  static const Color cardDark = Color(0x17FFFFFF);
  static const Color textPrimaryDark = Color(0xFFF4F2F8);
  static const Color textSecondaryDark = Color(0xFFC8C2DA);
  static const Color textTertiaryDark = Color(0xFFA49DBB);
  static const Color dividerDark = Color(0x14FFFFFF);
  static const Color borderDark = Color(0x12FFFFFF);
  static const Color shadowDark = Color(0x33000000);
  static const Color xpBar = Color(0xFFFDD876);
  static const Color meditationTeal = Color(0xFF177C91);
  static const Color meditationGreen = Color(0xFF357A63);
  static const Color meditationViolet = Color(0xFF6955AC);
  static const Color meditationPink = Color(0xFFB34874);
  static const Color meditationOrange = Color(0xFFB95B2C);
  static const Color meditationPlay = Color(0xFF126C7D);
  static Color meditationCount(bool dark) =>
      dark ? tealDark : const Color(0xFF064563);

  static Color meditationAction(bool dark) =>
      dark ? primaryLight : const Color(0xFF382772);

  static const Color scaffoldLight = backgroundLight;
  static const Color scaffoldDark = backgroundDark;
  static Color glassSurface(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (MediaQuery.highContrastOf(context)) return sectionBody(dark);
    return dark ? glassBackgroundDark : glassBackgroundLight;
  }

  static const Color glassBackgroundLight = Color(0xBDFAF9FD);
  static const Color glassBackgroundDark = Color(0xA81C1928);
  static const Color glassBorderLight = Color(0xE6FFFFFF);
  static const Color glassBorderDark = Color(0x1AFFFFFF);

  static Color dockSelection(bool dark) =>
      dark ? const Color(0x3D8071BD) : const Color(0xDDEAE2FC);

  static Color liftedGlass(bool dark) =>
      dark ? const Color(0xDB242034) : const Color(0xDBFFFFFF);

  static Color liftedGlassStroke(bool dark) =>
      dark ? const Color(0x1FFFFFFF) : const Color(0x0F140E30);

  static List<BoxShadow> liftedGlassShadow(bool dark) => dark
      ? const [
          BoxShadow(
            color: Color(0x99000000),
            offset: Offset(0, 10),
            blurRadius: 24,
            spreadRadius: -14,
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x0F140E30),
            offset: Offset(0, 1),
            blurRadius: 2,
          ),
          BoxShadow(
            color: Color(0x14140E30),
            offset: Offset(0, 8),
            blurRadius: 24,
            spreadRadius: -8,
          ),
        ];

  static const sheetDark = Color(0xFF1E1B2A);
  static const sheetLight = Color(0xFFFAF9FD);
  static Color sheetSurface(bool dark) => dark ? sheetDark : sheetLight;

  static const Color iconDefaultLight = Color(0xFF2B2640);
  static const Color iconDefaultDark = Color(0xFFE7E4F2);

  static Color readableAccent(Color color, {required bool isDark}) {
    final background = isDark
        ? Color.alphaBlend(cardDark, backgroundDark)
        : scaffoldLight;
    final luminance = background.computeLuminance();
    var hsl = HSLColor.fromColor(color.withValues(alpha: 1));
    if (!isDark) hsl = hsl.withSaturation(hsl.saturation.clamp(0.0, 0.5));
    for (var i = 0; i < 40; i++) {
      final foreground = hsl.toColor().computeLuminance();
      final ratio = foreground > luminance
          ? (foreground + 0.05) / (luminance + 0.05)
          : (luminance + 0.05) / (foreground + 0.05);
      if (ratio >= 7.0) return hsl.toColor();
      hsl = hsl.withLightness(
        (hsl.lightness + (isDark ? 0.025 : -0.025)).clamp(0.0, 1.0),
      );
    }
    return isDark ? textPrimaryDark : textPrimaryLight;
  }
}

extension AppTextColors on BuildContext {
  bool get _isDark => Theme.of(this).brightness == Brightness.dark;

  Color get textPrimary =>
      _isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;

  Color get textSecondary =>
      _isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;

  Color get textTertiary =>
      _isDark ? AppColors.textTertiaryDark : AppColors.textTertiaryLight;
}
