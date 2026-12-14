import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'app_actions_service.dart';

/// Evening local notification: "did you drive today?"
abstract final class LogReminderService {
  static const int _notificationId = 1;
  static const String _scheduledKey = 'rwa_log_reminder_scheduled';
  static const int _hour = 20;

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static bool _initialized = false;

  static Future<void> initialize() async {
    if (kIsWeb || _initialized) return;
    try {
      tzdata.initializeTimeZones();
      await _setLocalLocation();

      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const ios = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      await _plugin.initialize(
        settings: const InitializationSettings(android: android, iOS: ios),
        onDidReceiveNotificationResponse: _onTap,
      );

      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) {
        AppActionsService.instance.requestMileageTab();
      }

      _initialized = true;
    } catch (e, stack) {
      debugPrint('Log reminder init failed: $e');
      await Sentry.captureException(e, stackTrace: stack);
    }
  }

  static Future<void> requestAndSchedule() async {
    if (kIsWeb) return;
    await initialize();
    if (!_initialized) return;

    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_scheduledKey) == true) return;

    final allowed = await _requestPermission();
    await prefs.setBool(_scheduledKey, true);
    if (!allowed) return;

    try {
      await _scheduleDaily();
    } catch (e, stack) {
      debugPrint('Log reminder schedule failed: $e');
      await Sentry.captureException(e, stackTrace: stack);
    }
  }

  static Future<void> _setLocalLocation() async {
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (e) {
      debugPrint('Log reminder timezone fallback: $e');
    }
  }

  static Future<bool> _requestPermission() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) {
      return await ios.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    }
    return false;
  }

  static Future<void> _scheduleDaily() async {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(tz.local, now.year, now.month, now.day, _hour);
    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }

    await _plugin.zonedSchedule(
      id: _notificationId,
      title: 'Log your mileage',
      body: 'Did you drive today? Log start and end mileage for your deduction.',
      scheduledDate: scheduled,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'mileage_log',
          'Mileage reminders',
          channelDescription: 'Daily reminder to log mileage',
        ),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  static void _onTap(NotificationResponse response) {
    AppActionsService.instance.requestMileageTab();
  }
}
