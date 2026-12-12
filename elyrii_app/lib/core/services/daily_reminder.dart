import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as data;
import 'package:timezone/timezone.dart' as tz;

import '../config/app_constants.dart';

/// Device-only opt-in. The OS schedule is the source of truth, independent of
/// server preferences for account notifications.
class DailyReminder {
  DailyReminder._();
  @visibleForTesting
  DailyReminder.forTesting();
  static final instance = DailyReminder._();
  static const _id = 2000;
  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void> _pending = Future.value();
  bool _ready = false;

  /// A logout queued during a permission prompt must cancel the resulting alarm.
  Future<T> _run<T>(Future<T> Function() operation) {
    final result = _pending.then((_) async {
      if (!_ready) {
        final initialized = await _plugin.initialize(
          settings: const InitializationSettings(
            android: AndroidInitializationSettings('ic_notification'),
            iOS: DarwinInitializationSettings(
              requestAlertPermission: false,
              requestBadgePermission: false,
              requestSoundPermission: false,
            ),
          ),
        );
        // iOS reports the permission result (false) even on successful
        // initialization when permission requests are deferred to opt-in.
        _ready =
            initialized == true ||
            (defaultTargetPlatform == TargetPlatform.iOS &&
                initialized == false);
        if (!_ready) throw StateError('Notification initialization failed');
      }
      return operation();
    });
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<bool> isScheduled() => _run(() async {
    final requests = await _plugin.pendingNotificationRequests();
    return requests.any((request) => request.id == _id);
  });

  Future<void> cancel() => _run(() => _plugin.cancel(id: _id));

  static tz.TZDateTime nextOccurrence(tz.TZDateTime now) {
    tz.TZDateTime at(int day) => tz.TZDateTime(
      now.location,
      now.year,
      now.month,
      day,
      AppConstants.defaultNotificationHour,
      AppConstants.defaultNotificationMinute,
    );
    final today = at(now.day);
    return today.isAfter(now) ? today : at(now.day + 1);
  }

  Future<bool> enable() => _run(() async {
    final granted = defaultTargetPlatform == TargetPlatform.android
        ? await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission()
        : await _plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true);
    if (granted != true) return false;

    data.initializeTimeZones();
    final zone = tz.getLocation(
      (await FlutterTimezone.getLocalTimezone()).identifier,
    );
    await _plugin.zonedSchedule(
      id: _id,
      title: 'Une petite pause ?',
      body: 'Si tu en as envie, prends un instant pour toi.',
      scheduledDate: nextOccurrence(tz.TZDateTime.now(zone)),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'daily_pause',
          'Pause quotidienne',
          playSound: false,
          enableVibration: false,
          channelShowBadge: false,
        ),
        iOS: DarwinNotificationDetails(
          presentSound: false,
          presentBadge: false,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
    return true;
  });
}
