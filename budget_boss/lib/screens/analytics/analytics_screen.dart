import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../providers/app_provider.dart';
import '../../models/analytics_summary.dart';
import '../../models/financial_insights.dart';
import '../../models/budget.dart';
import 'package:intl/intl.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/common/widgets.dart';
import '../../widgets/common/wallet_selector.dart';


class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  int _selectedPeriod = 0; // 0=This Month, 1=Last Month, 2=3 Months



  @override
  Widget build(BuildContext context) {
    return Consumer<AppProvider>(
      builder: (context, provider, _) {
        final records = provider.walletTransactions;
        final now = DateTime.now();
        final period = AnalyticsPeriod.values[_selectedPeriod];
        final insights = FinancialInsights.fromTransactions(
          records, period, now: now,
        );
        final summary = insights.summary;
        // Budgets cover all wallets, never just a filtered account.
        final pacing = _selectedPeriod == 0 && provider.selectedWallet == null
            ? BudgetPace.forActiveBudgets(provider.budgets, records, now: now)
            : <BudgetPace>[];
        return CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverAppBar(
              floating: true,
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              title: const Text('Analytics'),
            ),

            SliverToBoxAdapter(child: WalletSelector(provider: provider)),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    _PeriodTab(label: 'This Month', isSelected: _selectedPeriod == 0,
                      onTap: () => setState(() => _selectedPeriod = 0)),
                    const SizedBox(width: 3),
                    _PeriodTab(label: 'Last Month', isSelected: _selectedPeriod == 1,
                      onTap: () => setState(() => _selectedPeriod = 1)),
                    const SizedBox(width: 3),
                    _PeriodTab(label: '3 Months', isSelected: _selectedPeriod == 2,
                      onTap: () => setState(() => _selectedPeriod = 2)),
                  ],
                ),
              ),
            ),

            
            SliverToBoxAdapter(
              child: _IncomeVsExpenseCard(summary: summary),
            ),
            SliverToBoxAdapter(
              child: _InsightsCard(insights: insights, period: period),
            ),


            
            SliverToBoxAdapter(
              child: _SpendingPieChart(provider: provider, summary: summary),
            ),

            
            SliverToBoxAdapter(
              child: _TopMerchantsCard(merchants: summary.merchants),
            ),

            

            if (_selectedPeriod == 0)
              SliverToBoxAdapter(
                child: _BudgetPacingCard(
                  provider: provider,
                  pacing: pacing,
                  filtered: provider.selectedWallet != null,
                ),
              ),

            if (_selectedPeriod == 0 && provider.selectedWallet == null)
              SliverToBoxAdapter(
                child: _FinanceAdvisorCard(summary: summary, pacing: pacing, now: now),
              ),

            const SliverToBoxAdapter(child: SizedBox(height: 100)),
          ],
        );
      },
    );
  }
}

class _PeriodTab extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _PeriodTab({required this.label, required this.isSelected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Expanded(
      child: Semantics(
        selected: isSelected,
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            minimumSize: const Size(0, 48),
            backgroundColor: isSelected ? colors.primary : colors.surfaceContainerHigh,
            foregroundColor: isSelected ? colors.onPrimary : colors.onSurfaceVariant,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(isSelected ? 24 : 10)),
          ),
          child: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
        ),
      ),
    );
  }
}

class _IncomeVsExpenseCard extends StatelessWidget {
  final AnalyticsSummary summary;
  const _IncomeVsExpenseCard({required this.summary});

