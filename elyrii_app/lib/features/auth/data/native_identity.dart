import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

enum IdentityProvider {
  google('Google'),
  apple('Apple');

  const IdentityProvider(this.label);
  final String label;
}

class NativeIdentity {
  const NativeIdentity(
    this.provider,
    this.idToken, {
    this.firstName,
    this.lastName,
    this.email,
  });

  final IdentityProvider provider;
  final String idToken;
  final String? firstName;
  final String? lastName;
  final String? email;

  static const _googleServerId = String.fromEnvironment(
    'ELYRII_GOOGLE_SERVER_ID',
  );
  static const _googleIosId = String.fromEnvironment('ELYRII_GOOGLE_IOS_ID');
  static const _appleEnabled = bool.fromEnvironment('ELYRII_APPLE_SIGN_IN');
  static Future<void>? _googleSetup;

  static bool get appleEnabled =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS && _appleEnabled;
  static bool get googleEnabled =>
      !kIsWeb &&
      _googleServerId.isNotEmpty &&
      (defaultTargetPlatform == TargetPlatform.android ||
          (defaultTargetPlatform == TargetPlatform.iOS &&
              _googleIosId.isNotEmpty));

  static Future<NativeIdentity?> request(IdentityProvider provider) async {
    if (provider == IdentityProvider.apple) {
      if (!appleEnabled || !await SignInWithApple.isAvailable()) {
        throw StateError('Apple Sign In unavailable');
      }
      try {
        final credential = await SignInWithApple.getAppleIDCredential(
          scopes: const [
            AppleIDAuthorizationScopes.email,
            AppleIDAuthorizationScopes.fullName,
          ],
        );
        final token = credential.identityToken;
        if (token == null || token.isEmpty) {
          throw StateError('Missing Apple identity');
        }
        return NativeIdentity(
          provider,
          token,
          firstName: credential.givenName,
          lastName: credential.familyName,
          email: credential.email,
        );
      } on SignInWithAppleAuthorizationException catch (error) {
        if (error.code == AuthorizationErrorCode.canceled) return null;
        rethrow;
      }
    }
    if (!googleEnabled) throw StateError('Google Sign In unavailable');
    final google = GoogleSignIn.instance;
    try {
      await (_googleSetup ??= google.initialize(
        clientId: defaultTargetPlatform == TargetPlatform.iOS
            ? _googleIosId
            : null,
        serverClientId: _googleServerId,
      ));
    } catch (_) {
      _googleSetup = null;
      rethrow;
    }
    try {
      final account = await google.authenticate();
      final token = account.authentication.idToken;
      if (token == null || token.isEmpty) {
        throw StateError('Missing Google identity');
      }
      return NativeIdentity(provider, token, email: account.email);
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    }
  }
}
