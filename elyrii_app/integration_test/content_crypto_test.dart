import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:elyrii_app/core/services/secure_storage_service.dart';
import 'package:elyrii_app/core/storage/apple_content_crypto.dart';
import 'package:elyrii_app/core/storage/content_cipher.dart';
import 'package:elyrii_app/core/storage/content_crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

class _MemoryStorage extends SecureStorageService {
  final values = <String, String>{};

  @override
  Future<String?> read({required String key}) async => values[key];

  @override
  Future<void> write({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<void> delete({required String key}) async {
    values.remove(key);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final legacy = AesGcm.with256bits();
  final key = Uint8List.fromList(List.generate(32, (i) => i));
  final aad = Uint8List.fromList(utf8.encode('alice:journal:one'));
  const text = 'Journal privé 🌿\nUne pensée.';

  testWidgets(
    'CryptoKit opens existing aesgcm1 content with its original key',
    (_) async {
      expect(ContentCrypto(), isA<AppleContentCrypto>());
      final oldBox = await legacy.encrypt(
        utf8.encode(text),
        secretKey: SecretKey(key),
        nonce: List.generate(12, (i) => i + 10),
        aad: aad,
      );
      final storage = _MemoryStorage();
      storage.values['content_key_alice'] = base64Encode(key);
      final cipher = ContentCipher(storage);
      final stored = 'aesgcm1:${base64Encode(oldBox.concatenation())}';
      expect(await cipher.open('alice', stored, purpose: 'journal:one'), text);
      expect(storage.values['content_key_alice'], base64Encode(key));
      await expectLater(
        cipher.open('alice', stored, purpose: 'journal:two'),
        throwsA(isA<PlatformException>()),
      );
    },
    skip: !Platform.isIOS,
  );

  testWidgets('native keys and ciphertext preserve the legacy format', (
    _,
  ) async {
    final storage = _MemoryStorage();
    final cipher = ContentCipher(storage);
    final first = await cipher.seal('alice', text, purpose: 'journal:one');
    final second = await cipher.seal('alice', text, purpose: 'journal:one');
    final nativeKey = base64Decode(storage.values['content_key_alice']!);
    expect(nativeKey, hasLength(32));
    expect(first, startsWith('aesgcm1:'));
    expect(first, isNot(second));
    final clear = await legacy.decrypt(
      SecretBox.fromConcatenation(
        base64Decode(first.substring(8)),
        nonceLength: 12,
        macLength: 16,
      ),
      secretKey: SecretKey(nativeKey),
      aad: aad,
    );
    expect(utf8.decode(clear), text);
    expect(await cipher.open('alice', second, purpose: 'journal:one'), text);
    await cipher.deleteOwner('alice');
    expect(storage.values['content_key_alice'], isNull);
    await expectLater(
      cipher.seal('alice', text, purpose: 'journal:one'),
      throwsStateError,
    );
  }, skip: !Platform.isIOS);

  testWidgets(
    'native authentication rejects altered data, keys and truncated input',
    (_) async {
      const crypto = AppleContentCrypto();
      final combined = await crypto.seal(
        Uint8List.fromList(utf8.encode(text)),
        key,
        aad,
      );
      final damaged = Uint8List.fromList(combined)..[12] ^= 1;
      final wrongKey = Uint8List.fromList(key)..[0] ^= 1;
      for (final (payload, inputKey) in [
        (damaged, key),
        (combined, wrongKey),
        (Uint8List(27), key),
        (combined, Uint8List(16)),
      ]) {
        await expectLater(
          crypto.open(payload, inputKey, aad),
          throwsA(
            isA<PlatformException>().having(
              (error) => error.code,
              'code',
              'CONTENT_CRYPTO_FAILED',
            ),
          ),
        );
      }
      final empty = await crypto.seal(Uint8List(0), key, aad);
      expect(empty, hasLength(28));
      expect(await crypto.open(empty, key, aad), isEmpty);
    },
    skip: !Platform.isIOS,
  );
}
