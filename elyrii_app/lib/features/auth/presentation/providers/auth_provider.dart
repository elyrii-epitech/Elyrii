import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../../core/config/api_config.dart';
import '../../../../core/config/dev_session.dart';
import '../../../../core/diagnostics/app_diagnostics.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/services/secure_storage_service.dart';
import '../../data/models/user_model.dart';
import '../../data/native_identity.dart';
import '../../data/repositories/auth_repository.dart';

enum AuthStatus {
  initial,
  authenticated,
  unauthenticated,
  awaitingVerification,
  loading,
}

class AuthProvider extends ChangeNotifier {
  final AuthRepository _repository;
  final SecureStorageService _storage;
  AuthStatus _status = AuthStatus.initial;
  UserModel? _user;
  String? _accountId;
  String? _error;
  String? _errorCode;
  NativeIdentity? _identityToLink;
  int _sessionRevision = 0;
  bool _disposed = false;
  Future<void> _credentialsTail = Future.value();
  Future<String?>? _refreshing;

  AuthProvider({
    AuthRepository? repository,
    ApiClient? client,
    required this._storage,
  }) : assert(repository != null || client != null),
       _repository = repository ?? AuthRepository(client: client!);
  AuthStatus get status => _status;
  UserModel? get user => _user;
  String? get accountId => _accountId;
  int get sessionRevision => _sessionRevision;
  String? get error => _error;

  /// The provider to link once the user proves the account is theirs.
  IdentityProvider? get linkProvider => _identityToLink?.provider;
  String? get linkEmail => _identityToLink?.email;
  bool get isAuthenticated => _status == AuthStatus.authenticated;
  bool get isLoading => _status == AuthStatus.loading;
  bool get isDemoSession => isAuthenticated && _accountId == DevSession.userId;
  bool _current(int revision) => !_disposed && revision == _sessionRevision;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<T> _credentials<T>(Future<T> Function() operation) {
    final task = _credentialsTail.then((_) => operation());
    _credentialsTail = task.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return task;
  }

  Future<void> restoreLocalSession() async {
    final revision = ++_sessionRevision;
    _refreshing = null;
    try {
      final credentials = await Future.wait([
        _storage.getAccessToken(),
        _storage.getUserId(),
        _storage.getRefreshToken(),
      ]);
      final token = credentials[0];
      final owner = credentials[1];
      if (!_current(revision)) return;
      if (token == null ||
          (_isJwtExpired(token) && credentials[2] == null) ||
          owner == null ||
          owner.isEmpty) {
        await clearLocalSession();
        return;
      }
      _accountId = owner;
      if (owner == DevSession.userId) _user = _demoUser;
      _status = AuthStatus.authenticated;
      _notify();
    } catch (_) {
      if (!_current(revision)) return;
      _user = null;
      _accountId = null;
      _status = AuthStatus.unauthenticated;
      _error =
          'Le stockage sécurisé est indisponible. Réessaie de te connecter.';
      _notify();
    }
  }

