import 'package:flutter/services.dart';

import 'content_crypto.dart';

/// Uses Apple's CryptoKit implementation through the app's local plugin.
/// Native failures propagate; private content is never written unencrypted.
class AppleContentCrypto implements ContentCrypto {
  const AppleContentCrypto();

  static const channel = MethodChannel('com.elyrii/content_crypto');

  @override
  Future<Uint8List> newKey() async {
    final key = await _invoke('newKey');
    if (key.length != 32) throw StateError('Invalid native content key');
    return key;
  }

  @override
  Future<Uint8List> seal(Uint8List clear, Uint8List key, Uint8List aad) async {
    final combined = await _invoke('seal', {
      'data': clear,
      'key': key,
      'aad': aad,
    });
    if (combined.length < 28) {
      throw StateError('Invalid native encrypted content');
    }
    return combined;
  }

  @override
  Future<Uint8List> open(Uint8List combined, Uint8List key, Uint8List aad) =>
      _invoke('open', {'data': combined, 'key': key, 'aad': aad});

  Future<Uint8List> _invoke(
    String method, [
    Map<String, Uint8List>? arguments,
  ]) async {
    final result = await channel.invokeMethod<Uint8List>(method, arguments);
    if (result == null) {
      throw StateError('Native content encryption unavailable');
    }
    return result;
  }
}
