import 'dart:convert';

import '../../../../core/diagnostics/app_diagnostics.dart';
import '../../../../core/network/json_response.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/config/api_config.dart';
import '../../../../core/network/api_exception.dart';
import '../models/user_model.dart';
import '../native_identity.dart';

class AuthResult {
  final String token;
  final String? refreshToken;
  final UserModel? user;
  final String message;
  final bool verificationRequired;
  const AuthResult({
    required this.token,
    this.refreshToken,
    this.user,
    required this.message,
    this.verificationRequired = false,
  });
}

class AuthRepository {
  final ApiClient _client;

  AuthRepository({required this._client});

  ApiClient get client => _client;

  Future<AuthResult> login({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.post(
        ApiConfig.loginUrl,
        body: {'email': email, 'password': password},
        auth: false,
      );
      return decodeResponse<AuthResult>(response, _loginResult);
    } on ApiException catch (error) {
      if (error.statusCode != 403) rethrow;
      return const AuthResult(
        token: '',
        verificationRequired: true,
        message: 'Confirme ton adresse email avant de te connecter.',
      );
    }
  }

  Future<void> resendVerification(String email) async {
    await _client.post(
      '${ApiConfig.baseUrl}/auth/resend-verification',
      auth: false,
      body: {'email': email},
    );
  }

  Future<AuthResult> signInWith(NativeIdentity identity) async {
    if (identity.idToken.trim().isEmpty) {
      throw const FormatException('Empty identity');
    }
    final response = await _client.post(
      '${ApiConfig.baseUrl}/auth/oauth/${identity.provider.name}',
      auth: false,
      body: {
        'idToken': identity.idToken,
        'firstName': ?identity.firstName,
        'lastName': ?identity.lastName,
      },
    );
    return decodeResponse<AuthResult>(response, _loginResult);
  }

  Future<AuthResult> linkIdentity(
    NativeIdentity identity,
    String accessToken,
  ) async {
    final response = await _client.postWithToken(
      '${ApiConfig.baseUrl}/auth/oauth/${identity.provider.name}/link',
      accessToken,
      body: {'idToken': identity.idToken},
    );
    return decodeResponse<AuthResult>(response, _loginResult);
  }

  AuthResult _loginResult(Map<String, dynamic> response) {
    final token = response['token'] as String? ?? '';
    final user = _decodeTokenPayload(token);
    return AuthResult(
      token: token,
      refreshToken: response['refreshToken'] as String?,
      user: user,
      message: response['message'] as String? ?? 'Login successful',
    );
  }

  Future<AuthResult> register({
    required String email,
    required String password,
    required String firstName,
    String? lastName,
    int? age,
  }) async {
    final trimmedLastName = lastName?.trim();
    final body = <String, dynamic>{
      'email': email,
      'password': password,
      'firstName': firstName,
    };
    if (trimmedLastName != null && trimmedLastName.isNotEmpty) {
      body['lastName'] = trimmedLastName;
    }
    if (age != null) body['age'] = age;
    final response = await _client.post(
      ApiConfig.registerUrl,
      body: body,
      auth: false,
    );
    return decodeResponse(
      response,
      (data) => _registrationResult(data, firstName, trimmedLastName),
    );
  }

  AuthResult _registrationResult(
    Map<String, dynamic> response,
    String firstName,
    String? lastName,
  ) {
    final bool emailVerificationRequired =
        response['emailVerificationRequired'] == true;
    final token = response['token'] as String?;

    if (emailVerificationRequired) {
      return AuthResult(
        token: '',
        verificationRequired: true,
        message:
            response['message'] as String? ?? 'Email verification required.',
      );
    }

    final resolvedToken = token ?? '';
    final user = _decodeTokenPayload(resolvedToken);

    return AuthResult(
      token: resolvedToken,
      refreshToken: response['refreshToken'] as String?,
      user: user == null
          ? null
          : UserModel(
              id: user.id,
              email: user.email,
              firstName: firstName,
              lastName: lastName,
            ),
      message: response['message'] as String? ?? 'Registration successful',
    );
  }

  Future<void> logout({String? token, String? refreshToken}) async {
    try {
      if (token != null) {
        await _client.postWithToken(
          ApiConfig.logoutUrl,
          token,
          body: {'refreshToken': ?refreshToken},
        );
      } else {
        await _client.post(ApiConfig.logoutUrl);
      }
    } on ApiException catch (error) {
      AppDiagnostics.record('logout_request_failed', error);
    }
  }

  Future<AuthResult> refresh(String refreshToken) async => decodeResponse(
    await _client.post(
      ApiConfig.refreshUrl,
      body: {'refreshToken': refreshToken},
      auth: false,
    ),
    _loginResult,
  );

  UserModel? _decodeTokenPayload(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      var payload = parts[1];
      final padding = payload.length % 4;
      if (padding != 0) {
        payload += '=' * (4 - padding);
      }
      final decoded = utf8.decode(base64Url.decode(payload));
      final json = jsonDecode(decoded) as Map<String, dynamic>;
      return UserModel.fromJson(json);
    } catch (e) {
      AppDiagnostics.record('token_payload_invalid', e);
      return null;
    }
  }
}
