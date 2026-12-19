import 'dart:convert';
import 'dart:typed_data';

import '../services/secure_storage_service.dart';
import 'content_crypto.dart';

class ContentCipher {
  final SecureStorageService storage;
  final ContentCrypto _algorithm = ContentCrypto();
  final Map<String, Future<Uint8List>> _keys = {};
  final Set<String> _revoked = {};
  static final _instances = Expando<ContentCipher>();
  factory ContentCipher(SecureStorageService storage) =>
      _instances[storage] ??= ContentCipher._(storage);
  ContentCipher._(this.storage);

  Future<Uint8List> _key(String owner) async {
    final existing = _keys[owner];
    if (existing != null) return existing;
    final request = _readOrCreateKey(owner);
    _keys[owner] = request;
    try {
      return await request;
    } catch (_) {
      if (identical(_keys[owner], request)) _keys.remove(owner);
      rethrow;
    }
  }

  Future<Uint8List> _readOrCreateKey(String owner) async {
    if (_revoked.contains(owner)) {
      throw StateError('Account content was removed');
    }
    final name = 'content_key_${Uri.encodeComponent(owner)}';
    final saved = await storage.read(key: name);
    if (saved != null) {
      final key = base64Decode(saved);
      if (key.length != 32) throw const FormatException('Invalid content key');
      return key;
    }
    final key = await _algorithm.newKey();
    if (_revoked.contains(owner)) {
      throw StateError('Account content was removed');
    }
    await storage.write(key: name, value: base64Encode(key));
    return key;
  }

  Future<String> seal(
    String owner,
    String value, {
    required String purpose,
  }) async {
    if (_revoked.contains(owner)) {
      throw StateError('Account content was removed');
    }
    final box = await _algorithm.seal(
      Uint8List.fromList(utf8.encode(value)),
      await _key(owner),
      Uint8List.fromList(utf8.encode('$owner:$purpose')),
    );
    return 'aesgcm1:${base64Encode(box)}';
  }

  Future<String> open(
    String owner,
    String value, {
    required String purpose,
  }) async {
    if (!value.startsWith('aesgcm1:')) {
      throw const FormatException('Unencrypted content requires migration');
    }
    return utf8.decode(
      await _algorithm.open(
        base64Decode(value.substring(8)),
        await _key(owner),
        Uint8List.fromList(utf8.encode('$owner:$purpose')),
      ),
    );
  }

  Future<void> deleteOwner(String owner) =>
      _deleteOwner(owner, permanent: true);

  /// Clears stored encryption keys for [owner] without permanently revoking
  /// future writes (used when resetting the reusable local demo scope).
  static Future<void> resetOwner(ContentCipher cipher, String owner) =>
      cipher._deleteOwner(owner, permanent: false);

  Future<void> _deleteOwner(String owner, {required bool permanent}) async {
    if (permanent) _revoked.add(owner);
    try {
      await _keys[owner];
    } catch (_) {}
    _keys.remove(owner);
    await storage.delete(key: 'content_key_${Uri.encodeComponent(owner)}');
  }
}
