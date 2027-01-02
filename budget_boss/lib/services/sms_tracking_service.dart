import 'package:another_telephony/telephony.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import '../core/constants/app_constants.dart';
import '../providers/app_provider.dart';
import '../models/transaction.dart';
import '../models/wallet.dart';
import 'database_service.dart';
import 'sms_parser_service.dart';
import 'sms_source_service.dart';
import 'categorization_service.dart';
import 'notification_service.dart';

@pragma('vm:entry-point')
Future<void> backgroundMessageHandler(SmsMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await _recordBackgroundMessage(message);
  } catch (error) {
    debugPrint('Background SMS recording failed: ${error.runtimeType}');
  }
}

Future<void> _recordBackgroundMessage(SmsMessage message) async {
  final source = await SmsSourceService.instance.readSelection();
  if (!source.accepts(message.subscriptionId)) return;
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
  if (parsed == null) {
    if (message.date == null) return;
    final balance = parser.parseBalanceOnlyNotice(body, sender);
    if (balance == null || !(await SmsSourceService.instance.readSelection()).accepts(message.subscriptionId)) return;
    await db.saveBalanceSnapshot(WalletBalanceSnapshot(
      WalletKey(parser.detectProvider(sender), normalizeSmsSubscriptionId(message.subscriptionId)), balance, timestamp));
    return;
  }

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
    smsSubscriptionId: normalizeSmsSubscriptionId(message.subscriptionId),
    categoryConfidence: confidence,
    feeAmount: parsed.feeAmount,
  );

  // A source change while the background engine was parsing must not widen it.
  if (!(await SmsSourceService.instance.readSelection()).accepts(
    message.subscriptionId,
  ))
    return;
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

    await notifications.showTransactionNotification();
  }
}

class SmsTrackingService {
  static final SmsTrackingService instance = SmsTrackingService._();
  SmsTrackingService._();

