import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

import 'package:budget_boss/models/budget.dart';
import 'package:budget_boss/models/custom_account.dart';
import 'package:budget_boss/models/recurring.dart';
import 'package:budget_boss/models/transaction.dart';
import 'package:budget_boss/models/wallet.dart';
import 'package:budget_boss/services/database_service.dart';
import 'package:budget_boss/services/recurring_service.dart';

RecurringTemplate template({
  String id = 'rent',
  RecurringFrequency frequency = RecurringFrequency.monthly,
  DateTime? first,
  String? wallet,
  TransactionType type = TransactionType.debit,
}) => RecurringTemplate(
  id: id,
  title: 'Fictional rent',
  amountMinor: 5000,
  type: type,
  categoryId: 'cat_1',
  walletId: wallet ?? WalletKey.unassigned.id,
  frequency: frequency,
  firstDueDate: first ?? DateTime(2026, 1, 31),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Calendar scheduling', () {
    test('monthly day clamps then returns to the anchor', () {
      final rent = template();
      expect(rent.dateAt(0), DateTime(2026, 1, 31));
      expect(rent.dateAt(1), DateTime(2026, 2, 28));
      expect(rent.dateAt(2), DateTime(2026, 3, 31));
      expect(rent.dateAt(3), DateTime(2026, 4, 30));
      expect(rent.occursOn(DateTime(2026, 3, 31)), true);
      expect(rent.occursOn(DateTime(2026, 3, 28)), false);
      expect(rent.firstIndexOnOrAfter(DateTime(2026, 2, 1)), 1);
      expect(rent.firstIndexOnOrAfter(DateTime(2026, 3, 1)), 2);
    });

    test('yearly leap-day anchors and weekly dates use calendar arithmetic', () {
      final leap = template(
        frequency: RecurringFrequency.yearly,
        first: DateTime(2024, 2, 29),
      );
      expect(leap.dateAt(1), DateTime(2025, 2, 28));
      expect(leap.dateAt(4), DateTime(2028, 2, 29));
      final weekly = template(
        frequency: RecurringFrequency.weekly,
        first: DateTime(2026, 12, 28),
      );
      expect(weekly.dateAt(1), DateTime(2027, 1, 4));
      expect(weekly.firstIndexOnOrAfter(DateTime(2027, 1, 5)), 2);
      expect(weekly.occursOn(DateTime(2027, 1, 4)), true);
    });

    test('amount input avoids floating point and rejects invalid formats', () {
      expect(parseRecurringAmount('0.01'), 1);
      expect(parseRecurringAmount('12.3'), 1230);
      expect(parseRecurringAmount('500'), 50000);
      for (final input in ['0', '-1', '1.999', '1e3', 'NaN', 'Infinity', '']) {
        expect(parseRecurringAmount(input), isNull, reason: input);
      }
    });
  });

  group('Recurring ledger integration', () {
    final db = DatabaseService();
    final recurring = RecurringService.instance;
    late Directory temporary;
    final jan31 = DateTime(2026, 1, 31);
    final now = DateTime(2026, 1, 31, 15);

    setUp(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      temporary = await Directory.systemTemp.createTemp('budget_boss_recurring_');
      await databaseFactory.setDatabasesPath(temporary.path);
      await db.database;
    });

    tearDown(() async {
      await db.close();
      await temporary.delete(recursive: true);
    });

    test('schedules persist but do not manufacture transactions', () async {
      await recurring.addTemplate(template());
      final first = await recurring.schedule(now: now);
      expect(first.due.single.dueDate, jan31);
      expect(first.upcoming.single.dueDate, DateTime(2026, 2, 28));
      expect(await db.getTransactionCount(), 0);
      await db.close();
      final reopened = await recurring.schedule(now: now);
      expect(reopened.due.single.id, first.due.single.id);
      expect(await db.getTransactionCount(), 0);
    });

    test('explicit record is atomic and idempotent including budget totals', () async {
      final rent = template();
      await recurring.addTemplate(rent);
      await db.insertBudget(Budget(
        id: 'budget',
        categoryId: rent.categoryId,
        amount: 500,
        period: BudgetPeriod.monthly,
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 1, 31, 23, 59, 59),
      ));
      final occurrence = RecurringOccurrence(rent, jan31);
      final resolutions = await Future.wait([
        recurring.record(occurrence, actualAmountMinor: 5100, actualDate: now, now: now),
        recurring.record(occurrence, actualAmountMinor: 5100, actualDate: now, now: now),
      ]);
      expect(resolutions.map((r) => r.transactionId).toSet(), {occurrence.id});
      expect(await db.getTransactionCount(), 1);
      final actual = (await db.getTransactions()).single;
      expect(actual.amount, 51);
      expect(actual.date, jan31);
      expect(actual.isManual, true);
      expect((await db.getBudgets()).single.spent, 51);
      final schedule = await recurring.schedule(now: now);
      expect(schedule.due, isEmpty);
      expect(schedule.history.single.kind, RecurringResolutionKind.recorded);
      expect(await db.getTotalSpending(), 51);
    });

    test('MoMo schedules match actual records but cannot fabricate payments', () async {
      const mtn = WalletKey(MomoProvider.mtn, 42);
      final rent = template(wallet: mtn.id);
      await recurring.addTemplate(rent);
      final occurrence = RecurringOccurrence(rent, jan31);
      await expectLater(
        recurring.record(occurrence, actualAmountMinor: 5000, actualDate: now, now: now),
        throwsStateError,
      );
      expect(await db.getTransactionCount(), 0);
      await db.insertTransaction(Transaction(
        id: 'sms',
        amount: 47.50,
        type: TransactionType.debit,
        categoryId: 'cat_1',
        merchant: 'Fictional payee',
        date: now,
        provider: MomoProvider.mtn,
        smsSubscriptionId: 42,
      ));
      expect((await recurring.matchCandidates(occurrence)).single.id, 'sms');
      await recurring.match(occurrence, 'sms', now: now);
      await recurring.match(occurrence, 'sms', now: now);
      expect(await db.getTransactionCount(), 1);
      expect((await db.getTransactions()).single.amount, 47.50);
      expect((await recurring.schedule(now: now)).history.single.kind, RecurringResolutionKind.matched);
      final other = template(id: 'other', wallet: mtn.id);
      await recurring.addTemplate(other);
      await expectLater(
        recurring.match(RecurringOccurrence(other, jan31), 'sms', now: now),
        throwsStateError,
      );
    });

    test('manual duplicates require an explicit separate-payment decision', () async {
      final rent = template();
      await recurring.addTemplate(rent);
      await db.insertTransaction(Transaction(
        id: 'manual-existing', amount: 50,
        type: TransactionType.debit, categoryId: 'cat_1',
        merchant: rent.title, date: now, isManual: true,
      ));
      final occurrence = RecurringOccurrence(rent, jan31);
      await expectLater(
        recurring.record(occurrence, actualAmountMinor: 5000, actualDate: now, now: now),
        throwsA(isA<RecurringDuplicateWarning>()),
      );
      expect(await db.getTransactionCount(), 1);
      expect((await recurring.schedule(now: now)).due.single.id, occurrence.id);
      await recurring.match(occurrence, 'manual-existing', now: now);
      expect(await db.getTransactionCount(), 1);
    });

    test('skip/reopen and replacement preserve actual transaction history', () async {
      final rent = template();
      await recurring.addTemplate(rent);
      final occurrence = RecurringOccurrence(rent, jan31);
      final skipped = await recurring.skip(occurrence, now: now);
      expect(await db.getTransactionCount(), 0);
      expect((await recurring.schedule(now: now)).due, isEmpty);
      await recurring.reopen(skipped);
      expect((await recurring.schedule(now: now)).due.single.id, occurrence.id);
      await recurring.record(occurrence, actualAmountMinor: 5000, actualDate: now, now: now);
      await recurring.replaceTemplate(rent.id, template(id: 'new', first: DateTime(2026, 2, 28)));
      final schedule = await recurring.schedule(now: now);
      expect(schedule.templates.where((t) => t.active).single.id, 'new');
      expect(schedule.upcoming.single.template.id, 'new');
      expect(schedule.history.single.occurrence.template.id, 'rent');
      expect(await db.getTransactionCount(), 1);
      await recurring.archiveTemplate('new');
      expect((await recurring.schedule(now: now)).upcoming, isEmpty);
      expect(await db.getTransactionCount(), 1);
    });

    test('dashboard summary counts a long backlog without posting any records', () async {
      final daily = template(frequency: RecurringFrequency.daily, first: DateTime(2000, 1, 1));
      await recurring.addTemplate(daily);
      final before = await recurring.summary(now: now, horizonDays: 2);
      final expectedDays = DateTime.utc(2026, 1, 31).difference(DateTime.utc(2000, 1, 1)).inDays + 1;
      expect(before.activeCount, 1);
      expect(before.dueCount, expectedDays);
      expect(before.upcomingCount, 2);
      await recurring.skip(RecurringOccurrence(daily, jan31), now: now);
      final after = await recurring.summary(now: now, horizonDays: 2);
      expect(after.dueCount, expectedDays - 1);
      expect(after.upcomingCount, 2);
      expect(await db.getTransactionCount(), 0);
    });

    test('deleting or editing a linked record requires explicit repair', () async {
      final rent = template();
      await recurring.addTemplate(rent);
      final item = RecurringOccurrence(rent, jan31);
      final original = Transaction(
        id: 'original', amount: 50, type: TransactionType.debit,
        categoryId: 'cat_1', merchant: 'Test', date: now, isManual: true,
      );
      await db.insertTransaction(original);
      await recurring.match(item, original.id, now: now);
      await db.updateTransaction(original.copyWith(type: TransactionType.credit));
      final changed = (await recurring.schedule(now: now)).history.single;
      expect(changed.transactionExists, isTrue);
      expect(changed.transactionValid, isFalse);
      await expectLater(recurring.match(item, original.id, now: now), throwsStateError);
      await recurring.reopen(changed);
      await recurring.record(item, actualAmountMinor: 5000, actualDate: now, now: now);
      await db.deleteTransaction(item.id);
      final missing = (await recurring.schedule(now: now)).history.single;
      expect(missing.transactionExists, isFalse);
      expect((await recurring.schedule(now: now)).due, isEmpty);
      await expectLater(recurring.record(item, actualAmountMinor: 5000, actualDate: now, now: now), throwsStateError);
      await recurring.reopen(missing);
      await recurring.record(item, actualAmountMinor: 5000, actualDate: now, now: now);
      expect(await db.getTransactionCount(), 2);
    });

    test('an archived account cannot receive new recurring templates or manual posts', () async {
      final bank = CustomAccount(
        id: 'testbank', name: 'Test bank', type: CustomAccountType.bank,
        openingPesewas: 10000,
      );
      await db.saveCustomAccount(bank);
      final rent = template(wallet: WalletKey.custom(bank.id).id);
      await recurring.addTemplate(rent);
      await db.saveCustomAccount(bank.copyWith(archived: true));
      await expectLater(
        recurring.addTemplate(template(id: 'second', wallet: rent.walletId)),
        throwsStateError,
      );
      await expectLater(
        recurring.record(RecurringOccurrence(rent, jan31), actualAmountMinor: 5000, actualDate: now, now: now),
        throwsStateError,
      );
      expect(await db.getTransactionCount(), 0);
      expect((await recurring.schedule(now: now)).due.single.template.id, rent.id);
    });

    test('future dated actual payments are rejected, pending expected income excluded', () async {
      final salary = template(type: TransactionType.credit);
      await recurring.addTemplate(salary);
      final item = RecurringOccurrence(salary, jan31);
      await expectLater(recurring.record(
        item, actualAmountMinor: 5000, actualDate: DateTime(2026, 2, 1), now: now,
      ), throwsArgumentError);
      expect(await db.getTotalIncome(), 0);
      expect(await db.getTransactionCount(), 0);
      await recurring.record(item, actualAmountMinor: 5000, actualDate: now, now: now);
      expect(await db.getTotalIncome(), 50);
    });
  });
}
