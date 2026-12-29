import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;
import 'package:budget_boss/models/transaction.dart';
import 'package:budget_boss/models/wallet.dart';
import 'package:budget_boss/providers/app_provider.dart';
import 'package:budget_boss/services/database_service.dart';
import 'package:budget_boss/services/sms_source_service.dart';

const mtn = WalletKey(MomoProvider.mtn, 17);
const telecel = WalletKey(MomoProvider.vodafone, 42);
const secondMtn = WalletKey(MomoProvider.mtn, 82);
const unknownTelecel = WalletKey(MomoProvider.vodafone, null);
const mtnCarrier = WalletKey.carrier(MomoProvider.mtn);
const telecelCarrier = WalletKey.carrier(MomoProvider.vodafone);
final now = DateTime(2026, 12, 27, 12);

Transaction rec(
  String id,
  WalletKey key,
  DateTime date,
  double amount, {
  double? balance,
  bool debit = false,
  bool manual = false,
  String? assigned,
}) => Transaction(
  id: id,
  amount: amount,
  type: debit ? TransactionType.debit : TransactionType.credit,
  categoryId: 'cat_1',
  merchant: id,
  date: date,
  balance: balance,
  provider: key.provider,
  smsSubscriptionId: key.subscriptionId,
  isManual: manual,
  assignedWalletId: assigned,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'balance is latest receipt per real SIM; excludes ambiguous legacy and cash',
    () {
      final records = [
        rec(
          'telecel old',
          telecel,
          now.subtract(const Duration(days: 1)),
          100,
          balance: 100,
        ),
        rec('mtn', mtn, now, 80, balance: 80),
        rec('other mtn', secondMtn, now, 25, balance: 25),
        rec('telecel new', telecel, now, 20, balance: 80, debit: true),
        rec(
          'later no balance',
          telecel,
          now.add(const Duration(minutes: 1)),
          4,
          debit: true,
        ),
        rec('unknown', unknownTelecel, now, 50, balance: 999),
        rec('cash', WalletKey.unassigned, now, 13, balance: 999, manual: true),
        rec(
          'manual assigned',
          WalletKey.unassigned,
          now.add(const Duration(minutes: 2)),
          7,
          balance: 999,
          manual: true,
          assigned: telecel.id,
          debit: true,
        ),
      ];
      final wallets = WalletOverview(records, activeSims: const [
        SmsSimOption(id: 17, slotIndex: 0, carrier: 'MTN'),
        SmsSimOption(id: 82, slotIndex: 1, carrier: 'MTN'),
        SmsSimOption(id: 42, slotIndex: 2, carrier: 'Telecel'),
      ]);
      expect(wallets.keys.toSet(), {mtn, telecel, secondMtn, WalletKey.unassigned});
      expect(wallets.latestReceipt(telecel)?.id, 'telecel new');
      expect(wallets.latestReceipt(mtn)?.balance, 80);
      expect(wallets.latestReceipt(secondMtn)?.balance, 25);
      expect(wallets.latestReceipt(unknownTelecel)?.balance, 80); // unknown receipt excluded from current balance
      expect(wallets.latestReceipt(WalletKey.unassigned), isNull);
      expect(wallets.combinedReportedBalance, 185);
      expect(wallets.reportedCount, 3);
      expect(wallets.recordsFor(null).length, 8);
      expect(wallets.monthly(telecel, now: now).income, 150);
      expect(wallets.monthly(telecel, now: now).expenses, 31);
      expect(wallets.monthly(null, now: now).income, 268);
      expect(wallets.monthly(null, now: now).expenses, 31);
    },
  );
  test('active slots label empty wallets without reassigning old records', () {
    final wallets = WalletOverview(
      [rec('legacy', unknownTelecel, now, 50, balance: 50)],
      activeSims: const [
        SmsSimOption(id: 17, slotIndex: 0, carrier: 'MTN GH'),
        SmsSimOption(id: 42, slotIndex: 1, carrier: 'Telecel'),
      ],
    );
    expect(wallets.keys.toSet(), {mtn, telecel});
    expect(telecel.label(wallets.sims), 'Telecel Cash • SIM 2');
    expect(wallets.recordsFor(telecel).single.smsSubscriptionId, isNull);
    expect(wallets.combinedReportedBalance, isNull);
    expect(wallets.reportedCount, 0);
    expect(WalletKey.fromId(telecel.id), telecel);
    expect(WalletKey.fromId('vodafone:-1'), isNull);
    expect(WalletKey.fromId('unknown:42'), isNull);
    expect(WalletKey.fromId('nonsense:42'), isNull);
  });
  test(
    'date window excludes previous month and same-network SIMs remain independent',
    () {
      final data = WalletOverview([
        rec('last month', mtn, DateTime(2026, 11, 30), 200, balance: 200),
        rec('this month', mtn, now, 10, debit: true),
        rec('other sim', secondMtn, now, 40, debit: true),
      ], activeSims: const [
        SmsSimOption(id: 17, slotIndex: 0, carrier: 'MTN'),
        SmsSimOption(id: 82, slotIndex: 1, carrier: 'MTN'),
      ]);
      expect(data.monthly(mtn, now: now).income, 0);
      expect(data.monthly(mtn, now: now).expenses, 10);
      expect(data.monthly(secondMtn, now: now).expenses, 40);
      expect(data.monthly(null, now: now).expenses, 50);
    },
  );

  test('seven historical Android profiles collapse into two carrier views without double counting', () {
    final entries = [
      for (var id = 1; id <= 4; id++)
        rec('mtn-$id', WalletKey(MomoProvider.mtn, id),
          now.add(Duration(minutes: id)), 1, balance: id * 10.0),
      for (var id = 5; id <= 7; id++)
        rec('telecel-$id', WalletKey(MomoProvider.vodafone, id),
          now.subtract(Duration(minutes: id)), 1, balance: id * 10.0),
      rec('unknown newer', unknownTelecel, now.add(const Duration(days: 1)), 1, balance: 900),
    ];
    final wallets = WalletOverview(entries, balanceSnapshots: [
      WalletBalanceSnapshot(const WalletKey(MomoProvider.vodafone, 5), 45.54, now),
    ]);
    expect(wallets.activeSimsVerified, isFalse);
    expect(wallets.keys.toSet(), {mtnCarrier, telecelCarrier});
    expect(wallets.reportedCount, 2);
    expect(wallets.combinedReportedBalance, 85.54);
    expect(wallets.latestReportedBalance(mtnCarrier)?.balance, 40);
    expect(wallets.latestReportedBalance(telecelCarrier)?.balance, 45.54);
    expect(wallets.recordsFor(mtnCarrier).length, 4);
    expect(wallets.recordsFor(telecelCarrier).length, 4);
    expect(wallets.recordsFor(null).length, 8);
    expect(entries.map((t) => t.smsSubscriptionId), containsAll([1,2,3,4,5,6,7]));
    expect(WalletKey.fromId(mtnCarrier.id), mtnCarrier);
    expect(wallets.label(mtnCarrier), 'MTN MoMo');
  });
  test('two verified same-network SIMs stay separate; old profiles excluded from current total', () {
    final wallets = WalletOverview([
      rec('current sim1', mtn, now, 5, balance: 35),
      rec('current sim2', secondMtn, now, 5, balance: 22),
      rec('old MTN profile', const WalletKey(MomoProvider.mtn, 99), now.add(const Duration(minutes: 1)), 5, balance: 999),
      rec('unknown profile', const WalletKey(MomoProvider.mtn, null), now, 5, balance: 1000),
    ], activeSims: const [
      SmsSimOption(id: 17, slotIndex: 0, carrier: 'MTN'),
      SmsSimOption(id: 82, slotIndex: 1, carrier: 'MTN'),
    ]);
    expect(wallets.identified.toSet(), {mtn, secondMtn});
    expect(wallets.combinedReportedBalance, 57);
    expect(wallets.recordsFor(mtn).single.id, 'current sim1');
    expect(wallets.recordsFor(secondMtn).single.id, 'current sim2');
    expect(wallets.recordsFor(mtnCarrier).length, 2);
    expect(wallets.label(mtnCarrier), contains('historical'));
  });
  test('unmapped or overlapping slot metadata cannot multiply balances', () {
    final wallets = WalletOverview([
      rec('old', mtn, now.subtract(const Duration(days: 1)), 5, balance: 99),
      rec('latest', secondMtn, now, 5, balance: 22),
    ], activeSims: const [
      SmsSimOption(id: 17, slotIndex: 0, carrier: 'MTN'),
      SmsSimOption(id: 82, slotIndex: 0, carrier: 'MTN'),
      SmsSimOption(id: 99, slotIndex: -1, carrier: 'MTN'),
    ]);
    expect(wallets.activeSimsVerified, isFalse);
    expect(wallets.keys, [mtnCarrier]);
    expect(wallets.combinedReportedBalance, 22);
  });
  test('a replaced SIM’s historical balance cannot inflate an exact current balance', () {
    final wallets = WalletOverview([
      rec('current', mtn, now, 20, balance: 30),
      rec('historical newer timestamp', const WalletKey(MomoProvider.mtn, 55), now.add(const Duration(minutes: 3)), 5, balance: 999),
      rec('inactive Telecel', const WalletKey(MomoProvider.vodafone, 5), now, 5, balance: 100),
    ], activeSims: const [
      SmsSimOption(id: 17, slotIndex: 0, carrier: 'MTN'),
      SmsSimOption(id: 42, slotIndex: 1, carrier: 'Telecel'),
    ]);
    expect(wallets.keys.toSet(), {mtn, telecel});
    expect(wallets.latestReportedBalance(mtn)?.balance, 30);
    expect(wallets.latestReportedBalance(telecel)?.balance, 100);
    expect(wallets.hasVerifiedCurrentBalance(telecel), isFalse);
    expect(wallets.reportedCount, 1);
    expect(wallets.combinedReportedBalance, 30);
    expect(wallets.recordsFor(mtn).length, 2);
  });

  test(
    'assigned manual entry persists independently of SMS provenance',
    () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final tmp = await Directory.systemTemp.createTemp('wallet_test_');
      final db = DatabaseService();
      await db.close();
      await databaseFactory.setDatabasesPath(tmp.path);
      SharedPreferences.setMockInitialValues({});
      final provider = AppProvider();
      try {
        await provider.initialize();
        final date = DateTime.now();
        await provider.addTransaction(
          rec('real', telecel, date, 50, balance: 50),
        );
        await provider.addTransaction(
          rec('mtn receipt', mtn, date, 100, balance: 100),
        );
        provider.selectWallet(telecel);
        await provider.addManualTransaction(
          amount: 10,
          type: TransactionType.debit,
          categoryId: 'cat_1',
          merchant: 'manual',
          wallet: telecel,
        );
        final rows = await db.getTransactions();
        expect(rows.length, 3);
        final manual = rows.singleWhere((r) => r.isManual);
        expect(manual.assignedWalletId, telecel.id);
        expect(manual.smsSubscriptionId, isNull);
        expect(manual.provider, MomoProvider.unknown);
        expect(provider.walletTransactions.length, 2);
        expect(provider.walletOverview.monthly(telecel).expenses, 10);
        expect(provider.walletOverview.combinedReportedBalance, 150);
        provider.selectWallet(mtn);
        expect(provider.walletTransactions.single.id, 'mtn receipt');
        provider.selectWallet(null);
        expect(provider.walletTransactions.length, 3);
        expect(provider.totalSpendingThisMonth, 10);
      } finally {
        provider.dispose();
        await db.close();
        await tmp.delete(recursive: true);
      }
    },
  );
}
