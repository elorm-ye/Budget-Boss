import 'transaction.dart';

enum AnalyticsPeriod { thisMonth, lastMonth, threeMonths }

/// One consistent view of recorded financial activity for a calendar period.
/// Transfers and pending records contribute neither income nor expenses.
/// Refunds and reversals are signed adjustments to the original category.
class AnalyticsSummary {
  final double income;
  final double expenses;
  final Map<String, double> spending;
  final List<Map<String, dynamic>> merchants;
  final int recordCount;

  const AnalyticsSummary({
    required this.income,
    required this.expenses,
    required this.spending,
    required this.merchants,
    this.recordCount = 0,
  });

  bool get hasData => recordCount > 0;
  double get net => _roundMoney(income - expenses);

  /// Cash-flow surplus as a percentage of recorded income. It is not an
  /// account balance or the amount deposited into savings accounts.
  double? get savingsRate {
    if (income <= 0) return null;
    final rate = net / income * 100;
    return rate.isFinite ? rate : null;
  }

  factory AnalyticsSummary.fromTransactions(
    Iterable<Transaction> transactions,
    AnalyticsPeriod period, {
    DateTime? now,
    bool throughNow = false,
  }) {
    final today = (now ?? DateTime.now()).toLocal();
    final offset = switch (period) {
      AnalyticsPeriod.thisMonth => 0,
      AnalyticsPeriod.lastMonth => 1,
      AnalyticsPeriod.threeMonths => 2,
    };
    final start = DateTime(today.year, today.month - offset, 1);
    final calendarEnd = DateTime(
      today.year,
      today.month + (period == AnalyticsPeriod.lastMonth ? 0 : 1),
      1,
    );
    final cutoff = today.add(const Duration(microseconds: 1));
    final end = throughNow && cutoff.isBefore(calendarEnd)
        ? cutoff
        : calendarEnd;
    return AnalyticsSummary.fromDateRange(transactions, start, end);
  }

  /// Half-open local-time range. All totals use the same records and impacts.
  factory AnalyticsSummary.fromDateRange(
    Iterable<Transaction> transactions,
    DateTime start,
    DateTime end,
  ) {
    var income = 0.0;
    var expenses = 0.0;
    var recordCount = 0;
    final spending = <String, double>{};
    final merchantTotals = <String, double>{};
    final merchantCounts = <String, int>{};
    for (final t in transactions) {
      final date = t.date.toLocal();
      if (date.isBefore(start) ||
          !date.isBefore(end) ||
          !t.amount.isFinite ||
          t.amount <= 0) {
        continue;
      }
      final incoming = t.incomeImpact;
      final outgoing = t.expenseImpact;
      final fee = t.feeImpact;
      if (!incoming.isFinite || !outgoing.isFinite || !fee.isFinite ||
          (incoming == 0 && outgoing == 0 && fee == 0)) {
        continue;
      }
      recordCount++;
      income += incoming;
      expenses += outgoing;
      final principal = outgoing - fee;
      if (principal != 0) {
        spending.update(
          t.reportCategoryId,
          (v) => v + principal,
          ifAbsent: () => principal,
        );
      }
      if (fee != 0) {
        spending.update(
          Transaction.feeCategoryId,
          (v) => v + fee,
          ifAbsent: () => fee,
        );
      }
      if (outgoing != 0) {
        merchantTotals.update(
          t.reportMerchant,
          (v) => v + outgoing,
          ifAbsent: () => outgoing,
        );
        // Count expense records, not the adjustments reducing them.
        if (outgoing > 0) {
          merchantCounts.update(t.reportMerchant, (v) => v + 1, ifAbsent: () => 1);
        }
      }
    }

    final sorted = merchantTotals.entries
        .map((e) => MapEntry(e.key, _roundMoney(e.value)))
        .where((e) => e.value > 0 && e.value.isFinite)
        .toList()
      ..sort((a, b) {
        final amountOrder = b.value.compareTo(a.value);
        return amountOrder != 0 ? amountOrder : a.key.compareTo(b.key);
      });
    return AnalyticsSummary(
      income: _roundMoney(income),
      expenses: _roundMoney(expenses),
      spending: {
        for (final entry in spending.entries)
          entry.key: _roundMoney(entry.value),
      },
      merchants: sorted
          .take(5)
          .map(
            (m) => <String, dynamic>{
              'merchant': m.key,
              'total': m.value,
              'count': merchantCounts[m.key] ?? 0,
            },
          )
          .toList(),
      recordCount: recordCount,
    );
  }
}

double _roundMoney(double amount) {
  // Format as currency without carrying binary floating point artefacts into
  // period comparisons or chart percentages.
  if (!amount.isFinite || !(amount * 100).isFinite) return amount;
  return (amount * 100).round() / 100.0;
}
