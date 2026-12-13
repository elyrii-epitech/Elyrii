abstract final class Validators {
  static final RegExp _emailRegExp = RegExp(
    r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+"
    r'@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,253}[a-zA-Z0-9])?'
    r'(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,253}[a-zA-Z0-9])?)*$',
  );

  static bool isValidEmail(String value) =>
      value.isNotEmpty && _emailRegExp.hasMatch(value);
}

abstract final class NewPassword {
  static const hint = '12 à 128 caractères, une majuscule et un chiffre.';
  static final _uppercase = RegExp(r'[A-Z]');
  static final _digit = RegExp(r'[0-9]');
  static List<String> issues(String password) => [
    if (password.length < 12) 'Utilise au moins 12 caractères.',
    if (password.length > 128) 'Utilise au maximum 128 caractères.',
    if (!_uppercase.hasMatch(password)) 'Ajoute une majuscule.',
    if (!_digit.hasMatch(password)) 'Ajoute au moins un chiffre.',
  ];
  static String? validate(String? value) => issues(value ?? '').firstOrNull;
}
