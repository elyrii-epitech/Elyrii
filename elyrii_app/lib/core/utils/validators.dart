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
  static bool validLength(String value) =>
      value.length >= 12 && value.length <= 128;
  static bool hasUppercase(String value) => _uppercase.hasMatch(value);
  static bool hasDigit(String value) => _digit.hasMatch(value);
  static String? validate(String? value) {
    final password = value ?? '';
    if (password.length < 12) return 'Utilise au moins 12 caractères.';
    if (password.length > 128) return 'Utilise au maximum 128 caractères.';
    if (!hasUppercase(password)) return 'Ajoute une majuscule.';
    if (!hasDigit(password)) return 'Ajoute au moins un chiffre.';
    return null;
  }
}
