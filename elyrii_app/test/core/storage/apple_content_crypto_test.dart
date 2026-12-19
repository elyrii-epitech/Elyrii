import 'package:elyrii_app/core/storage/apple_content_crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const crypto = AppleContentCrypto();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(AppleContentCrypto.channel, null);
  });

  test('native bridge failures propagate without a Dart fallback', () async {
    messenger.setMockMethodCallHandler(AppleContentCrypto.channel, (_) async {
      throw PlatformException(code: 'CONTENT_CRYPTO_FAILED');
    });
    await expectLater(
      crypto.seal(Uint8List(3), Uint8List(32), Uint8List(0)),
      throwsA(isA<PlatformException>()),
    );
    await expectLater(
      crypto.open(Uint8List(31), Uint8List(32), Uint8List(0)),
      throwsA(isA<PlatformException>()),
    );
    messenger.setMockMethodCallHandler(AppleContentCrypto.channel, null);
    await expectLater(crypto.newKey(), throwsA(isA<MissingPluginException>()));
  });

  test('invalid native keys and ciphertext cannot be persisted', () async {
    messenger.setMockMethodCallHandler(
      AppleContentCrypto.channel,
      (_) async => Uint8List(16),
    );
    await expectLater(crypto.newKey(), throwsStateError);
    await expectLater(
      crypto.seal(Uint8List(0), Uint8List(32), Uint8List(0)),
      throwsStateError,
    );
    messenger.setMockMethodCallHandler(
      AppleContentCrypto.channel,
      (_) async => null,
    );
    await expectLater(crypto.newKey(), throwsStateError);
  });
}
