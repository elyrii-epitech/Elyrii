import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:elyrii_app/core/services/daily_reminder.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as data;
import 'package:timezone/timezone.dart' as tz;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the next reminder stays at 20:00 over DST and year changes', () {
    data.initializeTimeZones();
    final zone = tz.getLocation('Europe/Paris');
    for (final (source, target) in [
      (
        tz.TZDateTime(zone, 2026, 3, 28, 19, 59),
        tz.TZDateTime(zone, 2026, 3, 28, 20),
      ),
      (
        tz.TZDateTime(zone, 2026, 3, 28, 20),
        tz.TZDateTime(zone, 2026, 3, 29, 20),
      ),
      (
        tz.TZDateTime(zone, 2026, 10, 24, 21),
        tz.TZDateTime(zone, 2026, 10, 25, 20),
      ),
      (
        tz.TZDateTime(zone, 2026, 12, 31, 23),
        tz.TZDateTime(zone, 2027, 1, 1, 20),
      ),
    ]) {
      expect(DailyReminder.nextOccurrence(source), target);
    }
  });

  test('custom reminder time rolls over at the selected minute', () {
    data.initializeTimeZones();
    final location = tz.getLocation('Europe/Paris');
    const chosen = TimeOfDay(hour: 8, minute: 25);
    for (final minute in [24, 25]) {
      final now = tz.TZDateTime(location, 2026, 3, 28, 8, minute);
      expect(
        DailyReminder.nextOccurrence(now, time: chosen),
        tz.TZDateTime(location, 2026, 3, minute == 24 ? 28 : 29, 8, 25),
      );
    }
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    test(
      '$platform respects permission denial and logout during opt-in',
      () async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final ios = platform == TargetPlatform.iOS;
        if (ios) {
          IOSFlutterLocalNotificationsPlugin.registerWith();
        } else {
          AndroidFlutterLocalNotificationsPlugin.registerWith();
        }
        const notifications = MethodChannel(
          'dexterous.com/flutter/local_notifications',
        );
        const timezone = MethodChannel('flutter_timezone');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var allowed = false;
        String? payload;
        final calls = <String>[];
        messenger.setMockMethodCallHandler(
          timezone,
          (_) async => 'Europe/Paris',
        );
        messenger.setMockMethodCallHandler(notifications, (call) async {
          calls.add(call.method);
          if (call.method == 'zonedSchedule') {
            payload = call.arguments['payload'] as String?;
          }
          if (call.method == 'cancel') payload = null;
          return switch (call.method) {
            'initialize' => !ios,
            'pendingNotificationRequests' => [
              if (payload != null) {'id': 2000, 'payload': payload},
            ],
            'requestNotificationsPermission' || 'requestPermissions' => allowed,
            'zonedSchedule' || 'cancel' => null,
            _ => throw StateError(call.method),
          };
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(timezone, null);
          messenger.setMockMethodCallHandler(notifications, null);
        });
        final reminder = DailyReminder.forTesting();
        expect(await reminder.scheduledTime(), isNull);
        expect(calls, ['initialize', 'pendingNotificationRequests']);
        expect(await reminder.enable(), isFalse);
        expect(calls, isNot(contains('zonedSchedule')));
        allowed = true;
        const selected = TimeOfDay(hour: 9, minute: 45);
        expect(await reminder.enable(time: selected), isTrue);
        expect(await reminder.scheduledTime(), selected);
        final enabling = reminder.enable();
        final cancelling = reminder.cancel();
        expect(await enabling, isTrue);
        await cancelling;
        expect(calls.reversed.take(2), ['cancel', 'zonedSchedule']);
      },
    );
  }
}
