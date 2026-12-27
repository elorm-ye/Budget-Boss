import 'package:another_telephony/telephony.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import '../core/constants/app_constants.dart';
import '../providers/app_provider.dart';
import '../models/transaction.dart';
import 'database_service.dart';
import 'sms_parser_service.dart';
import 'categorization_service.dart';
import 'notification_service.dart';

@pragma('vm:entry-point')
void backgroundMessageHandler(SmsMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await _recordBackgroundMessage(message);
  } catch (error) {
    debugPrint('Background SMS recording failed: ${error.runtimeType}');
  }
}

Future<void> _recordBackgroundMessage(SmsMessage message) async {
  final body = message.body;
  final sender = message.address;
  if (body == null || sender == null) return;

  final parser = SmsParserService.instance;
  if (!parser.isMomoSms(sender)) return;

  final db = DatabaseService();

  final timestamp = message.date != null
      ? DateTime.fromMillisecondsSinceEpoch(message.date!)
      : DateTime.now();

  final parsed = parser.parseSms(body, sender, timestamp: timestamp);
  if (parsed == null) return;

  final categories = await db.getCategories();
  final categorizer = CategorizationService.instance;
  categorizer.updateCategories(categories);

  final (catId, confidence) = categorizer.categorize(
    parsed.merchant,
    parsed.amount,
    isCredit: parsed.type == TransactionType.credit,
  );

  final transaction = Transaction(
    id: db.generateId(),
    amount: parsed.amount,
    type: parsed.type,
    categoryId: catId,
    merchant: parsed.merchant,
    date: parsed.timestamp,
    balance: parsed.balance,
    provider: parsed.provider,
    rawSms: parsed.rawSms,
    categoryConfidence: confidence,
  );

  if (!await db.insertTransaction(transaction)) return;

  // Show notification if enabled in SharedPreferences
  final prefs = await SharedPreferences.getInstance();
  final notifyEnabled =
      prefs.getBool(AppConstants.keyNotificationsEnabled) ?? true;
  if (notifyEnabled) {
    final notifications = NotificationService.instance;
    try {
      await notifications.initialize();
    } catch (_) {
      return;
    }

    final formattedAmount = 'GH₵${transaction.amount.toStringAsFixed(2)}';
    final isCredit = transaction.type == TransactionType.credit;
    final title = isCredit ? 'Funds Received 💰' : 'Spent $formattedAmount 💸';
    final notificationBody = isCredit
        ? 'Received $formattedAmount from ${transaction.merchant}'
        : 'Recorded spending at ${transaction.merchant}';

    await notifications.showTransactionNotification(
      title: title,
      body: notificationBody,
    );
  }
}

class SmsTrackingService {
  static final SmsTrackingService instance = SmsTrackingService._();
  SmsTrackingService._();

  final Telephony _telephony = Telephony.instance;
  bool _isListening = false;

  Future<bool> requestPermissions() async {
    final status = await Permission.sms.request();
    return status.isGranted;
  }

  Future<bool> get isSmsPermissionGranted async {
    return await Permission.sms.isGranted;
  }

  Future<void> startListening(AppProvider provider) async {
    if (_isListening) return;

    final isPermissionGranted = await Permission.sms.isGranted;
    if (!isPermissionGranted) return;

    _telephony.listenIncomingSms(
      onNewMessage: (SmsMessage message) async {
        try {
          final body = message.body;
          final sender = message.address;
          if (body != null && sender != null) {
            final timestamp = message.date != null
                ? DateTime.fromMillisecondsSinceEpoch(message.date!)
                : DateTime.now();
            final tx = await provider.processSms(
              body,
              sender,
              timestamp: timestamp,
            );

            if (tx != null && provider.notificationsEnabled) {
              final formattedAmount = 'GH₵${tx.amount.toStringAsFixed(2)}';
              final isCredit = tx.type == TransactionType.credit;
              final title = isCredit
                  ? 'Funds Received 💰'
                  : 'Spent $formattedAmount 💸';
              final notificationBody = isCredit
                  ? 'Received $formattedAmount from ${tx.merchant}'
                  : 'Recorded spending at ${tx.merchant}';

              await NotificationService.instance.showTransactionNotification(
                title: title,
                body: notificationBody,
              );
            }
          }
        } catch (error) {
          debugPrint('Foreground SMS recording failed: ${error.runtimeType}');
        }
      },
      onBackgroundMessage: backgroundMessageHandler,
    );
    _isListening = true;
  }

  Future<int> importHistoricalSms(AppProvider provider) async {
    final isPermissionGranted = await Permission.sms.isGranted;
    if (!isPermissionGranted) {
      final granted = await requestPermissions();
      if (!granted) return 0;
    }

    // Start listening to live messages if not already
    await startListening(provider);

    // Query messages
    final messages = await _telephony.getInboxSms(
      columns: [SmsColumn.ADDRESS, SmsColumn.BODY, SmsColumn.DATE],
    );

    int importCount = 0;
    for (final message in messages) {
      final body = message.body;
      final sender = message.address;
      if (body != null && sender != null) {
        final timestamp = message.date != null
            ? DateTime.fromMillisecondsSinceEpoch(message.date!)
            : DateTime.now();
        final tx = await provider.processSms(
          body,
          sender,
          timestamp: timestamp,
          refresh: false,
        );
        if (tx != null) {
          importCount++;
        }
      }
    }
    if (importCount > 0) await provider.refreshDashboard();
    return importCount;
  }
}