  @override
  Widget build(BuildContext context) {
    final income = summary.income;
    final expenses = summary.expenses;
    final net = summary.net;

    return GlassCard(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Cash Flow', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _FlowItem(
                  label: 'Income',
                  amount: income,
                  icon: Icons.arrow_downward_rounded,
                  color: Theme.of(context).colorScheme.credit,
                ),
              ),
              Container(
                width: 1, height: 50,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              Expanded(
                child: _FlowItem(
                  label: 'Expenses',
                  amount: expenses,
                  icon: Icons.arrow_upward_rounded,
                  color: Theme.of(context).colorScheme.debit,
                ),
              ),
            ],
          ),
          const Divider(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Net', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${net > 0 ? '+' : ''}${_money(net, alwaysCents: true)}',
                    style: TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700,
                      color: net >= 0 ? Theme.of(context).colorScheme.credit : Theme.of(context).colorScheme.debit,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            summary.hasData
                ? 'Recorded income and net expenses. Transfers exclude principal but include fees; refunds and reversals adjust totals.'
                : 'No income or expenses recorded in this view yet.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _FlowItem extends StatelessWidget {
  final String label;
  final double amount;
  final IconData icon;
  final Color color;

  const _FlowItem({
    required this.label, required this.amount,
    required this.icon, required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(height: 8),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(_money(amount),
            style: TextStyle(fontWeight: FontWeight.w700, color: color)),
        ),
      ],
    );
  }
}

class _SpendingPieChart extends StatelessWidget {
  final AppProvider provider;
  final AnalyticsSummary summary;
  const _SpendingPieChart({required this.provider, required this.summary});

  @override
  Widget build(BuildContext context) {
    final spending = summary.spending;
    final entries = spending.entries.where((e) => e.value > 0 && e.value.isFinite).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final adjustments = spending.entries.where((e) => e.value < 0 && e.value.isFinite).toList();
    if (entries.isEmpty) {
      return GlassCard(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text('Spending Breakdown', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            EmptyState(
              icon: Icons.pie_chart_rounded,
              title: spending.isEmpty ? 'No data yet' : 'No positive net spending',
              subtitle: 'Record an expense to see your spending breakdown.',
            ),
            ...adjustments.map((entry) => _MetricRow(
              label: provider.getCategoryById(entry.key)?.name ?? 'Unknown category',
              value: _money(entry.value),
            )),
          ],
        ),
      );
    }

    // Pie chart areas cannot meaningfully represent negative values. Percentages
    // are of positive net category spending; refund-only categories are listed
    // separately below it, while the cash-flow total retains their adjustment.
    final total = entries.fold<double>(0, (sum, entry) => sum + entry.value);