  final Telephony _telephony = Telephony.instance;
  bool _isListening = false;
  Future<SmsImportReport>? _activeImport;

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
          final source = await SmsSourceService.instance.readSelection();
          if (!source.accepts(message.subscriptionId)) return;
          final body = message.body;
          final sender = message.address;
          if (body != null && sender != null) {
            final timestamp = message.date != null
                ? DateTime.fromMillisecondsSinceEpoch(message.date!)
                : null;
            final tx = await provider.processSms(
              body,
              sender,
              timestamp: timestamp,
              subscriptionId: message.subscriptionId,
            );

            if (tx != null && provider.notificationsEnabled) {
              await NotificationService.instance.showTransactionNotification();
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

  Future<int> importHistoricalSms(AppProvider provider) async =>
      (await importHistoricalSmsReport(provider)).imported;

  Future<SmsImportReport> importHistoricalSmsReport(
    AppProvider provider, {bool requestPermission = true}
  ) {
    final current = _activeImport;
    if (current != null) return current;
    final run = _importHistoricalSmsReport(provider, requestPermission: requestPermission);
    _activeImport = run;
    return run.whenComplete(() {
      if (identical(_activeImport, run)) _activeImport = null;
    });
  }

  /// Pull-to-refresh never prompts for SMS access, and always reloads local
  /// records even when no new messages are found or the inbox is unavailable.
  Future<SmsImportReport?> refreshHome(AppProvider provider, {bool supported = true}) =>
      refreshDashboardWithInbox(
        provider,
        supported: supported,
        hasPermission: () => isSmsPermissionGranted,
        importInbox: () => importHistoricalSmsReport(provider, requestPermission: false),
      );

  Future<SmsImportReport> _importHistoricalSmsReport(
    AppProvider provider, {required bool requestPermission}
  ) async {
    final isPermissionGranted = await Permission.sms.isGranted;
    if (!isPermissionGranted) {
      if (!requestPermission) return const SmsImportReport();
      final granted = await requestPermissions();
      if (!granted) return const SmsImportReport();
    }

    // Start listening to live messages if not already
    await startListening(provider);

    final source = await SmsSourceService.instance.readSelection();
    if (!source.canSave) throw StateError('Select a valid SMS source first');

    // Apply the selection in the Android inbox query, so SMS belonging to the
    // other SIM are not even returned to Flutter. Check again in Dart.
    List<SmsMessage> messages;
    try {
      messages = await _telephony.getInboxSms(
        columns: [
          SmsColumn.ADDRESS,
          SmsColumn.BODY,
          SmsColumn.DATE,
          SmsColumn.SUBSCRIPTION_ID,
        ],
        filter: inboxFilterForSource(source),
      );
    } on PlatformException {
      // A device with no subscription column can still import all SIMs. Never
      // broaden a specific selection when the operating system cannot identify it.
      if (!source.isAll) rethrow;
      messages = await _telephony.getInboxSms(
        columns: [SmsColumn.ADDRESS, SmsColumn.BODY, SmsColumn.DATE],
      );
    }

    return ingestSelectedInboxReport(provider, messages, source);
  }
}

/// The Home entry point has an offline fallback and never requests permission.
@visibleForTesting
Future<SmsImportReport?> refreshDashboardWithInbox(
  AppProvider provider, {
  required bool supported,
  required Future<bool> Function() hasPermission,
  required Future<SmsImportReport> Function() importInbox,
}) async {
  SmsImportReport? report;
  try {
    if (!supported || !await hasPermission()) return null;
    report = await importInbox();
    return report;
  } finally {
    // The real importer already reloads the dashboard if it inserted rows or
    // newer balance snapshots. Reload even for zero changes, permission denial,
    // or a partial import failure so the last saved records remain visible.
    if (report == null || (report.imported == 0 && report.balanceUpdates == 0)) {
      await provider.refreshDashboard();
    }
  }
}

/// Keep native queries restricted to the selected subscription. Never query
/// all for an unavailable saved SIM.
@visibleForTesting
SmsFilter? inboxFilterForSource(SmsSourceSelection source) {
  if (!source.canSave) throw StateError('Select a valid SMS source first');
  return source.isAll
      ? null
      : SmsFilter.where(
          SmsColumn.SUBSCRIPTION_ID,
        ).equals(source.subscriptionId.toString());
}

/// Aggregate counts only, kept locally. A zero import can mean no SMS rows,
/// unrecognised senders, unparseable receipts, or previously recorded payments.
class SmsImportReport {
  final int selectedRows;
  final int recognised;
  final int parseable;
  final int imported;
  final int balanceUpdates;

  const SmsImportReport({
    this.selectedRows = 0,
    this.recognised = 0,
    this.parseable = 0,
    this.imported = 0,
    this.balanceUpdates = 0,
  });
}

/// Maintains the count-returning API used by onboarding and existing callers.
@visibleForTesting
Future<int> ingestSelectedInbox(
  AppProvider provider,
  Iterable<SmsMessage> messages,
  SmsSourceSelection source,
) async =>
    (await ingestSelectedInboxReport(provider, messages, source)).imported;

/// Applies the same source policy to the returned inbox rows before recording
/// anything, even on devices that return more rows than requested.
@visibleForTesting
Future<SmsImportReport> ingestSelectedInboxReport(
  AppProvider provider,
  Iterable<SmsMessage> messages,
  SmsSourceSelection source,
) async {
  if (!source.canSave) throw StateError('Select a valid SMS source first');
  int rows = 0, recognised = 0, parseable = 0, imported = 0, balanceUpdates = 0;
  final parser = SmsParserService.instance;
  // Recover existing hash-only receipt IDs before attempting any inserts,
  // regardless of the inbox order. Only validated and selected SMS qualify.
  final identities = <(String, String, int?)>[];
  for (final message in messages) {
    if (!source.accepts(message.subscriptionId) || message.date == null) continue;
    final body = message.body, sender = message.address;
    if (body == null || sender == null ||
        parser.detectProvider(sender) != MomoProvider.mtn) continue;
    final parsed = parser.parseSms(body, sender);
    if (parsed == null) continue;
    final key = SmsParserService.mtnReceiptKey(body, parsed.type);
    if (key != null) {
      identities.add((body, key, normalizeSmsSubscriptionId(message.subscriptionId)));
    }
  }
  // The source can change while the inbox is being read. Recheck it before
  // associating identities, just as the foreground importer does on insert.
  final currentSource = await SmsSourceService.instance.readSelection();
  final selectedIdentities = identities.where((entry) => currentSource.accepts(entry.$3)).toList();
  if (selectedIdentities.isNotEmpty) {
    await DatabaseService().indexExistingMtnReceipts(selectedIdentities);
  }
  for (final message in messages) {
    if (!source.accepts(message.subscriptionId)) continue;
    rows++;
    final body = message.body;
    final sender = message.address;
    if (body == null || sender == null || !parser.isMomoSms(sender)) continue;
    recognised++;
    // Undated inbox rows cannot be reliably deduplicated across refreshes.
    if (message.date == null) continue;
    final timestamp = DateTime.fromMillisecondsSinceEpoch(message.date!);
    if (parser.parseSms(body, sender, timestamp: timestamp) == null) {
      if (await provider.recordBalanceNotice(
        body, sender, timestamp: timestamp, subscriptionId: message.subscriptionId, refresh: false,
      )) balanceUpdates++;
      continue;
    }
    parseable++;
    final tx = await provider.processSms(
      body,
      sender,
      timestamp: timestamp,
      subscriptionId: message.subscriptionId,
      refresh: false,
    );
    if (tx != null) imported++;
  }
  if (imported > 0 || balanceUpdates > 0) await provider.refreshDashboard();
  return SmsImportReport(
    selectedRows: rows,
    recognised: recognised,
    parseable: parseable,
    imported: imported,
    balanceUpdates: balanceUpdates,
  );
}
