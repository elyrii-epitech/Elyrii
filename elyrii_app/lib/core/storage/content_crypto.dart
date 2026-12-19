import 'dart:typed_data';

import 'content_crypto_platform.dart'
    if (dart.library.io) 'content_crypto_platform_io.dart'
    as platform;

/// AES-256-GCM with the existing nonce + ciphertext + tag storage format.
abstract interface class ContentCrypto {
  factory ContentCrypto() => platform.createContentCrypto();

  Future<Uint8List> newKey();
  Future<Uint8List> seal(Uint8List clear, Uint8List key, Uint8List aad);
  Future<Uint8List> open(Uint8List combined, Uint8List key, Uint8List aad);
}