    final colors = [
      AppColors.primary, const Color(0xFF147A97), const Color(0xFF6946B8),
      const Color(0xFFF39C12), const Color(0xFFE74C3C), const Color(0xFF1ABC9C),
      const Color(0xFF2ECC71), const Color(0xFF3498DB), const Color(0xFF95A5A6),
      const Color(0xFF34495E), const Color(0xFF27AE60), const Color(0xFF7F8C8D),
    ];

    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Spending Breakdown', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 20),
          SizedBox(
            height: 200,
            child: PieChart(
              PieChartData(
                sectionsSpace: 2,
                centerSpaceRadius: 50,
                sections: entries.asMap().entries.map((e) {
                  final idx = e.key;
                  final entry = e.value;
                  final percent = (entry.value / total * 100);
                  // Category available: provider.getCategoryById(entry.key)
                  return PieChartSectionData(
                    value: entry.value,
                    color: colors[idx % colors.length],
                    radius: 45,
                    title: '${percent.toInt()}%',
                    titleStyle: const TextStyle(
                      color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600,
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Legend
          ...entries.asMap().entries.map((e) {
            final idx = e.key;
            final entry = e.value;
            final cat = provider.getCategoryById(entry.key);
            final percent = (entry.value / total * 100);
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Container(
                    width: 12, height: 12,
                    decoration: BoxDecoration(
                      color: colors[idx % colors.length],
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(cat?.name ?? 'Unknown',
                    style: Theme.of(context).textTheme.bodySmall)),
                  Flexible(
                    child: Text(_money(entry.value),
                      style: Theme.of(context).textTheme.titleSmall,
                      textAlign: TextAlign.end),
                  ),
                  const SizedBox(width: 8),
                  Text('${percent.toInt()}%',
                    style: Theme.of(context).textTheme.labelSmall),
                ],
              ),
            );
          }),
          if (adjustments.isNotEmpty) ...[
            const Divider(height: 24),
            Text('Net refunds and reversals', style: Theme.of(context).textTheme.titleSmall),
            ...adjustments.map((entry) => _MetricRow(
              label: provider.getCategoryById(entry.key)?.name ?? 'Unknown category',
              value: _money(entry.value),
            )),
            Text(
              'Negative categories are listed separately; the chart percentages include only positive net spending.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _TopMerchantsCard extends StatelessWidget {
  final List<Map<String, dynamic>> merchants;
  const _TopMerchantsCard({required this.merchants});

  @override
  Widget build(BuildContext context) {
    if (merchants.isEmpty) {
      return const GlassCard(
        margin: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: EmptyState(
          icon: Icons.storefront_rounded,
          title: 'No top merchants yet',
          subtitle: 'Only merchants with positive net expenses appear here.',
        ),
      );
    }
        final maxAmount = (merchants.first['total'] as num).toDouble();

        return GlassCard(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Top Merchants', style: Theme.of(context).textTheme.titleLarge),
              Text('Positive net expenses', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 16),
              ...merchants.asMap().entries.map((e) {
                final idx = e.key;
                final m = e.value;
                final amount = (m['total'] as num).toDouble();
                final count = m['count'] as int;
                final barPercent = maxAmount > 0 ? amount / maxAmount : 0.0;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text('${idx + 1}. ${m['merchant']}',
                              style: Theme.of(context).textTheme.titleSmall,
                              overflow: TextOverflow.ellipsis),
                          ),
                          Flexible(
                            child: Text('${_money(amount)} ($count)',
                              style: Theme.of(context).textTheme.bodySmall,
                              textAlign: TextAlign.end),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      BudgetProgressBar(
                        percent: barPercent,
                        color: AppColors.secondary,
                        height: 6,
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        );
  }
}

String _money(double amount, {bool alwaysCents = false}) {
  final absolute = amount.abs();
  final digits = alwaysCents ||
          !absolute.isFinite ||
          absolute != absolute.truncateToDouble()
      ? 2
      : 0;
  return '${amount < 0 ? '-' : ''}GH₵${absolute.toStringAsFixed(digits)}';
}

String _percent(double value) => '${value.toStringAsFixed(1)}%';

String _change(double delta) =>
    '${delta > 0 ? '+' : ''}${_money(delta)}';

class _MetricRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  const _MetricRow({required this.label, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: Theme.of(context).textTheme.bodyMedium)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final IconData icon;
  const _SectionTitle({required this.title, required this.icon});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, color: Theme.of(context).colorScheme.primary),
      const SizedBox(width: 8),
      Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
    ],
  );
}

class _InsightsCard extends StatelessWidget {
  final FinancialInsights insights;
  final AnalyticsPeriod period;
  const _InsightsCard({required this.insights, required this.period});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final summary = insights.summary;
    final savings = summary.savingsRate;
    final comparison = insights.comparison;
    final small = Theme.of(context).textTheme.bodySmall;
    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(title: 'Smart Insights', icon: Icons.lightbulb_rounded),
          const SizedBox(height: 12),
          if (!summary.hasData)
            Text('No recorded income or expenses for this view. Add or import transactions to see insights.', style: small),
          _MetricRow(
            label: 'Savings rate',
            value: savings == null ? 'Unavailable' : _percent(savings),
            color: savings == null ? null : savings >= 0 ? colors.credit : colors.debit,
          ),
          Text(
            savings == null
                ? 'Record positive income to calculate your savings rate.'
                : 'Recorded surplus as a share of recorded income. This is not a bank balance or savings deposit.',
            style: small,
          ),
          if (comparison != null) ...[
            const Divider(height: 28),
            Text('Month-to-month comparison', style: Theme.of(context).textTheme.titleMedium),
            Text(
              period == AnalyticsPeriod.thisMonth
                  ? 'This month to date vs ${DateFormat('MMM yyyy').format(comparison.previous.month)} through day ${comparison.previousThroughDay}.'
                  : '${DateFormat('MMM yyyy').format(comparison.current.month)} vs ${DateFormat('MMM yyyy').format(comparison.previous.month)} (complete calendar months).',
              style: small,
            ),
            const SizedBox(height: 6),
            _MetricRow(
              label: 'Current net spending',
              value: comparison.current.summary.hasData
                  ? _money(comparison.current.summary.expenses) : 'No records',
            ),
            _MetricRow(
              label: 'Previous net spending',
              value: comparison.previous.summary.hasData
                  ? _money(comparison.previous.summary.expenses) : 'No records',
            ),
            if (comparison.spendingChange != null) ...[
              _MetricRow(
                label: 'Spending change',
                value: _change(comparison.spendingChange!),
                color: comparison.spendingChange! > 0 ? colors.debit : colors.credit,
              ),
              if (comparison.spendingChangePercent != null)
                _MetricRow(
                  label: 'Change (%)',
                  value: '${comparison.spendingChangePercent! > 0 ? '+' : ''}${_percent(comparison.spendingChangePercent!)}',
                ),
              _MetricRow(label: 'Income change', value: _change(comparison.incomeChange!)),
            ] else
              Text('A comparison needs recorded activity in both periods. No activity recorded does not necessarily mean zero spending.', style: small),
          ],
          if (insights.monthTrend.isNotEmpty) ...[
            const Divider(height: 28),
            Text('Three-month trend', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            for (final month in insights.monthTrend) ...[
              _MetricRow(
                label: DateFormat('MMM yyyy').format(month.month) +
                    (month.monthToDate ? ' (to date)' : ''),
                value: month.summary.hasData ? _money(month.summary.expenses) : 'No records',
              ),
              if (month.summary.hasData)
                Text(
                  'Income ${_money(month.summary.income)} · net ${_money(month.summary.net)}',
                  style: small,
                ),
            ],
            Text('Current month is partial; other months cover the full calendar month.', style: small),
          ],
          if (period == AnalyticsPeriod.thisMonth) ...[
            const Divider(height: 28),
            Text('Spending forecast', style: Theme.of(context).textTheme.titleMedium),
            _MetricRow(
              label: 'Average per day',
              value: insights.averageDailySpending == null
                  ? 'Unavailable'
                  : _money(insights.averageDailySpending!, alwaysCents: true),
            ),
            _MetricRow(
              label: 'Estimated month-end spending',
              value: insights.projectedMonthlySpending == null
                  ? 'Unavailable'
                  : _money(insights.projectedMonthlySpending!, alwaysCents: true),
            ),
            Text(
              insights.projectedMonthlySpending == null
                  ? 'A forecast needs positive net spending and at least three calendar days of the month.'
                  : 'Estimate only: days ${insights.elapsedDays}/${insights.monthDays} at the recorded pace. Missing records, one-off purchases and future payments can change this result.',
              style: small,
            ),
          ],
        ],
      ),
    );
  }
}

class _BudgetPacingCard extends StatelessWidget {
  final AppProvider provider;
  final List<BudgetPace> pacing;
  final bool filtered;
  const _BudgetPacingCard({
    required this.provider,
    required this.pacing,
    required this.filtered,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(title: 'Budget pacing', icon: Icons.speed_rounded),
          const SizedBox(height: 8),
          Text(
            filtered
                ? 'Budgets cover all wallets. Switch to All Wallets for budget warnings and projections.'
                : pacing.isEmpty
                ? 'Set an active weekly or monthly category budget to get an early warning before reaching your limit.'
                : 'All-wallet category budgets · estimates based on recorded net spending.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          for (final pace in pacing) ...[
            const Divider(height: 24),
            _budgetRow(context, pace, colors),
          ],
        ],
      ),
    );
  }

  Widget _budgetRow(BuildContext context, BudgetPace pace, ColorScheme colors) {
    final category = provider.getCategoryById(pace.budget.categoryId);
    final label = switch (pace.status) {
      BudgetPaceStatus.exceeded => pace.remaining < 0
          ? 'Over budget by ${_money(-pace.remaining)}'
          : 'Limit reached',
      BudgetPaceStatus.projectedOver => 'At risk of exceeding budget',
      BudgetPaceStatus.nearlyUsed => 'Nearly used',
      BudgetPaceStatus.onTrack => 'On track at recorded pace',
    };
    final color = switch (pace.status) {
      BudgetPaceStatus.exceeded => colors.debit,
      BudgetPaceStatus.projectedOver => colors.debit,
      BudgetPaceStatus.nearlyUsed => colors.primary,
      BudgetPaceStatus.onTrack => colors.credit,
    };
    final percent = (pace.spent / pace.budget.amount).clamp(0.0, 1.0).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${category?.name ?? 'Category'} · ${pace.budget.period.name}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Text(label, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: color)),
        const SizedBox(height: 6),
        BudgetProgressBar(percent: percent, color: color, height: 6),
        _MetricRow(label: 'Net spent', value: '${_money(pace.spent)} / ${_money(pace.budget.amount)}'),
        if (pace.projected != null)
          _MetricRow(label: 'Projected end-of-budget spending', value: _money(pace.projected!)),
        if (pace.remainingPerDay != null)
          _MetricRow(
            label: 'Remaining per day (${pace.daysLeft} days)',
            value: _money(pace.remainingPerDay!, alwaysCents: true),
          ),
      ],
    );
  }
}

