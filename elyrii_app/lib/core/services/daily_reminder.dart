import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as data;
import 'package:timezone/timezone.dart' as tz;

import '../config/app_constants.dart';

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
  Future<void>? _pending;
  bool _ready = false;

  Future<T> _run<T>(Future<T> Function() operation) {
    final result = (_pending ?? Future<void>.value()).then((_) async {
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
        _ready =
            initialized == true ||
            (defaultTargetPlatform == TargetPlatform.iOS &&
                initialized == false);
        if (!_ready) throw StateError('Notification initialization failed');
      }
      return operation();
    });
    late final Future<void> tail;
    tail = result.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_pending, tail)) _pending = null;
    });
    _pending = tail;
    return result;
  }

  static const defaultTime = TimeOfDay(
    hour: AppConstants.defaultNotificationHour,
    minute: AppConstants.defaultNotificationMinute,
  );

  Future<TimeOfDay?> scheduledTime() => _run(() async {
    final requests = await _plugin.pendingNotificationRequests();
    final pending = requests.where((request) => request.id == _id).firstOrNull;
    if (pending == null) return null;
    final minutes = int.tryParse(pending.payload ?? '');
    if (minutes == null || minutes < 0 || minutes >= 1440) return defaultTime;
    return TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
  });

  Future<void> cancel() => _run(() => _plugin.cancel(id: _id));

  static tz.TZDateTime nextOccurrence(
    tz.TZDateTime now, {
    TimeOfDay time = defaultTime,
  }) {
    tz.TZDateTime at(int day) => tz.TZDateTime(
      now.location,
      now.year,
      now.month,
      day,
      time.hour,
      time.minute,
    );
    final today = at(now.day);
    return today.isAfter(now) ? today : at(now.day + 1);
  }

  Future<bool> enable({TimeOfDay time = defaultTime}) => _run(() async {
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
      scheduledDate: nextOccurrence(tz.TZDateTime.now(zone), time: time),
      payload: (time.hour * 60 + time.minute).toString(),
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
