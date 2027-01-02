import 'dart:io';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:budget_boss/services/sms_parser_service.dart';
import 'package:another_telephony/telephony.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;
import 'package:budget_boss/core/constants/app_constants.dart';
import 'package:budget_boss/models/transaction.dart';
import 'package:budget_boss/models/wallet.dart';
import 'package:budget_boss/providers/app_provider.dart';
import 'package:budget_boss/services/database_service.dart';
import 'package:budget_boss/services/sms_source_service.dart';
import 'package:budget_boss/services/sms_tracking_service.dart';

const sim1 = SmsSimOption(id: 17, slotIndex: 0, carrier: 'MTN');
const sim2 = SmsSimOption(id: 42, slotIndex: 1, carrier: 'MTN');

SmsMessage inboxMessage(
  int? subscription,
  DateTime timestamp, {
  String? body,
  String sender = 'MoMo',
}) {
  return SmsMessage.fromMap(
    {
      'address': sender,
      'body':
          body ??
          'You have received GHS20.00 from Example. New balance: GHS50.00.',
      'date': timestamp.millisecondsSinceEpoch.toString(),
      'sub_id': subscription?.toString(),
    },
    [
      SmsColumn.ADDRESS,
      SmsColumn.BODY,
      SmsColumn.DATE,
      SmsColumn.SUBSCRIPTION_ID,
    ],
  );
}

