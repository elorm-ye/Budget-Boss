import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  static final NotificationService instance = NotificationService._();
  NotificationService._();

  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  Future<void> initialize() async {
    tz.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Africa/Accra'));
    } catch (_) {}

    const androidSettings = AndroidInitializationSettings('ic_notification');
    const initSettings = InitializationSettings(android: androidSettings);
    await _notificationsPlugin.initialize(initSettings);
  }

  Future<bool> permissionGranted() async {
    final android = _notificationsPlugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.areNotificationsEnabled() ?? false;
  }

  Future<bool> requestPermission() async {
    if (await permissionGranted()) return true;
    final AndroidFlutterLocalNotificationsPlugin? androidImplementation =
        _notificationsPlugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    final granted = await androidImplementation?.requestNotificationsPermission();
    return granted == true && await permissionGranted();
  }

  Future<void> showTransactionNotification() async {
    const androidDetails = AndroidNotificationDetails(
      'momo_transactions',
      'MoMo Transactions',
      channelDescription: 'Notifications for tracked mobile money transactions',
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.secret,
    );
    const details = NotificationDetails(android: androidDetails);
    await _notificationsPlugin.show(
      2 + (DateTime.now().millisecondsSinceEpoch % 2147483645),
      'Budget Boss',
      'Open the app to review your latest activity.',
      details,
    );
  }

  Future<bool> hasDailySummary() async {
    final pending = await _notificationsPlugin.pendingNotificationRequests();
    return pending.any((notification) => notification.id == 1);
  }

  Future<void> scheduleDailySummary() async {
    final tz.TZDateTime now = tz.TZDateTime.now(tz.local);
    // Schedule for 8 PM (20:00)
    tz.TZDateTime scheduledDate = tz.TZDateTime(tz.local, now.year, now.month, now.day, 20, 0);
    if (scheduledDate.isBefore(now)) {
      scheduledDate = scheduledDate.add(const Duration(days: 1));
    }

    const androidDetails = AndroidNotificationDetails(
      'daily_summary',
      'Daily Summary',
      channelDescription: 'Get a recap of your daily spending limits each evening',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      visibility: NotificationVisibility.secret,
    );
    const details = NotificationDetails(android: androidDetails);
    final android = _notificationsPlugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(const AndroidNotificationChannel(
      'daily_summary', 'Daily Summary',
      description: 'Get a recap of your daily spending limits each evening',
      importance: Importance.defaultImportance,
    ));

    await _notificationsPlugin.zonedSchedule(
      1, // ID for daily summary
      'Daily Spending Recap 📊',
      'Open Budget Boss to see your spending recap and budget status for today.',
      scheduledDate,
      details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time,
    );
    if (!await hasDailySummary()) {
      throw StateError('Daily reminder was not retained by Android');
    }
  }

  Future<void> cancelDailySummary() async {
    await _notificationsPlugin.cancel(1);
  }
}