  static const _demoUser = UserModel(
    id: DevSession.userId,
    email: DevSession.email,
    firstName: DevSession.firstName,
  );
  Future<void> startDemoSession() async {
    if (isLoading) return;
    final revision = _beginAuthentication();
    final exp =
        DateTime.now().add(const Duration(days: 3650)).millisecondsSinceEpoch ~/
        1000;
    String encode(Map<String, Object> value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    final token =
        '${encode({'alg': 'none', 'typ': 'JWT'})}.${encode({'sub': DevSession.userId, 'exp': exp})}.demo';
    try {
      await _commit(
        revision,
        AuthResult(token: token, user: _demoUser, message: 'Demo'),
        completeProfileSetup: true,
      );
    } catch (e) {
      _fail(revision, e);
    }
  }

  Future<bool> fetchProfile({
    void Function(Map<String, dynamic>)? onProfile,
  }) async {
    if (isDemoSession) {
      onProfile?.call(_demoUser.toJson());
      return true;
    }
    final revision = _sessionRevision;
    try {
      final response = await _repository.client.get(
        ApiConfig.userMeUrl,
      ) as Map<String, dynamic>;
      if (!_current(revision)) return false;
      final user = UserModel.fromJson(response);
      if (user.id.isEmpty || (_accountId != null && user.id != _accountId)) {
        throw const FormatException('Invalid account profile');
      }
      _user = user;
      _accountId = user.id;
      onProfile?.call(response);
      _notify();
      return true;
    } catch (e) {
      if (!_current(revision)) return false;
      if (e is ApiException && e.statusCode == 401) await clearLocalSession();
      return false;
    }
  }

  void acceptProfile(UserModel profile) {
    if (!isAuthenticated || profile.id != _accountId || _disposed) return;
    if (_user?.firstName == profile.firstName &&
        _user?.lastName == profile.lastName &&
        _user?.email == profile.email) {
      return;
    }
    _user = profile;
    _notify();
  }

  bool _isJwtExpired(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return true;
      final json = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      ) as Map<String, dynamic>;
      final exp = json['exp'];
      return exp is! num ||
          exp <= DateTime.now().millisecondsSinceEpoch ~/ 1000;
    } catch (_) {
      return true;
    }
  }

  int _beginAuthentication() {
    final revision = ++_sessionRevision;
    _refreshing = null;
    _user = null;
    _accountId = null;
    _status = AuthStatus.loading;
    _error = null;
    _errorCode = null;
    _identityToLink = null;
    _notify();
    return revision;
  }

  Future<bool> _commit(
    int revision,
    AuthResult result, {
    bool completeProfileSetup = false,
  }) async {
    if (!_current(revision)) return false;
    if (result.verificationRequired) {
      _status = AuthStatus.awaitingVerification;
      _error = result.message;
      _notify();
      return false;
    }
    if (result.token.isEmpty ||
        result.user == null ||
        result.user!.id.isEmpty) {
      throw const FormatException(
        'Authentication response has no valid session',
      );
    }
    final committed = await _credentials(() async {
      if (!_current(revision)) return false;
      await _storage.clearAuthData();
      if (!_current(revision)) return false;
      await _storage.saveAccessToken(result.token);
      if (!_current(revision)) return false;
      if (result.refreshToken != null) {
        await _storage.saveRefreshToken(result.refreshToken!);
      }
      if (!_current(revision)) return false;
      await _storage.saveUserId(result.user!.id);
      if (!_current(revision)) return false;
      if (completeProfileSetup) await _storage.setProfileSetupCompleted();
      return _current(revision);
    });
    if (!committed || !_current(revision)) return false;
    _user = result.user;
    _accountId = result.user!.id;
    _status = AuthStatus.authenticated;
    _notify();
    return true;
  }

  Future<String?> refreshAccessToken() {
    if (_refreshing != null) return _refreshing!;
    late final Future<String?> pending;
    pending = _refreshAccessToken().whenComplete(() {
      if (identical(_refreshing, pending)) _refreshing = null;
    });
    return _refreshing = pending;
  }

  Future<String?> _refreshAccessToken() async {
    if (!isAuthenticated || isDemoSession) return null;
    final revision = _sessionRevision;
    final owner = _accountId;
    final refreshToken = await _storage.getRefreshToken();
    if (!_current(revision) || refreshToken == null) return null;
    try {
      final result = await _repository.refresh(refreshToken);
      if (!_current(revision)) return null;
      if (result.user?.id != owner ||
          result.token.isEmpty ||
          result.refreshToken == null) {
        throw const FormatException('Invalid refreshed session');
      }
      return await _credentials(() async {
        if (!_current(revision)) return null;
        await _storage.saveAccessToken(result.token);
        if (!_current(revision)) return null;
        await _storage.saveRefreshToken(result.refreshToken!);
        return _current(revision) ? result.token : null;
      });
    } on ApiException catch (error) {
      if (error.statusCode == 401 && _current(revision)) {
        await clearLocalSession();
      }
      rethrow;
    }
  }

  void _fail(int revision, Object error) {
    if (!_current(revision)) return;
    _user = null;
    _accountId = null;
    _status = AuthStatus.unauthenticated;
    _errorCode = error is ApiException ? error.code : null;
    if (_errorCode == 'GOOGLE_EMAIL_VERIFICATION_REQUIRED' ||
        _errorCode == 'APPLE_EMAIL_VERIFICATION_REQUIRED') {
      _status = AuthStatus.awaitingVerification;
    }
    _error = switch (_errorCode) {
      'GOOGLE_ACCOUNT_LINK_REQUIRED' => 'Ce compte existe déjà. Connecte-toi avec ton mot de passe pour y associer Google.',
      'GOOGLE_EMAIL_SIGNUP_REQUIRED' => 'Crée un compte Elyrii avec cette adresse et confirme-la par email. Tu pourras ensuite associer Google.',
      'GOOGLE_EMAIL_VERIFICATION_REQUIRED' =>
        'Confirme ton adresse email Elyrii avant de continuer avec Google.',
      'GOOGLE_EMAIL_MISMATCH' =>
        'Utilise le compte Elyrii qui correspond à ton adresse Google.',
      'GOOGLE_ALREADY_LINKED' =>
        'Ce compte Google est déjà associé à un autre compte Elyrii.',
      'GOOGLE_NOT_CONFIGURED' || 'GOOGLE_UNAVAILABLE' => 'La connexion Google est temporairement indisponible. Réessaie plus tard.',
      'GOOGLE_INVALID_TOKEN' =>
        'La connexion Google a expiré. Réessaie avec Google.',
      'APPLE_ACCOUNT_LINK_REQUIRED' => 'Ce compte existe déjà. Connecte-toi avec ton mot de passe pour y associer Apple.',
      'APPLE_EMAIL_SIGNUP_REQUIRED' => 'Apple n’a pas transmis d’adresse email vérifiée. Crée un compte Elyrii avec ton email et un mot de passe.',
      'APPLE_EMAIL_VERIFICATION_REQUIRED' =>
        'Confirme ton adresse email Elyrii avant de continuer avec Apple.',
      'APPLE_EMAIL_MISMATCH' =>
        'Utilise le compte Elyrii qui correspond à ton adresse Apple.',
      'APPLE_ALREADY_LINKED' =>
        'Ce compte Apple est déjà associé à un autre compte Elyrii.',
      'APPLE_NOT_CONFIGURED' || 'APPLE_UNAVAILABLE' => 'La connexion Apple est temporairement indisponible. Réessaie plus tard.',
      'APPLE_INVALID_TOKEN' =>
        'La connexion Apple a expiré. Réessaie avec Apple.',
      _ => error is ApiException ? error.message : 'Connexion impossible. Réessaie. Si le problème persiste, redémarre l’application.',
    };
    _notify();
  }

  Future<bool> _authenticate(Future<AuthResult> Function() request) async {
    if (isLoading) return false;
    final revision = _beginAuthentication();
    try {
      return await _commit(revision, await request());
    } catch (e) {
      if (_current(revision)) {
        try {
          await _credentials(() async {
            if (_current(revision)) await _storage.clearAuthData();
          });
        } catch (error) {
          AppDiagnostics.record('auth_cleanup_failed', error);
        }
      }
      _fail(revision, e);
      return false;
    }
  }

  Future<void> resendVerification(String email) =>
      _repository.resendVerification(email);

  void cancelLink() {
    if (isLoading) return;
    _identityToLink = null;
    _errorCode = null;
    _error = null;
    _notify();
  }

  Future<bool> signInWith(NativeIdentity identity) async {
    if (isLoading) return false;
    final revision = _sessionRevision + 1;
    final success = await _authenticate(() => _repository.signInWith(identity));
    if (_current(revision) &&
        !success &&
        _errorCode ==
            '${identity.provider.name.toUpperCase()}_ACCOUNT_LINK_REQUIRED') {
      _identityToLink = identity;
      _notify();
    }
    return success;
  }

  Future<bool> login({required String email, required String password}) {
    final identity = _identityToLink;
    return _authenticate(() async {
      final revision = _sessionRevision;
      try {
        final session = await _repository.login(
          email: email,
          password: password,
        );
        if (identity == null) return session;
        if (session.verificationRequired) {
          if (_current(revision)) _identityToLink = identity;
          return session;
        }
        final AuthResult linked;
        try {
          if (!_current(revision)) {
            throw const FormatException('Authentication cancelled');
          }
          linked = await _repository.linkIdentity(identity, session.token);
        } finally {
          // Linking issues a separate session. Retire the password proof on every exit.
          await _repository.logout(
            token: session.token,
            refreshToken: session.refreshToken,
          );
        }
        if (!_current(revision)) {
          await _repository.logout(
            token: linked.token,
            refreshToken: linked.refreshToken,
          );
          throw const FormatException('Authentication cancelled');
        }
        return linked;
      } catch (_) {
        if (_current(revision)) _identityToLink = identity;
        rethrow;
      }
    });
  }

  Future<bool> register({
    required String email,
    required String password,
    required String firstName,
    String? lastName,
    int? age,
  }) => _authenticate(
    () => _repository.register(
      email: email,
      password: password,
      firstName: firstName,
      lastName: lastName,
      age: age,
    ),
  );
  Future<void> logout() async {
    final demo = isDemoSession;
    _sessionRevision++;
    _refreshing = null;
    _identityToLink = null;
    _errorCode = null;
    final removal = _credentials(() async {
      final token = demo ? null : await _storage.getAccessToken();
      final refreshToken = demo ? null : await _storage.getRefreshToken();
      await _storage.clearAuthData();
      return (token: token, refreshToken: refreshToken);
    });
    _user = null;
    _accountId = null;
    _status = AuthStatus.unauthenticated;
    _error = null;
    _notify();
    try {
      final credentials = await removal;
      if (!demo) {
        unawaited(
          _repository
              .logout(
                token: credentials.token,
                refreshToken: credentials.refreshToken,
              )
              .catchError((Object _) {}),
        );
      }
    } catch (_) {
      _error = 'La déconnexion n’a pas pu être terminée. Réessaie.';
      _notify();
      rethrow;
    }
  }

  Future<void> clearLocalSession() async {
    _identityToLink = null;
    _errorCode = null;
    final revision = ++_sessionRevision;
    _refreshing = null;
    final removal = _credentials(() => _storage.clearAuthData());
    _user = null;
    _accountId = null;
    _status = AuthStatus.unauthenticated;
    _error = null;
    _notify();
    try {
      await removal;
    } catch (_) {
      if (_current(revision)) {
        _error = 'La suppression des identifiants a échoué. Réessaie avant de fermer l’application.';
        _notify();
      }
      rethrow;
    }
  }

  @override
  void dispose() {
    _identityToLink = null;
    _disposed = true;
    _sessionRevision++;
    super.dispose();
  }
}
