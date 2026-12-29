import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../providers/app_provider.dart';
import '../../models/analytics_summary.dart';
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
        final summary = AnalyticsSummary.fromTransactions(
          provider.walletTransactions, AnalyticsPeriod.values[_selectedPeriod],
        );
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
              child: _SpendingPieChart(provider: provider, summary: summary),
            ),

            
            SliverToBoxAdapter(
              child: _TopMerchantsCard(merchants: summary.merchants),
            ),

            
            if (_selectedPeriod == 0 && provider.selectedWallet == null) SliverToBoxAdapter(
              child: _FinanceAdvisorCard(provider: provider),
            ),

            if (_selectedPeriod == 0 && provider.selectedWallet == null) SliverToBoxAdapter(
              child: _InsightsCard(provider: provider),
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
    final net = income - expenses;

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
              Text(
                '${net >= 0 ? '+' : ''}GH₵${net.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w700,
                  color: net >= 0 ? Theme.of(context).colorScheme.credit : Theme.of(context).colorScheme.debit,
                ),
              ),
            ],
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
        Text('GH₵${amount.toStringAsFixed(0)}',
          style: TextStyle(fontWeight: FontWeight.w700, color: color)),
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
    if (spending.isEmpty) {
      return GlassCard(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text('Spending Breakdown', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            const EmptyState(
              icon: Icons.pie_chart_rounded,
              title: 'No data yet',
              subtitle: 'Spending breakdown will appear here',
            ),
          ],
        ),
      );
    }

    final total = spending.values.fold<double>(0, (s, v) => s + v);
    final entries = spending.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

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
                  Text('GH₵${entry.value.toStringAsFixed(0)}',
                    style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(width: 8),
                  Text('${percent.toInt()}%',
                    style: Theme.of(context).textTheme.labelSmall),
                ],
              ),
            );
          }),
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
    if (merchants.isEmpty) return const SizedBox();
        final maxAmount = (merchants.first['total'] as num).toDouble();

        return GlassCard(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Top Merchants', style: Theme.of(context).textTheme.titleLarge),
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
                          Text('GH₵${amount.toStringAsFixed(0)} ($count)',
                            style: Theme.of(context).textTheme.bodySmall),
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

class _InsightsCard extends StatelessWidget {
  final AppProvider provider;
  const _InsightsCard({required this.provider});

  @override
  Widget build(BuildContext context) {
    final insights = _generateInsights();
    if (insights.isEmpty) return const SizedBox();

    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.lightbulb_rounded, color: AppColors.secondary, size: 22),
              const SizedBox(width: 8),
              Text('Smart Insights', style: Theme.of(context).textTheme.titleLarge),
            ],
          ),
          const SizedBox(height: 12),
          ...insights.map((insight) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(insight['emoji'] ?? '💡', style: const TextStyle(fontSize: 16)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(insight['text']!,
                    style: Theme.of(context).textTheme.bodyMedium),
                ),
              ],
            ),
          )),
        ],
      ),
    );
  }

  List<Map<String, String>> _generateInsights() {
    final insights = <Map<String, String>>[];
    final income = provider.totalIncomeThisMonth;
    final spending = provider.totalSpendingThisMonth;

    if (spending > 0 && income > 0) {
      final savingsRate = ((income - spending) / income * 100).toInt();
      if (savingsRate > 20) {
        insights.add({'emoji': '🟢', 'text': 'Great job! You\'re saving $savingsRate% of your income this month.'});
      } else if (savingsRate > 0) {
        insights.add({'emoji': '🟡', 'text': 'You\'re saving $savingsRate% of your income. Try to push for 20%.'});
      } else {
        insights.add({'emoji': '🔴', 'text': 'You\'re spending more than you earn this month. Consider cutting back.'});
      }
    }

    // Budget warnings
    for (final b in provider.budgets) {
      if (b.isExceeded) {
        final cat = provider.getCategoryById(b.categoryId);
        insights.add({
          'emoji': '🔴',
          'text': 'Your ${cat?.name ?? 'budget'} spending exceeded the limit by GH₵${(b.spent - b.amount).toStringAsFixed(0)}.',
        });
      }
    }

    if (spending > 0) {
      final avgDaily = spending / DateTime.now().day;
      insights.add({
        'emoji': '📊',
        'text': 'Your average daily spending is GH₵${avgDaily.toStringAsFixed(2)}.',
      });
    }

    return insights;
  }
}

