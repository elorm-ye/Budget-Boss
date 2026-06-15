import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../providers/app_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/common/widgets.dart';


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
        return CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverAppBar(
              floating: true,
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              title: const Text('Analytics'),
            ),

            // Period Selector
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    _PeriodTab(label: 'This Month', isSelected: _selectedPeriod == 0,
                      onTap: () => setState(() => _selectedPeriod = 0)),
                    const SizedBox(width: 8),
                    _PeriodTab(label: 'Last Month', isSelected: _selectedPeriod == 1,
                      onTap: () => setState(() => _selectedPeriod = 1)),
                    const SizedBox(width: 8),
                    _PeriodTab(label: '3 Months', isSelected: _selectedPeriod == 2,
                      onTap: () => setState(() => _selectedPeriod = 2)),
                  ],
                ),
              ),
            ),

            // Income vs Expenses Summary
            SliverToBoxAdapter(
              child: _IncomeVsExpenseCard(provider: provider),
            ),

            // Spending by Category Pie Chart
            SliverToBoxAdapter(
              child: _SpendingPieChart(provider: provider),
            ),

            // Top Merchants
            SliverToBoxAdapter(
              child: _TopMerchantsCard(provider: provider),
            ),

            // Smart Insights
            SliverToBoxAdapter(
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
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? AppColors.primary : AppColors.border,
            ),
          ),
          child: Center(
            child: Text(label,
              style: TextStyle(
                color: isSelected ? Colors.white : AppColors.textSecondary,
                fontSize: 13, fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IncomeVsExpenseCard extends StatelessWidget {
  final AppProvider provider;
  const _IncomeVsExpenseCard({required this.provider});

  @override
  Widget build(BuildContext context) {
    final income = provider.totalIncomeThisMonth;
    final expenses = provider.totalSpendingThisMonth;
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
                  color: AppColors.credit,
                ),
              ),
              Container(
                width: 1, height: 50,
                color: AppColors.border,
              ),
              Expanded(
                child: _FlowItem(
                  label: 'Expenses',
                  amount: expenses,
                  icon: Icons.arrow_upward_rounded,
                  color: AppColors.debit,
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
                  color: net >= 0 ? AppColors.credit : AppColors.debit,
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
  const _SpendingPieChart({required this.provider});

  @override
  Widget build(BuildContext context) {
    final spending = provider.spendingByCategory;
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
      const Color(0xFFFF6B35), const Color(0xFF4E89AE), const Color(0xFF9B59B6),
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
          ...entries.asMap().entries.take(6).map((e) {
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
  final AppProvider provider;
  const _TopMerchantsCard({required this.provider});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: provider.getTopMerchants(),
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data!.isEmpty) return const SizedBox();
        final merchants = snapshot.data!;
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
      },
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
                Text(insight['emoji']!, style: const TextStyle(fontSize: 16)),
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
        insights.add({'emoji': '🎉', 'text': 'Great job! You\'re saving $savingsRate% of your income this month.'});
      } else if (savingsRate > 0) {
        insights.add({'emoji': '💡', 'text': 'You\'re saving $savingsRate% of your income. Try to push for 20%.'});
      } else {
        insights.add({'emoji': '⚠️', 'text': 'You\'re spending more than you earn this month. Consider cutting back.'});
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
