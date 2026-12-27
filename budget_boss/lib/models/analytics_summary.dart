import 'transaction.dart';

enum AnalyticsPeriod { thisMonth, lastMonth, threeMonths }

/// One consistent view of transaction data for the selected calendar period.
class AnalyticsSummary {
  final double income;
  final double expenses;
  final Map<String, double> spending;
  final List<Map<String, dynamic>> merchants;

  const AnalyticsSummary({
    required this.income,
    required this.expenses,
    required this.spending,
    required this.merchants,
  });

  factory AnalyticsSummary.fromTransactions(
    Iterable<Transaction> transactions,
    AnalyticsPeriod period, {
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    final offset = switch (period) {
      AnalyticsPeriod.thisMonth => 0,
      AnalyticsPeriod.lastMonth => 1,
      AnalyticsPeriod.threeMonths => 2,
    };
    final start = DateTime(today.year, today.month - offset, 1);
    final end = DateTime(
      today.year,
      today.month + (period == AnalyticsPeriod.lastMonth ? 0 : 1),
      1,
    );
    var income = 0.0;
    var expenses = 0.0;
    final spending = <String, double>{};
    final merchantTotals = <String, double>{};
    final merchantCounts = <String, int>{};
    for (final t in transactions) {
      final date = t.date.toLocal();
      if (date.isBefore(start) ||
          !date.isBefore(end) ||
          !t.amount.isFinite ||
          t.amount <= 0)
        continue;
      if (t.isCredit) {
        income += t.amount;
      } else {
        expenses += t.amount;
        spending.update(
          t.categoryId,
          (v) => v + t.amount,
          ifAbsent: () => t.amount,
        );
        merchantTotals.update(
          t.merchant,
          (v) => v + t.amount,
          ifAbsent: () => t.amount,
        );
        merchantCounts.update(t.merchant, (v) => v + 1, ifAbsent: () => 1);
      }
    }
    final sorted = merchantTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return AnalyticsSummary(
      income: income,
      expenses: expenses,
      spending: spending,
      merchants: sorted
          .take(5)
          .map(
            (m) => <String, dynamic>{
              'merchant': m.key,
              'total': m.value,
              'count': merchantCounts[m.key]!,
            },
          )
          .toList(),
    );
  }
}
