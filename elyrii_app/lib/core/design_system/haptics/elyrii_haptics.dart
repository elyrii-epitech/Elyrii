import 'package:flutter/services.dart';

abstract final class ElyriiHaptics {
  static bool _enabled = true;

  static bool get isEnabled => _enabled;

  static void setEnabled(bool enabled) => _enabled = enabled;

  static void selection() {
    if (!_enabled) return;
    HapticFeedback.selectionClick();
  }

  static void light() {
    if (!_enabled) return;
    HapticFeedback.lightImpact();
  }

  static void medium() {
    if (!_enabled) return;
    HapticFeedback.mediumImpact();
  }

  static void success() {
    if (!_enabled) return;
    HapticFeedback.mediumImpact();
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_enabled) HapticFeedback.lightImpact();
    });
  }

  static void warning() {
    if (!_enabled) return;
    HapticFeedback.heavyImpact();
  }
}
