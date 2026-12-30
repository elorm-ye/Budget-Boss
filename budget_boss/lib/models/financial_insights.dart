import 'dart:math' as math;

import 'analytics_summary.dart';
import 'budget.dart';
import 'transaction.dart';

class MonthlyInsight {
  final DateTime month;
  final AnalyticsSummary summary;
  final bool monthToDate;

  const MonthlyInsight(this.month, this.summary, {this.monthToDate = false});
}

class MonthComparison {
  final MonthlyInsight current;
  final MonthlyInsight previous;
  final int? previousThroughDay;

  const MonthComparison(this.current, this.previous, {this.previousThroughDay});

  /// A missing baseline or a zero/negative baseline has no meaningful
  /// percentage change. The UI can still show the original amounts.
  double? get spendingChangePercent {
    if (!current.summary.hasData || !previous.summary.hasData ||
        previous.summary.expenses <= 0 || current.summary.expenses < 0) {
      return null;
    }
    return (current.summary.expenses - previous.summary.expenses) /
        previous.summary.expenses * 100;
  }

  double? get spendingChange =>
      current.summary.hasData && previous.summary.hasData
      ? current.summary.expenses - previous.summary.expenses
      : null;

  double? get incomeChange =>
      current.summary.hasData && previous.summary.hasData
      ? current.summary.income - previous.summary.income
      : null;
}

/// Derived entirely from posted records in the selected wallet scope.
/// Projections are not bookings or promises of future income/spending.
class FinancialInsights {
  final AnalyticsSummary summary;
  final MonthComparison? comparison;
  final List<MonthlyInsight> monthTrend;
  final double? averageDailySpending;
  final double? projectedMonthlySpending;
  final int elapsedDays;
  final int monthDays;

  const FinancialInsights({
    required this.summary,
    required this.comparison,
    required this.monthTrend,
    required this.averageDailySpending,
    required this.projectedMonthlySpending,
    required this.elapsedDays,
    required this.monthDays,
  });

  factory FinancialInsights.fromTransactions(
    Iterable<Transaction> transactions,
    AnalyticsPeriod period, {
    DateTime? now,
  }) {
    final today = (now ?? DateTime.now()).toLocal();
    final records = transactions.toList();
    final currentMonth = DateTime(today.year, today.month, 1);
    final nextMonth = DateTime(today.year, today.month + 1, 1);
    final days = DateTime(today.year, today.month + 1, 0).day;
    final cutoff = today.add(const Duration(microseconds: 1));
    final current = AnalyticsSummary.fromDateRange(
      records,
      currentMonth,
      cutoff.isBefore(nextMonth) ? cutoff : nextMonth,
    );

    MonthComparison? comparison;
    final trend = <MonthlyInsight>[];
    if (period == AnalyticsPeriod.thisMonth) {
      final lastMonth = DateTime(today.year, today.month - 1, 1);
      final lastMonthDays = DateTime(today.year, today.month, 0).day;
      final previousDay = math.min(today.day, lastMonthDays);
      // Same calendar day and time, or the end of the shorter previous
      // calendar month. Keep the comparison honest when today's day is 31.
      final previousEnd = today.day > lastMonthDays
          ? currentMonth
          : DateTime(lastMonth.year, lastMonth.month, previousDay, today.hour,
              today.minute, today.second, today.millisecond, today.microsecond)
              .add(const Duration(microseconds: 1));
      final previous = AnalyticsSummary.fromDateRange(
        records, lastMonth, previousEnd,
      );
      comparison = MonthComparison(
        MonthlyInsight(currentMonth, current, monthToDate: true),
        MonthlyInsight(lastMonth, previous, monthToDate: true),
        previousThroughDay: previousDay,
      );
    } else if (period == AnalyticsPeriod.lastMonth) {
      final lastMonth = DateTime(today.year, today.month - 1, 1);
      final monthBefore = DateTime(today.year, today.month - 2, 1);
      comparison = MonthComparison(
        MonthlyInsight(lastMonth, AnalyticsSummary.fromDateRange(records, lastMonth, currentMonth)),
        MonthlyInsight(monthBefore, AnalyticsSummary.fromDateRange(records, monthBefore, lastMonth)),
      );
    } else {
      for (var offset = 2; offset >= 0; offset--) {
        final start = DateTime(today.year, today.month - offset, 1);
        final end = DateTime(start.year, start.month + 1, 1);
        trend.add(MonthlyInsight(
          start,
          AnalyticsSummary.fromDateRange(records, start,
              offset == 0 && cutoff.isBefore(end) ? cutoff : end),
          monthToDate: offset == 0,
        ));
      }
    }

    final average = period == AnalyticsPeriod.thisMonth && current.expenses > 0
        ? current.expenses / today.day
        : null;
    final projection = average != null && today.day >= 3
        ? average * days
        : null;
    return FinancialInsights(
      summary: AnalyticsSummary.fromTransactions(records, period,
          now: today, throughNow: true),
      comparison: comparison,
      monthTrend: trend,
      averageDailySpending: average?.isFinite == true ? average : null,
      projectedMonthlySpending: projection?.isFinite == true ? projection : null,
      elapsedDays: today.day,
      monthDays: days,
    );
  }
}

