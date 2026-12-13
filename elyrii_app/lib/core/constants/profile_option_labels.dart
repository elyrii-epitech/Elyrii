const profileGenders = [
  'Homme',
  'Femme',
  'Non binaire',
  'Autre',
  'Je préfère ne pas le dire',
];

String? normalizeProfileGender(String? value) => switch (value) {
  'Feminin' => 'Femme',
  'Masculin' => 'Homme',
  'Non-binaire' => 'Non binaire',
  'Je prefere ne pas le dire' => 'Je préfère ne pas le dire',
  final other => other,
};

/// Display French labels without changing existing saved/server values.
String profileOptionLabel(String value) =>
    const {
      'Feminin': 'Féminin',
      'Je prefere ne pas le dire': 'Je préfère ne pas le dire',
      'Gerer mon stress': 'Gérer mon stress',
      'Ameliorer mon sommeil': 'Améliorer mon sommeil',
      'Cultiver ma mindfulness': 'Être plus attentif au moment présent',
      'Developper ma confiance': 'Développer ma confiance',
    }[value] ??
    value;
