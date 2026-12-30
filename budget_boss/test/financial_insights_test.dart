import 'package:budget_boss/models/analytics_summary.dart';
import 'package:budget_boss/models/budget.dart';
import 'package:budget_boss/models/financial_insights.dart';
import 'package:budget_boss/models/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

Transaction tx(
  String id,
  DateTime date,
  double amount, {
  TransactionType type = TransactionType.debit,
  TransactionKind kind = TransactionKind.ordinary,
  String category = 'food',
  String merchant = 'Shop',
  String? impactCategoryId,
  String? impactMerchant,
  double fee = 0,
}) =>
    Transaction(
      id: id,
      date: date,
      amount: amount,
      type: type,
      kind: kind,
      categoryId: category,
      merchant: merchant,
      impactCategoryId: impactCategoryId,
      impactMerchant: impactMerchant,
      feeAmount: fee,
    );

void main() {
  group('Adjusted analytics', () {
    test('excludes transfer principal and pending; counts fees exactly once', () {
      final now = DateTime(2026, 12, 15, 18);
      final day = DateTime(2026, 12, 1);
      final records = [
        tx('salary', day, 500, type: TransactionType.credit),
        tx('meal', day, 100, fee: 2),
        tx('transfer-out', day, 100, kind: TransactionKind.transfer,
            category: 'transfer', merchant: 'Own account', fee: 1),
        tx('transfer-in', day, 100, type: TransactionType.credit,
            kind: TransactionKind.transfer, category: 'transfer'),
        tx('refund', day, 30, type: TransactionType.credit,
            kind: TransactionKind.refund, category: 'refund',
            merchant: 'Original message', impactCategoryId: 'food',
            impactMerchant: 'Shop'),
        tx('reversed-income', day, 100, kind: TransactionKind.reversal),
        tx('pending', day, 200, kind: TransactionKind.pending, fee: 2),
      ];
      final summary = AnalyticsSummary.fromTransactions(
        records, AnalyticsPeriod.thisMonth, now: now,
      );
      expect(summary.income, 400);
      expect(summary.expenses, 73);
      expect(summary.net, 327);
      expect(summary.recordCount, 5);
      expect(summary.spending['food'], 70);
      expect(summary.spending[Transaction.feeCategoryId], 3);
      expect(summary.spending['transfer'], isNull);
      expect(summary.spending.values.fold<double>(0, (s, v) => s + v), 73);
      expect(summary.merchants.first['merchant'], 'Shop');
      expect(summary.merchants.first['total'], 72);
      expect(summary.merchants.first['count'], 1);
      expect(summary.savingsRate, closeTo(81.75, 1e-8));
    });

    test('refund-only periods keep signed expenses but not negative merchants', () {
      final now = DateTime(2026, 12, 15);
      final summary = AnalyticsSummary.fromTransactions([
        tx('refund', DateTime(2026, 12, 2), 20,
            type: TransactionType.credit, kind: TransactionKind.refund,
            impactCategoryId: 'food', impactMerchant: 'Shop'),
      ], AnalyticsPeriod.thisMonth, now: now);
      expect(summary.hasData, isTrue);
      expect(summary.expenses, -20);
      expect(summary.spending['food'], -20);
      expect(summary.merchants, isEmpty);
      expect(summary.savingsRate, isNull);
    });
  });

  group('Financial insights', () {
    test('compares equal month-to-date windows and excludes future records', () {
      final now = DateTime(2026, 1, 10, 12);
      final insights = FinancialInsights.fromTransactions([
        tx('expense', DateTime(2026, 1, 2), 20),
        tx('exact-now', now, 10),
        tx('not-yet', now.add(const Duration(seconds: 1)), 50),
        tx('last', DateTime(2025, 12, 5), 60),
        tx('last-day-after-cutoff', DateTime(2025, 12, 10, 13), 100),
        tx('last-future-day', DateTime(2025, 12, 11), 90),
      ], AnalyticsPeriod.thisMonth, now: now);
      expect(insights.summary.expenses, 30);
      expect(insights.comparison!.previous.summary.expenses, 60);
      expect(insights.comparison!.spendingChangePercent, -50);
      expect(insights.comparison!.spendingChange, -30);
      expect(insights.comparison!.previousThroughDay, 10);
      expect(insights.averageDailySpending, 3);
      expect(insights.projectedMonthlySpending, 93);
    });

    test('shorter previous month includes its full calendar end', () {
      final now = DateTime(2024, 3, 31, 10);
      final insights = FinancialInsights.fromTransactions([
        tx('feb-end', DateTime(2024, 2, 29, 23, 59), 10),
        tx('mar', DateTime(2024, 3, 1), 20),
      ], AnalyticsPeriod.thisMonth, now: now);
      expect(insights.comparison!.previousThroughDay, 29);
      expect(insights.comparison!.previous.summary.expenses, 10);
      expect(insights.comparison!.spendingChangePercent, 100);
    });

    test('last-month and three-month views use correct ranges', () {
      final records = [
        tx('oct', DateTime(2026, 10, 1), 10),
        tx('nov', DateTime(2026, 11, 1), 20),
        tx('dec', DateTime(2026, 12, 1), 30),
        tx('future', DateTime(2026, 12, 20), 60),
        tx('outside', DateTime(2026, 9, 30), 40),
      ];
      final now = DateTime(2026, 12, 10);
      final previous = FinancialInsights.fromTransactions(
        records, AnalyticsPeriod.lastMonth, now: now,
      );
      expect(previous.summary.expenses, 20);
      expect(previous.comparison!.previous.summary.expenses, 10);
      expect(previous.projectedMonthlySpending, isNull);
      final three = FinancialInsights.fromTransactions(
        records, AnalyticsPeriod.threeMonths, now: now,
      );
      expect(three.summary.expenses, 60);
      expect(three.monthTrend.map((m) => m.summary.expenses).toList(), [10, 20, 30]);
      expect(three.monthTrend.last.monthToDate, isTrue);
    });

    test('forecasts the actual calendar month, not future planned payments', () {
      final now = DateTime(2026, 2, 14, 12);
      final insights = FinancialInsights.fromTransactions([
        tx('expense', DateTime(2026, 2, 1), 140),
        tx('pending', DateTime(2026, 2, 3), 90, kind: TransactionKind.pending),
        tx('transfer', DateTime(2026, 2, 3), 90, kind: TransactionKind.transfer),
      ], AnalyticsPeriod.thisMonth, now: now);
      expect(insights.monthDays, 28);
      expect(insights.elapsedDays, 14);
      expect(insights.averageDailySpending, 10);
      expect(insights.projectedMonthlySpending, 280);
    });

    test('savings rate and forecast gracefully handle missing data and small sample', () {
      final now = DateTime(2026, 12, 2);
      final empty = FinancialInsights.fromTransactions(
        [], AnalyticsPeriod.thisMonth, now: now,
      );
      expect(empty.summary.savingsRate, isNull);
      expect(empty.comparison!.spendingChange, isNull);
      expect(empty.comparison!.spendingChangePercent, isNull);
      expect(empty.averageDailySpending, isNull);
      expect(empty.projectedMonthlySpending, isNull);
      final present = FinancialInsights.fromTransactions([
        tx('income', DateTime(2026, 12, 1), 100, type: TransactionType.credit),
        tx('expense', DateTime(2026, 12, 1), 130),
        tx('prior-income-only', DateTime(2026, 11, 1), 100, type: TransactionType.credit),
      ], AnalyticsPeriod.thisMonth, now: now);
      expect(present.summary.savingsRate, -30);
      expect(present.comparison!.spendingChange, 130);
      expect(present.comparison!.spendingChangePercent, isNull);
      expect(present.averageDailySpending, 65);
      expect(present.projectedMonthlySpending, isNull);
    });
  });

  group('Budget pacing', () {
    final now = DateTime(2026, 12, 10, 12);
    Budget budget(String id, String category, double amount, {
      DateTime? start, DateTime? end, bool active = true,
    }) => Budget(id: id, categoryId: category, amount: amount,
      period: BudgetPeriod.monthly,
      startDate: start ?? DateTime(2026, 12, 1),
      endDate: end ?? DateTime(2026, 12, 31, 23, 59),
      spent: 9999, isActive: active,
    );

    test('warns before exceeding, excludes future/pending/transfer principal, and separates fees', () {
      final budgets = [
        budget('food', 'food', 100),
        budget('fees', Transaction.feeCategoryId, 50),
        budget('inactive', 'food', 100, active: false),
        budget('expired', 'food', 100, end: DateTime(2026, 12, 3)),
      ];
      final records = [
        tx('expense', DateTime(2026, 12, 1), 40, fee: 2),
        tx('refund', DateTime(2026, 12, 2), 5, kind: TransactionKind.refund,
            type: TransactionType.credit, impactCategoryId: 'food'),
        tx('transfer', DateTime(2026, 12, 3), 100, kind: TransactionKind.transfer, fee: 1),
        tx('pending', DateTime(2026, 12, 3), 100, kind: TransactionKind.pending),
        tx('future', DateTime(2026, 12, 29), 100),
      ];
      final pacing = BudgetPace.forActiveBudgets(budgets, records, now: now);
      expect(pacing.length, 2);
      final food = pacing.first;
      expect(food.budget.id, 'food');
      expect(food.spent, 35);
      expect(food.remaining, 65);
      expect(food.daysLeft, 21);
      expect(food.projected, closeTo(108.5, 1e-8));
      expect(food.status, BudgetPaceStatus.projectedOver);
      expect(food.remainingPerDay, closeTo(65/21, 1e-8));
      final fees = pacing.last;
      expect(fees.spent, 3);
      expect(fees.status, BudgetPaceStatus.onTrack);
    });

    test('actual exceedance takes precedence and remaining allowance is zero', () {
      final pacing = BudgetPace.forActiveBudgets(
        [budget('food', 'food', 100)],
        [tx('big', DateTime(2026, 12, 1), 101)],
        now: now,
      ).single;
      expect(pacing.status, BudgetPaceStatus.exceeded);
      expect(pacing.remaining, -1);
      expect(pacing.remainingPerDay, 0);
    });
  });
}
