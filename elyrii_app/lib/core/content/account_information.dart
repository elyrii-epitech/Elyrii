abstract final class AccountInformation {
  static const serviceTitle = 'À propos d’Elyrii';
  static Uri? documentUrl(String value) {
    final url = Uri.tryParse(value);
    return url != null &&
            url.isScheme('https') &&
            url.host.isNotEmpty &&
            url.userInfo.isEmpty
        ? url
        : null;
  }

  static final termsUrl = documentUrl(
    const String.fromEnvironment('ELYRII_TERMS_URL'),
  );
  static final privacyUrl = documentUrl(
    const String.fromEnvironment('ELYRII_PRIVACY_URL'),
  );
  static final service =
      'Elyrii propose un journal, des exercices et une conversation avec une IA. '
      'Les réponses de l’IA peuvent être inexactes et ne remplacent pas un professionnel de santé. '
      '${termsUrl == null ? 'Les conditions d’utilisation de cette version ne sont pas encore publiées.' : ''}';

  static const dataTitle = 'Utilisation des données';
  static final data =
      'Ton profil et tes notes sont envoyés au serveur. Une copie protégée du journal est conservée sur cet appareil. '
      'Les messages envoyés à Elyrii sont transmis au serveur et à l’IA pour préparer une réponse. '
      'Les réglages, l’historique du chat, les séances et la progression des programmes sont enregistrés dans ton compte. Le chat et les programmes ont aussi une copie protégée sur cet appareil. '
      'Les réglages donnent accès à l’export et à la suppression du compte. '
      '${privacyUrl == null ? 'La politique de confidentialité complète de cette version n’est pas encore publiée.' : ''}';
}
