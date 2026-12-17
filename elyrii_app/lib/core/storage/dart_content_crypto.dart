import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'content_crypto.dart';

/// Existing implementation for platforms other than iOS.
class DartContentCrypto implements ContentCrypto {
  final _algorithm = AesGcm.with256bits();

  @override
  Future<Uint8List> newKey() async => Uint8List.fromList(
    await (await _algorithm.newSecretKey()).extractBytes(),
  );

  @override
  Future<Uint8List> seal(Uint8List clear, Uint8List key, Uint8List aad) async {
    final box = await _algorithm.encrypt(
      clear,
      secretKey: SecretKey(key),
      aad: aad,
    );
    return Uint8List.fromList(box.concatenation());
  }

  @override
  Future<Uint8List> open(
    Uint8List combined,
    Uint8List key,
    Uint8List aad,
  ) async => Uint8List.fromList(
    await _algorithm.decrypt(
      SecretBox.fromConcatenation(combined, nonceLength: 12, macLength: 16),
      secretKey: SecretKey(key),
      aad: aad,
    ),
  );
}