class _FinanceAdvisorCard extends StatelessWidget {
  final AppProvider provider;
  const _FinanceAdvisorCard({required this.provider});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final remainingDays = daysInMonth - now.day + 1;

    final income = provider.totalIncomeThisMonth;
    final spent = provider.totalSpendingThisMonth;
    
    final totalBudget = provider.budgets.isEmpty 
        ? 0.0 
        : provider.budgets.fold<double>(0, (sum, b) => sum + b.amount);

    double targetMonthly;
    if (income > 0) {
      targetMonthly = income * 0.8;
    } else if (totalBudget > 0) {
      targetMonthly = totalBudget;
    } else {
      targetMonthly = 0.0;
    }

    final targetWeekly = targetMonthly / 4.33;
    final targetDaily = targetMonthly / daysInMonth;

    final remainingMonthly = targetMonthly - spent;
    final targetDailyRemaining = remainingDays > 0 
        ? (remainingMonthly > 0 ? remainingMonthly / remainingDays : 0.0)
        : 0.0;

    String tipTitle;
    String tipBody;
    Color tipColor;
    IconData tipIcon;

    if (income == 0 && totalBudget == 0) {
      tipTitle = 'Set up your Profile';
      tipBody = 'Add some category budgets or record your income to get personalized spending limits.';
      tipColor = AppColors.secondary;
      tipIcon = Icons.info_outline_rounded;
    } else if (spent > targetMonthly) {
      tipTitle = 'Budget Exceeded';
      tipBody = 'You have already exceeded your recommended spending limit of GH₵${targetMonthly.toStringAsFixed(0)} for this month. Consider freezing non-essential expenses.';
      tipColor = Theme.of(context).colorScheme.debit;
      tipIcon = Icons.warning_amber_rounded;
    } else if (spent / now.day > targetDaily * 1.1) {
      tipTitle = 'Watch your Pace';
      tipBody = 'You are spending a bit too fast. Try keeping your daily spending under GH₵${targetDailyRemaining.toStringAsFixed(0)} to finish the month comfortably.';
      tipColor = AppColors.secondary;
      tipIcon = Icons.speed_rounded;
    } else {
      tipTitle = 'On Track!';
      tipBody = 'Outstanding financial discipline! You are well within your limits. Based on your recorded income and expenses, aim for GH₵${targetDailyRemaining.toStringAsFixed(0)} per day.';
      tipColor = Theme.of(context).colorScheme.credit;
      tipIcon = Icons.check_circle_outline_rounded;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(Icons.psychology_rounded, color: Colors.white, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Financial Advisor',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Personalized Spending Allocations',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              _buildTargetCard(
                context: context,
                title: 'Daily Limit',
                amount: targetDaily,
                subtitle: 'Recommended',
              ),
              const SizedBox(width: 8),
              _buildTargetCard(
                context: context,
                title: 'Weekly Limit',
                amount: targetWeekly,
                subtitle: 'Recommended',
              ),
              const SizedBox(width: 8),
              _buildTargetCard(
                context: context,
                title: 'Monthly Limit',
                amount: targetMonthly,
                subtitle: 'Target budget',
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (income > 0 || totalBudget > 0)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.calendar_today_rounded, color: Theme.of(context).colorScheme.primary, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 12),
                        children: [
                          const TextSpan(text: 'Current Daily Budget Pace: '),
                          TextSpan(
                            text: 'GH₵${targetDailyRemaining.toStringAsFixed(2)}/day',
                            style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary),
                          ),
                          TextSpan(text: ' (for next $remainingDays days)'),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tipColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: tipColor.withValues(alpha: 0.2),
                width: 1,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(tipIcon, color: tipColor, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tipTitle,
                        style: TextStyle(
                          color: tipColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tipBody,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: isDark ? Colors.white.withValues(alpha: 0.8) : Colors.black.withValues(alpha: 0.7),
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTargetCard({
    required BuildContext context,
    required String title,
    required double amount,
    required String subtitle,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withValues(alpha: 0.03) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? Colors.white.withValues(alpha: 0.05) : Theme.of(context).colorScheme.outlineVariant,
            width: 1,
          ),
          boxShadow: isDark ? null : [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'GH₵${amount.toStringAsFixed(0)}',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 9,
                color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
