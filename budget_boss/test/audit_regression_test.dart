import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' hide Transaction;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;
import 'package:budget_boss/models/transaction.dart';
import 'package:budget_boss/models/budget.dart';
import 'package:budget_boss/models/savings_goal.dart';
import 'package:budget_boss/models/analytics_summary.dart';
import 'package:budget_boss/providers/app_provider.dart';
import 'package:budget_boss/services/database_service.dart';
import 'package:budget_boss/services/sms_parser_service.dart';

Transaction record(
  String id,
  DateTime date,
  double amount, {
  TransactionType type = TransactionType.debit,
  String? rawSms,
}) => Transaction(
  id: id,
  amount: amount,
  type: type,
  categoryId: 'cat_1',
  merchant: 'Fictional shop',
  date: date,
  rawSms: rawSms,
  provider: MomoProvider.mtn,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final parser = SmsParserService.instance;
  group('SMS parser guardrails', () {
    test(
      'rejects unknown senders and balance-only, failed and pending notices',
      () {
        expect(parser.isMomoSms('notMTNfake'), isFalse);
        expect(
          parser.parseSms('You have sent GHS50 to Test.', 'random'),
          isNull,
        );
        for (final body in [
          'Your wallet balance is GHS250.00',
          'You received an OTP. Balance: GHS50.',
          'Payment of GHS100 failed. Balance: GHS200.',
          'Pending payment of GHS100.',
          'You sent a message. Balance GHS500.',
          'You have sent GHS-50 to Test.',
        ]) {
          expect(parser.parseSms(body, 'MTN'), isNull, reason: body);
        }
      },
    );
    test(
      'normalises provider aliases and protects amount from fee and balance',
      () {
        final tx = parser.parseSms(
          'You have paid GH₵1,234.50 to Fictional Shop. Fee: GH₵2.00. New balance: GH₵500.00.',
          'Telecel-Cash',
        )!;
        expect(tx.provider, MomoProvider.vodafone);
        expect(tx.amount, 1234.50);
        expect(tx.balance, 500);
        expect(tx.merchant, 'Fictional Shop');
      },
    );
    test(
      'extracts recipient from sent/received amounts and accepts final punctuation',
      () {
        final tx = parser.parseSms(
          'You have received GHS200.00 from Example Sender. New balance: GHS650.00.',
          'AT Money',
        )!;
        expect(tx.type, TransactionType.credit);
        expect(tx.merchant, 'Example Sender');
        expect(tx.balance, 650);
        expect(
          parser.parseSms('You have sent GHS20.00 to Example.', 'MoMo')!.amount,
          20,
        );
      },
    );
    test('recognises actual T-CASH confirmed debit receipt format', () {
      const body =
          '000000000000000 Confirmed. GHS12.50 paid to D000000 - Inv. Debit on 2026-01-01 at 07:00:00. Your new Telecel Cash balance is GHS100.00. You were charged GHS0.00. Your E-levy charge is GHS0.00. Reference: Example Shop.. Sendi k3k3!';
      for (final sender in ['T-CASH', 't cash', 'TCASH']) {
        final tx = parser.parseSms(body, sender)!;
        expect(tx.type, TransactionType.debit);
        expect(tx.provider, MomoProvider.vodafone);
        expect(tx.amount, 12.50);
        expect(tx.balance, 100.00);
      }
      expect(parser.parseSms(body, 'Fake-T-CASH'), isNull);
    });
    test('T-CASH pending bundle requests are not treated as completed debits', () {
      const request =
          '000000000000001 confirmed. Your bundle purchase request of GHS2.00 on 2026-01-01 has been received at 08:00:00. Kindly wait for confirmation. Your new Telecel Cash balance is GHS98.00.';
      expect(parser.parseSms(request, 'T-CASH'), isNull);
      expect(
        parser
            .parseSms(
              'Bundle purchase of GHS2.00 confirmed. Your new Telecel Cash balance is GHS98.00.',
              'T-CASH',
            )
            ?.amount,
        2.00,
      );
    });
    test('reported balance notice never fabricates a payment', () {
      const request = 'Confirmed. Your bundle purchase request of GHS1.00 has been received. Kindly wait for confirmation. Your new Telecel Cash balance is GHS45.54.';
      expect(parser.parseSms(request, 'T-CASH'), isNull);
      expect(parser.parseBalanceOnlyNotice(request, 'T-CASH'), 45.54);
      expect(parser.parseBalanceOnlyNotice(request, 'MoMo'), isNull);
      expect(parser.parseBalanceOnlyNotice(request, 'Unrelated'), isNull);
      expect(parser.parseBalanceOnlyNotice('Your wallet balance is GHS25.00', 'MoMo'), 25);
      expect(parser.parseBalanceOnlyNotice('Your wallet balance is GHS25.00. Failed payment.', 'MoMo'), isNull);
      expect(parser.parseBalanceOnlyNotice('Pending payment. Your wallet balance is GHS25.00', 'MoMo'), isNull);
    });
    test('does not guess ambiguous incoming/outgoing directions', () {
      expect(parser.parseSms('Money sent and received: GHS50.', 'MTN'), isNull);
      expect(parser.parseSms('Transaction reversal GHS50.', 'MoMo'), isNull);
      expect(
        parser.parseSms('Amount: GHS50.00. Balance: GHS450', 'MoMo'),
        isNull,
      );
    });
  });
  group('Analytics date periods', () {
    test(
      'uses the selected calendar boundaries for all totals and merchant/category data',
      () {
        final now = DateTime(2026, 12, 27);
        final txs = [
          record('a', DateTime(2026, 12, 1), 100),
          record('b', DateTime(2026, 12, 31, 23, 59, 59, 999, 999), 20),
          record('c', DateTime(2026, 11, 30, 23, 59, 59), 50),
          record('d', DateTime(2026, 10, 15), 30),
          record('e', DateTime(2026, 9, 30), 90),
          record(
            'f',
            DateTime(2026, 12, 10),
            500,
            type: TransactionType.credit,
          ),
          record('g', DateTime(2027, 1, 1), 99),
        ];
        final current = AnalyticsSummary.fromTransactions(
          txs,
          AnalyticsPeriod.thisMonth,
          now: now,
        );
        final prior = AnalyticsSummary.fromTransactions(
          txs,
          AnalyticsPeriod.lastMonth,
          now: now,
        );
        final quarter = AnalyticsSummary.fromTransactions(
          txs,
          AnalyticsPeriod.threeMonths,
          now: now,
        );
        expect(current.expenses, 120);
        expect(current.income, 500);
        expect(prior.expenses, 50);
        expect(prior.income, 0);
        expect(quarter.expenses, 200);
        expect(quarter.spending['cat_1'], 200);
        expect(quarter.merchants.single['count'], 4);
      },
    );
  });
  group('SQLite financial integrity', () {
    late Directory tmp;
    final db = DatabaseService();
    setUp(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      tmp = await Directory.systemTemp.createTemp('budget_boss_audit_');
      await databaseFactory.setDatabasesPath(tmp.path);
      await db.database;
      SharedPreferences.setMockInitialValues({});
    });
    tearDown(() async {
      await db.close();
      await tmp.delete(recursive: true);
    });
    test(
      'budgets use debit records in their own period, including edits and deletions',
      () async {
        final now = DateTime.now();
        final start = DateTime(now.year, now.month, 1);
        final end = DateTime(
          now.year,
          now.month + 1,
          1,
        ).subtract(const Duration(microseconds: 1));
        final budget = Budget(
          id: 'b',
          categoryId: 'cat_1',
          amount: 250,
          period: BudgetPeriod.monthly,
          startDate: start,
          endDate: end,
        );
        await db.insertBudget(budget);
        await db.insertTransaction(
          record('old', start.subtract(const Duration(seconds: 1)), 80),
        );
        await db.insertTransaction(
          record('income', start, 500, type: TransactionType.credit),
        );
        await db.insertTransaction(record('expense', start, 40));
        await db.insertTransaction(record('end', end, 20));
        await db.insertTransaction(
          record('later', end.add(const Duration(microseconds: 1)), 100),
        );
        expect((await db.getBudgets()).single.spent, 60);
        await db.updateTransaction(record('expense', start, 70));
        expect((await db.getBudgets()).single.spent, 90);
        await db.deleteTransaction('expense');
        expect((await db.getBudgets()).single.spent, 20);
        expect(await db.getTotalSpending(startDate: start, endDate: end), 20);
      },
    );
    test(
      'concurrent identical SMS imports are idempotent, later separate payments allowed',
      () async {
        final now = DateTime.now();
        final r = await Future.wait([
          db.insertTransaction(
            record('first', now, 50, rawSms: 'Fictional SMS'),
          ),
          db.insertTransaction(
            record('duplicate', now, 50, rawSms: 'Fictional SMS'),
          ),
        ]);
        expect(r.where((x) => x).length, 1);
        expect(await db.getTransactionCount(), 1);
        expect(
          await db.insertTransaction(
            record(
              'later',
              now.add(const Duration(hours: 2)),
              50,
              rawSms: 'Fictional SMS',
            ),
          ),
          isTrue,
        );
        expect(await db.getTransactionCount(), 2);
      },
    );
    test(
      'invalid amount writes rejected before changing financial records',
      () async {
        final now = DateTime.now();
        for (final amount in [0.0, -10.0, double.nan, double.infinity]) {
          await expectLater(
            db.insertTransaction(record('x', now, amount)),
            throwsArgumentError,
          );
        }
        expect(await db.getTransactionCount(), 0);
        await expectLater(
          db.insertSavingsGoal(
            SavingsGoal(
              id: 'g',
              name: 'Goal',
              targetAmount: 0,
              createdDate: now,
            ),
          ),
          throwsArgumentError,
        );
      },
    );
    test(
      'provider transactions and dashboard immediately refresh on add and delete',
      () async {
        final provider = AppProvider();
        await provider.initialize();
        expect(provider.loadError, isNull);
        await provider.addManualTransaction(
          amount: 25,
          type: TransactionType.debit,
          categoryId: 'cat_1',
          merchant: 'Fictional Test',
        );
        expect(provider.transactions.length, 1);
        expect(provider.recentTransactions.length, 1);
        expect(provider.totalSpendingThisMonth, 25);
        await provider.deleteTransaction(provider.transactions.single.id);
        expect(provider.transactions, isEmpty);
        expect(provider.totalSpendingThisMonth, 0);
        provider.dispose();
      },
    );
  });
}
