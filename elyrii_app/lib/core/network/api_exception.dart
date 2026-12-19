enum ApiFailureKind {
  unauthorized,
  forbidden,
  validation,
  server,
  offline,
  timeout,
  cancelled,
  protocol,
}

class ApiException implements Exception {
  final int statusCode;
  final String message;
  final String? code;
  final ApiFailureKind? _kind;
  const ApiException({
    required this.statusCode,
    required this.message,
    this.code,
    this._kind,
  });
  ApiFailureKind get kind =>
      _kind ??
      switch (statusCode) {
        0 => ApiFailureKind.offline,
        401 => ApiFailureKind.unauthorized,
        403 => ApiFailureKind.forbidden,
        >= 500 => ApiFailureKind.server,
        _ => ApiFailureKind.validation,
      };

  bool get canUseOfflineData => switch (kind) {
    ApiFailureKind.offline ||
    ApiFailureKind.timeout ||
    ApiFailureKind.server => true,
    _ => false,
  };
  @override
  String toString() => message;
}