enum BudgetPaceStatus { onTrack, nearlyUsed, projectedOver, exceeded }

class BudgetPace {
  final Budget budget;
  final double spent;
  final double? projected;
  final double remaining;
  final int daysLeft;
  final BudgetPaceStatus status;

  const BudgetPace({
    required this.budget,
    required this.spent,
    required this.projected,
    required this.remaining,
    required this.daysLeft,
    required this.status,
  });

  /// Estimated remaining daily allowance for the days after today.
  double? get remainingPerDay =>
      daysLeft > 0 ? math.max(0.0, remaining) / daysLeft : null;

  /// Budgets are global, so callers must use records from every wallet.
  static List<BudgetPace> forActiveBudgets(
    Iterable<Budget> budgets,
    Iterable<Transaction> transactions, {
    DateTime? now,
  }) {
    final today = (now ?? DateTime.now()).toLocal();
    final records = transactions.toList();
    final result = <BudgetPace>[];
    for (final budget in budgets) {
      final start = budget.startDate.toLocal();
      final end = budget.endDate.toLocal();
      if (!budget.isActive || !budget.amount.isFinite || budget.amount <= 0 ||
          end.isBefore(start) || today.isBefore(start) || today.isAfter(end)) {
        continue;
      }
      var spending = 0.0;
      for (final t in records) {
        final date = t.date.toLocal();
        if (!date.isBefore(start) && !date.isAfter(today) &&
            !date.isAfter(end) && t.expenseImpact.isFinite && t.feeImpact.isFinite) {
          if (t.reportCategoryId == budget.categoryId) {
            spending += t.expenseImpact - t.feeImpact;
          }
          if (budget.categoryId == Transaction.feeCategoryId) {
            spending += t.feeImpact;
          }
        }
      }
      if (!spending.isFinite || !(spending * 100).isFinite) continue;
      spending = (spending * 100).round() / 100.0;
      final elapsed = _calendarDaysBetween(start, today) + 1;
      final total = _calendarDaysBetween(start, end) + 1;
      final daysLeft = math.max(0, total - elapsed);
      final projected = elapsed >= 2 && daysLeft > 0 && spending > 0
          ? spending / elapsed * total
          : null;
      final validProjection = projected?.isFinite == true ? projected : null;
      final status = spending >= budget.amount
          ? BudgetPaceStatus.exceeded
          : validProjection != null && validProjection > budget.amount
          ? BudgetPaceStatus.projectedOver
          : spending >= budget.amount * 0.8
          ? BudgetPaceStatus.nearlyUsed
          : BudgetPaceStatus.onTrack;
      result.add(BudgetPace(
        budget: budget,
        spent: spending,
        projected: validProjection,
        remaining: budget.amount - spending,
        daysLeft: daysLeft,
        status: status,
      ));
    }
    // Exceeded, projected over, and nearly-used budgets appear first.
    result.sort((a, b) => b.status.index.compareTo(a.status.index));
    return result;
  }

  static int _calendarDaysBetween(DateTime a, DateTime b) =>
      DateTime.utc(b.year, b.month, b.day)
          .difference(DateTime.utc(a.year, a.month, a.day)).inDays;
}