SmsMessage liveMessage(
  int? subscription,
  DateTime timestamp, {
  String? body,
  String sender = 'MoMo',
}) => SmsMessage.fromMap({
  'originating_address': sender,
  'message_body':
      body ?? 'You have received GHS20.00 from Example. New balance: GHS50.00.',
  'timestamp': timestamp.millisecondsSinceEpoch.toString(),
  'status': '-1',
  'sub_id': subscription?.toString(),
}, INCOMING_SMS_COLUMNS);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Subscription selection', () {
    test('two SIMs on same carrier match only the chosen subscription id', () {
      final selected = SmsSourceSelection.forSim(sim2);
      expect(selected.label, 'SIM 2 • MTN');
      expect(selected.accepts(42), isTrue);
      expect(selected.accepts(17), isFalse);
      expect(
        selected.accepts(1),
        isFalse,
      ); // Slot number is not the subscription id.
      expect(selected.accepts(null), isFalse);
      expect(selected.accepts(-1), isFalse);
      expect(const SmsSourceSelection.all().accepts(null), isTrue);
    });
    test(
      'restored or corrupt preferences never broaden a restricted source',
      () async {
        SharedPreferences.setMockInitialValues({});
        final service = SmsSourceService.instance;
        expect((await service.readSelection()).isAll, isTrue);
        await service.saveSelection(SmsSourceSelection.forSim(sim2));
        final loaded = await service.readSelection();
        expect(loaded.subscriptionId, 42);
        expect(loaded.accepts(17), isFalse);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          SmsSourceService.preferenceKey,
          '{"id":-1,"label":"invalid"}',
        );
        final invalid = await service.readSelection();
        expect(invalid.canSave, isFalse);
        expect(invalid.accepts(null), isFalse);
        expect(invalid.accepts(42), isFalse);
      },
    );
    test(
      'native inbox filter uses actual id and never broadens unavailable selection',
      () {
        final filter = inboxFilterForSource(SmsSourceSelection.forSim(sim1))!;
        expect(filter.selection.trim(), 'sub_id = ?');
        expect(filter.selectionArgs, ['17']);
        expect(inboxFilterForSource(const SmsSourceSelection.all()), isNull);
        expect(
          () => inboxFilterForSource(const SmsSourceSelection.unavailable()),
          throwsStateError,
        );
      },
    );
    test(
      'inbox and foreground/background plugin decoders preserve ID and unknown values',
      () {
        final now = DateTime.now();
        expect(inboxMessage(42, now).subscriptionId, 42);
        expect(liveMessage(17, now).subscriptionId, 17);
        expect(liveMessage(42, now).subscriptionId, 42);
        expect(liveMessage(null, now).subscriptionId, isNull);
        expect(inboxMessage(-1, now).subscriptionId, isNull);
        expect(liveMessage(2147483647, now).subscriptionId, isNull);
      },
    );
    test(
      'active SIM options display real slot numbers even when both carriers match',
      () async {
        const channel = MethodChannel('budget_boss/sim');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              expect(call.method, 'getActiveSubscriptions');
              return [
                {'id': 42, 'slotIndex': 1, 'carrier': 'MTN'},
                {'id': 17, 'slotIndex': 0, 'carrier': 'MTN'},
                {'id': -1, 'slotIndex': 2, 'carrier': 'invalid'},
                {'id': 42, 'slotIndex': 1, 'carrier': 'duplicate'},
              ];
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null),
        );
        final options = await SmsSourceService.instance.activeSubscriptions();
        expect(options.map((s) => s.label).toList(), [
          'SIM 1 • MTN',
          'SIM 2 • MTN',
        ]);
        expect(options.map((s) => s.id).toList(), [17, 42]);
      },
    );
  });

  group('Real SQLite SIM ingestion', () {
    late Directory tmp;
    final db = DatabaseService();
    setUp(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      tmp = await Directory.systemTemp.createTemp('budget_boss_dual_sim_');
      await databaseFactory.setDatabasesPath(tmp.path);
      SharedPreferences.setMockInitialValues({
        AppConstants.keyNotificationsEnabled: false,
        SmsSourceService.preferenceKey: SmsSourceSelection.forSim(
          sim2,
        ).toStored(),
      });
    });
    tearDown(() async {
      await db.close();
      await tmp.delete(recursive: true);
    });
    test(
      'selected inbox ignores other and unknown subscription rows, and does not duplicate',
      () async {
        final provider = AppProvider();
        await provider.initialize();
        final now = DateTime.now();
        final source = await SmsSourceService.instance.readSelection();
        final messages = [
          inboxMessage(17, now),
          inboxMessage(null, now),
          inboxMessage(42, now),
        ];
        expect(await ingestSelectedInbox(provider, messages, source), 1);
        expect(await ingestSelectedInbox(provider, messages, source), 0);
        expect(provider.transactions.single.smsSubscriptionId, 42);
        final stored = (await db.getTransactions()).single;
        expect(stored.rawSms, matches(RegExp(r'^sha256:[a-f0-9]{64}$')));
        expect(provider.totalIncomeThisMonth, 20);
        provider.dispose();
      },
    );
    // Fictional receipts use the two observed MTN formats, with no private
    // recipient names or real transaction IDs.
    String shortMtn(String id, {String amount = '16.00'}) =>
        'Payment made for GHS $amount to EXAMPLE SHOP. Current Balance: GHS 17.77. Available Balance: GHS 17.77. Reference: example. Transaction ID: $id. Fee charged: GHS 0.00 TAX charged: GHS 0.00.';
    String longMtn(String id, {String amount = '16.00'}) =>
        'Payment made for GHS $amount to EXAMPLE SHOP Current Balance: GHS 17.77 . Available Balance: GHS 17.77. Reference: example. Transaction ID: $id. Fee charged: GHS0.00 Tax charged: 0. Download the MoMo App for a Faster & Easier Experience. Click here: https://mtnmymomo.onelink.me/XJOt/MoMo';

    test('MTN variants in either order, long-delayed repeats and re-imports count once', () async {
      final provider = AppProvider();
      await provider.initialize();
      final now = DateTime.now();
      final source = await SmsSourceService.instance.readSelection();
      final messages = [
        inboxMessage(42, now, sender: 'MobileMoney', body: longMtn('12345678901')),
        inboxMessage(42, now.add(const Duration(hours: 3)), sender: 'MobileMoney', body: shortMtn('12345678901')),
        inboxMessage(42, now, sender: 'MobileMoney', body: shortMtn('12345678902', amount: '23.00')),
        inboxMessage(42, now.add(const Duration(hours: 3)), sender: 'MobileMoney', body: longMtn('12345678902', amount: '23.00')),
      ];
      final first = await ingestSelectedInboxReport(provider, messages, source);
      expect(first.parseable, 4);
      expect(first.imported, 2);
      expect(await db.getTotalSpending(), 39);
      expect((await ingestSelectedInboxReport(provider, messages.reversed, source)).imported, 0);
      await db.close();
      await backgroundMessageHandler(liveMessage(42, now.add(const Duration(days: 1)),
        sender: 'MobileMoney', body: shortMtn('12345678901')));
      expect(await db.getTransactionCount(), 2);
      expect(await db.getTotalSpending(), 39);
      final rows = await (await db.database).query('transactions');
      expect(rows.every((row) => (row['smsReceiptKey'] as String).length == 64), isTrue);
      expect(rows.every((row) => (row['rawSms'] as String).startsWith('sha256:')), isTrue);
      provider.dispose();
    });

    test('MTN receipt IDs do not merge separate IDs, directions or known SIMs', () async {
      final provider = AppProvider();
      await provider.initialize();
      await SmsSourceService.instance.saveSelection(const SmsSourceSelection.all());
      final now = DateTime.now();
      Future<Transaction?> record(String body, int? sim) =>
          provider.processSms(body, 'MobileMoney', timestamp: now, subscriptionId: sim);
      expect(await record(shortMtn('12345678901'), 17), isNotNull);
      expect(await record(shortMtn('12345678901'), 42), isNotNull);
      expect(await record(longMtn('12345678901'), null), isNull);
      expect(await record(shortMtn('12345678902'), 42), isNotNull);
      expect(await record('You have received GHS16.00 from Example. Current Balance: GHS33.77. Transaction ID: 12345678901.', 42), isNotNull);
      expect(await db.getTransactionCount(), 4);
      expect(await db.getTotalSpending(), 48);
      expect(await db.getTotalIncome(), 16);
      provider.dispose();
    });

    test('preflight recovers hash-only legacy receipt regardless of inbox order and preserves annotations', () async {
      final provider = AppProvider();
      await provider.initialize();
      final now = DateTime.now();
      final body = shortMtn('12345678901');
      // Simulate a v5 row: only full-body digest, not the receipt ID.
      final hash = 'sha256:${sha256.convert(utf8.encode(body))}';
      await (await db.database).insert('transactions', Transaction(
        id: 'legacy', amount: 16, type: TransactionType.debit, categoryId: 'cat_1',
        merchant: 'My edited shop', date: now, rawSms: hash, provider: MomoProvider.mtn,
        smsSubscriptionId: 42, notes: 'Keep this note', balance: 17.77,
      ).toMap());
      final source = await SmsSourceService.instance.readSelection();
      final report = await ingestSelectedInboxReport(provider, [
        inboxMessage(42, now.add(const Duration(hours: 2)), sender: 'MobileMoney', body: longMtn('12345678901')),
        inboxMessage(42, now, sender: 'MobileMoney', body: body),
      ], source);
      expect(report.imported, 0);
      final retained = (await db.getTransactions()).single;
      expect(retained.id, 'legacy');
      expect(retained.merchant, 'My edited shop');
      expect(retained.notes, 'Keep this note');
      expect(await db.getTotalSpending(), 16);
      provider.dispose();
    });

    test('MTN promo exception does not weaken unsafe-link or failure filtering', () {
      final parser = SmsParserService.instance;
      final valid = longMtn('12345678901');
      expect(parser.parseSms(valid, 'MobileMoney')?.amount, 16);
      expect(parser.parseSms(valid.replaceFirst('GHS0.00 Tax', 'GHS0.50 Tax'), 'MobileMoney')?.feeAmount, .50);
      expect(parser.parseSms(valid, 'T-CASH'), isNull);
      expect(parser.parseSms(valid.replaceFirst('mtnmymomo.onelink.me', 'example.com'), 'MobileMoney'), isNull);
      expect(parser.parseSms('$valid https://example.com', 'MobileMoney'), isNull);
      expect(parser.parseSms(valid.replaceFirst('Payment made', 'Failed payment made'), 'MobileMoney'), isNull);
      expect(parser.parseSms(valid.replaceFirst('Reference: example.', 'Reference: OTP.'), 'MobileMoney'), isNull);
    });

    test(
      'Telecel T-CASH receipt imports only from SIM 2 and deduplicates',
      () async {
        final provider = AppProvider();
        await provider.initialize();
        const telecel = SmsSimOption(id: 42, slotIndex: 1, carrier: 'Telecel');
        final source = SmsSourceSelection.forSim(telecel);
        await SmsSourceService.instance.saveSelection(source);
        final now = DateTime.now();
        const body =
            '000000000000000 Confirmed. GHS12.50 paid to D000000 - Inv. Debit on 2026-01-01 at 07:00:00. Your new Telecel Cash balance is GHS100.00. You were charged GHS0.00. Your E-levy charge is GHS0.00. Reference: Example Shop.. Sendi k3k3!';
        final inbox = [
          inboxMessage(17, now, sender: 'T-CASH', body: body),
          inboxMessage(null, now, sender: 'T-CASH', body: body),
          inboxMessage(42, now, sender: 'T-CASH', body: body),
        ];
        final report = await ingestSelectedInboxReport(provider, [
          ...inbox,
          inboxMessage(
            42,
            now,
            sender: 'T-CASH',
            body: 'Your bundle purchase request is awaiting confirmation.',
          ),
          inboxMessage(42, now, sender: 'Unrelated', body: body),
        ], source);
        expect(report.selectedRows, 3);
        expect(report.recognised, 2);
        expect(report.parseable, 1);
        expect(report.imported, 1);
        final repeated = await ingestSelectedInboxReport(
          provider,
          inbox,
          source,
        );
        expect(repeated.parseable, 1);
        expect(repeated.imported, 0);
        expect(provider.transactions.single.provider, MomoProvider.vodafone);
        expect(provider.transactions.single.smsSubscriptionId, 42);
        expect(provider.transactions.single.amount, 12.5);
        const next =
            '000000000000002 Confirmed. GHS5.00 paid to Example. Your new Telecel Cash balance is GHS95.00.';
        await backgroundMessageHandler(
          liveMessage(17, now, sender: 'T-CASH', body: next),
        );
        expect(await db.getTransactionCount(), 1);
        await backgroundMessageHandler(
          liveMessage(42, now, sender: 'T-CASH', body: next),
        );
        expect(await db.getTransactionCount(), 2);
        provider.dispose();
      },
    );
    test(
      'foreground provider and background listener reject unselected or unknown SIM, including changes',
      () async {
        final provider = AppProvider();
        await provider.initialize();
        final now = DateTime.now();
        const incoming =
            'You have received GHS30 from Example. New balance: GHS80.';
        expect(
          await provider.processSms(
            incoming,
            'MoMo',
            timestamp: now,
            subscriptionId: 17,
          ),
          isNull,
        );
        expect(
          await provider.processSms(incoming, 'MoMo', timestamp: now),
          isNull,
        );
        await backgroundMessageHandler(liveMessage(17, now, body: incoming));
        await backgroundMessageHandler(liveMessage(null, now, body: incoming));
        expect(await db.getTransactionCount(), 0);
        await backgroundMessageHandler(liveMessage(42, now, body: incoming));
        expect((await db.getTransactions()).single.smsSubscriptionId, 42);
        await SmsSourceService.instance.saveSelection(
          SmsSourceSelection.forSim(sim1),
        );
        const next =
            'You have received GHS40 from Example. New balance: GHS90.';
        await backgroundMessageHandler(liveMessage(42, now, body: next));
        await backgroundMessageHandler(liveMessage(17, now, body: next));
        expect(
          (await db.getTransactions()).map((t) => t.smsSubscriptionId).toSet(),
          {17, 42},
        );
        provider.dispose();
      },
    );
    test(
      'identical messages from distinct known subscriptions stay separate, legacy unknown stays deduplicated',
      () async {
        final provider = AppProvider();
        await provider.initialize();
        await SmsSourceService.instance.saveSelection(
          const SmsSourceSelection.all(),
        );
        final now = DateTime.now();
        const body =
            'You have received GHS20.00 from Example. New balance: GHS50.00.';
        expect(
          await provider.processSms(
            body,
            'MoMo',
            timestamp: now,
            subscriptionId: 17,
          ),
          isNotNull,
        );
        expect(
          await provider.processSms(
            body,
            'MoMo',
            timestamp: now,
            subscriptionId: 42,
          ),
          isNotNull,
        );
        expect(
          await provider.processSms(
            body,
            'MoMo',
            timestamp: now,
            subscriptionId: 42,
          ),
          isNull,
        );
        expect(await provider.processSms(body, 'MoMo', timestamp: now), isNull);
        expect(provider.transactions.length, 2);
        expect(provider.totalIncomeThisMonth, 40);
        provider.dispose();
      },
    );
    test(
      'all SIMs preserves single-SIM and unknown metadata behaviour',
      () async {
        final provider = AppProvider();
        await provider.initialize();
        const all = SmsSourceSelection.all();
        await SmsSourceService.instance.saveSelection(all);
        final now = DateTime.now();
        expect(
          await ingestSelectedInbox(provider, [
            inboxMessage(17, now),
            inboxMessage(
              null,
              now,
              body:
                  'You have received GHS25 from Example B. New balance: GHS100.',
            ),
          ], all),
          2,
        );
        expect(provider.transactions.length, 2);
        provider.dispose();
      },
    );

    test('Home refresh resynchronizes selected SMS and balance-only notices without duplicate or fake spending', () async {
      final provider = AppProvider();
      await provider.initialize();
      final source = SmsSourceSelection.forSim(const SmsSimOption(id: 42, slotIndex: 1, carrier: 'Telecel'));
      await SmsSourceService.instance.saveSelection(source);
      final now = DateTime.now();
      const paid = '000000000000000 Confirmed. GHS2.00 paid to Example Shop. Your new Telecel Cash balance is GHS47.54.';
      String request(String amount) => '000000000000001 confirmed. Your bundle purchase request of GHS1.00 has been received at 08:50:13. Kindly wait for confirmation. Your new Telecel Cash balance is GHS$amount.';
      final messages = [
        inboxMessage(42, now.subtract(const Duration(minutes: 10)), sender: 'T-CASH', body: paid),
        inboxMessage(42, now.subtract(const Duration(minutes: 2)), sender: 'T-CASH', body: request('46.54')),
        inboxMessage(42, now, sender: 'T-CASH', body: request('45.54')),
        inboxMessage(17, now.add(const Duration(seconds: 1)), sender: 'T-CASH', body: request('999.00')),
      ];
      var scans = 0;
      Future<SmsImportReport> scan() async {
        scans++;
        return ingestSelectedInboxReport(provider, messages, source);
      }
      final report = await refreshDashboardWithInbox(provider, supported: true,
        hasPermission: () async => true, importInbox: scan);
      expect(report?.imported, 1);
      expect(report?.balanceUpdates, 2);
      const wallet = WalletKey(MomoProvider.vodafone, 42);
      expect(provider.walletOverview.latestReportedBalance(wallet)?.balance, 45.54);
      expect(provider.transactions.single.balance, 47.54);
      expect(provider.transactions.single.smsSubscriptionId, 42);
      expect(provider.totalSpendingThisMonth, 2);
      final repeat = await refreshDashboardWithInbox(provider, supported: true,
        hasPermission: () async => true, importInbox: scan);
      expect(repeat?.imported, 0);
      expect(repeat?.balanceUpdates, 0);
      expect(scans, 2);
      expect(await db.getTransactionCount(), 1);
      expect((await db.getBalanceSnapshots()).single.balance, 45.54);
      final newer = inboxMessage(42, now.add(const Duration(minutes: 5)),
        sender: 'T-CASH', body: 'Confirmed. GHS5.00 paid to Example Market. Your new Telecel Cash balance is GHS40.54.');
      await ingestSelectedInboxReport(provider, [newer], source);
      expect(provider.walletOverview.latestReportedBalance(wallet)?.balance, 40.54);
      expect(provider.totalSpendingThisMonth, 7);
      provider.dispose();
    });

    test('Home refresh without SMS permission only reloads saved records', () async {
      final provider = AppProvider();
      await provider.initialize();
      var scanned = false;
      final result = await refreshDashboardWithInbox(provider, supported: true,
        hasPermission: () async => false,
        importInbox: () async { scanned = true; return const SmsImportReport(); });
      expect(result, isNull);
      expect(scanned, isFalse);
      expect(provider.loadError, isNull);
      provider.dispose();
    });

    test(
      'v1 database migration retains financial records and leaves old SIM unknown',
      () async {
        final path = '${tmp.path}/budget_boss.db';
        final old = await databaseFactory.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 1,
            onCreate: (db, _) async {
              await db.execute(
                'CREATE TABLE transactions (id TEXT PRIMARY KEY, amount REAL NOT NULL, type INTEGER NOT NULL, categoryId TEXT NOT NULL, merchant TEXT NOT NULL, date TEXT NOT NULL, balance REAL, provider INTEGER NOT NULL, rawSms TEXT, notes TEXT, isManual INTEGER DEFAULT 0, categoryConfidence REAL DEFAULT 0.0, receiptPath TEXT, tags TEXT)',
              );
              await db.execute(
                'CREATE TABLE categories (id TEXT PRIMARY KEY, name TEXT NOT NULL, icon TEXT NOT NULL, color INTEGER NOT NULL, parentId TEXT, isCustom INTEGER DEFAULT 0, keywords TEXT)',
              );
              await db.execute("INSERT INTO categories VALUES('cat_11','Income','account_balance',1,NULL,0,'')");
              await db.execute(
                'CREATE TABLE budgets (id TEXT PRIMARY KEY, spent REAL)',
              );
              await db.execute(
                'CREATE TABLE savings_goals (id TEXT PRIMARY KEY, currentAmount REAL)',
              );
            },
          ),
        );
        final now = DateTime.now();
        final legacy = Transaction(
          id: 'legacy',
          amount: 20,
          type: TransactionType.credit,
          categoryId: 'cat_11',
          merchant: 'Example',
          date: now,
          provider: MomoProvider.mtn,
          rawSms:
              'You have received GHS20.00 from Example. New balance: GHS50.00.',
        );
        final row = legacy.toMap()
          ..remove('smsSubscriptionId')
          ..remove('assignedWalletId')
          ..remove('kind')..remove('feeAmount')..remove('linkedTransactionId')
          ..remove('impactCategoryId')..remove('impactMerchant');
        await old.insert('transactions', row);
        await old.insert('budgets', {'id': 'budget', 'spent': 33.0});
        await old.insert('savings_goals', {
          'id': 'goal',
          'currentAmount': 123.0,
        });
        await old.close();
        final upgraded = await db.database;
        expect(await upgraded.query('wallet_balance_snapshots'), isEmpty);
        final loaded = await db.getTransactions();
        expect(loaded.single.id, 'legacy');
        expect(loaded.single.smsSubscriptionId, isNull);
        expect(loaded.single.amount, 20);
        expect(loaded.single.kind, TransactionKind.ordinary);
        expect(loaded.single.feeAmount, 0);
        expect(await upgraded.query('custom_accounts'), isEmpty);
        expect((await upgraded.query('budgets')).single['spent'], 33.0);
        expect(
          (await upgraded.query('savings_goals')).single['currentAmount'],
          123.0,
        );
        expect(
          await db.insertTransaction(
            legacy.copyWith(id: 'reimport', smsSubscriptionId: 42),
          ),
          isFalse,
        );
      },
    );
  });
}
