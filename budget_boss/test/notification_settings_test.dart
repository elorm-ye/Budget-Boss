import 'package:budget_boss/core/constants/app_constants.dart';
import 'package:budget_boss/providers/app_provider.dart';
import 'package:budget_boss/services/notification_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  late bool allowed;
  late bool promptGrants;
  late bool failSchedule;
  late bool pending;
  late int requests;
  late int schedules;
  late AppProvider provider;

  setUp(() async {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    SharedPreferences.setMockInitialValues({});
    allowed = false;
    promptGrants = false;
    failSchedule = false;
    pending = false;
    requests = 0;
    schedules = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'initialize': return true;
        case 'areNotificationsEnabled': return allowed;
        case 'requestNotificationsPermission':
          requests++;
          allowed = promptGrants;
          return allowed;
        case 'createNotificationChannel': return null;
        case 'zonedSchedule':
          schedules++;
          if (failSchedule) throw PlatformException(code: 'schedule_error');
          final args = call.arguments as Map;
          expect(args['id'], 1);
          expect(args['matchDateTimeComponents'], isNotNull);
          pending = true;
          return null;
        case 'pendingNotificationRequests':
          return pending ? [{'id': 1, 'title': 'Daily Spending Recap'}] : [];
        case 'cancel':
          pending = false;
          return null;
        default: throw MissingPluginException(call.method);
      }
    });
    await NotificationService.instance.initialize();
    provider = AppProvider();
  });

  tearDown(() {
    provider.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('Android permission denial is not presented as an enabled reminder', () async {
    expect(provider.notificationsEnabled, isFalse);
    expect(await provider.toggleDailySummary(), NotificationChange.permissionDenied);
    expect(provider.dailySummaryEnabled, isFalse);
    expect(schedules, 0);
    expect(requests, 1);
  });

  test('a granted Android permission schedules the reminder without another prompt', () async {
    allowed = true;
    expect(await provider.toggleDailySummary(), NotificationChange.success);
    expect(provider.dailySummaryEnabled, isTrue);
    expect(requests, 0);
    expect(pending, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(AppConstants.keyDailySummaryEnabled), isTrue);
    expect(await provider.toggleDailySummary(), NotificationChange.success);
    expect(pending, isFalse);
    expect(provider.dailySummaryEnabled, isFalse);
    expect(await provider.toggleDailySummary(), NotificationChange.success);
    expect(pending, isTrue);
  });

  test('scheduling errors are distinct from permission denial and recoverable', () async {
    promptGrants = true;
    failSchedule = true;
    expect(await provider.toggleDailySummary(), NotificationChange.schedulingFailed);
    expect(provider.dailySummaryEnabled, isFalse);
    expect(allowed, isTrue);
    failSchedule = false;
    expect(await provider.toggleDailySummary(), NotificationChange.success);
    expect(provider.dailySummaryEnabled, isTrue);
  });

  test('missing reminder is reconciled and transaction toggle is independent', () async {
    allowed = true;
    expect(await provider.toggleDailySummary(), NotificationChange.success);
    expect(await provider.toggleNotifications(), NotificationChange.success);
    expect(provider.notificationsEnabled, isFalse);
    expect(provider.dailySummaryEnabled, isTrue);
    pending = false;
    await provider.refreshNotificationStatus();
    expect(pending, isTrue);
    expect(provider.dailySummaryEnabled, isTrue);
    allowed = false;
    await provider.refreshNotificationStatus();
    expect(provider.dailySummaryEnabled, isFalse);
    allowed = true;
    await provider.refreshNotificationStatus();
    expect(provider.dailySummaryEnabled, isTrue);
  });
}
