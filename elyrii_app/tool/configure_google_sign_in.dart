import 'dart:convert';
import 'dart:io';

/// Keeps the native iOS callback scheme in sync with public Dart build settings.
void main(List<String> arguments) {
  if (arguments.length != 1) {
    stderr.writeln(
      'Usage: dart run tool/configure_google_sign_in.dart config/auth.local.json',
    );
    exitCode = 64;
    return;
  }
  try {
    final config = jsonDecode(
      File(arguments.single).readAsStringSync(),
    ) as Map<String, dynamic>;
    final server = config['ELYRII_GOOGLE_SERVER_ID'];
    final ios = config['ELYRII_GOOGLE_IOS_ID'] ?? '';
    final pattern = RegExp(r'^[A-Za-z0-9_-]+\.apps\.googleusercontent\.com$');
    if (server is! String ||
        !pattern.hasMatch(server) ||
        ios is! String ||
        (ios.isNotEmpty && !pattern.hasMatch(ios))) {
      throw const FormatException('Configure valid Google web/iOS client IDs.');
    }
    final scheme = ios.isEmpty
        ? r'$(PRODUCT_BUNDLE_IDENTIFIER).signin'
        : 'com.googleusercontent.apps.${ios.replaceFirst('.apps.googleusercontent.com', '')}';
    File('ios/Flutter/GoogleSignIn.xcconfig').writeAsStringSync(
      '// Generated from public OAuth client configuration.\n'
      'ELYRII_GOOGLE_REVERSED_CLIENT_ID = $scheme\n',
    );
    stdout.writeln(
      'Configured the iOS callback scheme. Build with --dart-define-from-file=${arguments.single}',
    );
  } on Object {
    stderr.writeln(
      'Could not configure Google sign-in. Check the config file and client IDs.',
    );
    exitCode = 1;
  }
}