/// Keep the existing daily/weekly/monthly spending-allocation feature, while
/// separating its illustrative planning target from actual budgets and forecast.
class _FinanceAdvisorCard extends StatelessWidget {
  final AnalyticsSummary summary;
  final List<BudgetPace> pacing;
  final DateTime now;
  const _FinanceAdvisorCard({
    required this.summary,
    required this.pacing,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    final monthDays = DateTime(now.year, now.month + 1, 0).day;
    // Budgets are global and can overlap; only count one current monthly
    // budget per category. Never add weekly limits to a monthly total.
    final monthly = <String, double>{};
    for (final pace in pacing) {
      final b = pace.budget;
      if (b.period != BudgetPeriod.monthly) continue;
      final old = monthly[b.categoryId];
      if (old == null || b.amount < old) monthly[b.categoryId] = b.amount;
    }
    final budgetTotal = monthly.values.fold<double>(0, (sum, v) => sum + v);
    final income = summary.income;
    final target = income > 0 ? income * 0.8 : budgetTotal;
    final hasTarget = target > 0 && target.isFinite;
    final leftDays = monthDays - now.day;
    final remaining = target - summary.expenses;
    final colors = Theme.of(context).colorScheme;
    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(title: 'Financial Advisor', icon: Icons.psychology_rounded),
          const SizedBox(height: 8),
          Text(
            !hasTarget
                ? 'Record income or create monthly category budgets to see spending allocations.'
                : income > 0
                ? 'Illustrative target: 80% of recorded income this month, not a guarantee of available funds.'
                : 'Illustrative target: sum of active monthly category budgets, which may not cover every expense.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (hasTarget) ...[
            const SizedBox(height: 8),
            _MetricRow(label: 'Daily limit', value: _money(target / monthDays, alwaysCents: true)),
            _MetricRow(label: 'Weekly limit', value: _money(target / monthDays * 7, alwaysCents: true)),
            _MetricRow(label: 'Monthly target', value: _money(target, alwaysCents: true)),
            if (remaining < 0)
              Text('Above this planning target by ${_money(-remaining)}.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.debit))
            else if (leftDays > 0)
              _MetricRow(
                label: 'Remaining target per day',
                value: _money(remaining / leftDays, alwaysCents: true),
              ),
          ],
        ],
      ),
    );
  }
}
