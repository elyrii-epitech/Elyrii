import 'dart:io';

import 'apple_content_crypto.dart';
import 'content_crypto.dart';
import 'dart_content_crypto.dart';

// Platform.isIOS is an AOT platform constant. iOS has no Dart AES fallback.
ContentCrypto createContentCrypto() =>
    Platform.isIOS ? const AppleContentCrypto() : DartContentCrypto();
