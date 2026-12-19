import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../network/api_exception.dart';

abstract final class AppDiagnostics {
  static const _limit = 100;
  static const _retention = Duration(days: 7);
  static const _key = 'technical_diagnostics_v1';
  static final Queue<Map<String, String>> _stored = Queue();
  static Future<void> _writes = Future.value();
  static SharedPreferences? _preferences;
  static void Function(String event, String category)? sink;
  static Future<void> initialize() async {
    await _writes;
    final prefs = _preferences = await SharedPreferences.getInstance();
    _stored.clear();
    final cutoff = DateTime.now().subtract(_retention);
    try {
      final history = jsonDecode(prefs.getString(_key) ?? '[]') as List;
      for (final row in history) {
        final item = Map<String, String>.from(row as Map);
        if (!DateTime.parse(item['at']!).isBefore(cutoff) &&
            _stored.length < _limit) {
          _stored.add(item);
        }
      }
    } catch (_) {
      await prefs.remove(_key);
    }
    _persist();
  }

  static void _prune() {
    final cutoff = DateTime.now().subtract(_retention);
    _stored.removeWhere((item) => DateTime.parse(item['at']!).isBefore(cutoff));
  }

  static void _persist() {
    final snapshot = jsonEncode(_stored.toList());
    _writes = _writes
        .then((_) async {
          final prefs = _preferences;
          if (prefs != null) await prefs.setString(_key, snapshot);
        })
        .catchError((Object _) {});
  }

  static void record(String event, Object error) {
    _prune();
    final category = error is ApiException
        ? error.kind.name
        : error.runtimeType.toString();
    if (_stored.length == _limit) _stored.removeFirst();
    _stored.add({
      'event': event,
      'category': category,
      'at': DateTime.now().toUtc().toIso8601String(),
    });
    _persist();
    try {
      sink?.call(event, category);
    } catch (_) {}
    if (kDebugMode) debugPrint('[Elyrii] $event ($category)');
  }

  static Future<Map<String, dynamic>> export() async {
    _prune();
    _persist();
    await _writes;
    final info = await PackageInfo.fromPlatform();
    return {
      'schemaVersion': 1,
      'version': info.version,
      'build': info.buildNumber,
      'events': _stored.map(Map<String, String>.of).toList(),
    };
  }
}
