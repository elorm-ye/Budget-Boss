import '../security/lock_screen.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/app_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/common/widgets.dart';
import '../../models/budget.dart';
import 'package:intl/intl.dart';

class BudgetsScreen extends StatelessWidget {
  const BudgetsScreen({super.key});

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
              title: const Text('Budgets'),
              actions: [
                IconButton.filledTonal(
                  tooltip: 'Create budget',
                  icon: const Icon(Icons.add_rounded),
                  onPressed: () => _showCreateBudgetSheet(context, provider),
                ),
              ],
            ),

            
            SliverToBoxAdapter(
              child: _MonthlySummaryCard(provider: provider),
            ),

            
            SliverToBoxAdapter(
              child: SectionHeader(title: 'Active Budgets'),
            ),

            if (provider.budgets.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.account_balance_wallet_rounded,
                  title: 'No budgets set',
                  subtitle: 'Create budgets to track your spending limits by category',
                  actionLabel: 'Create Budget',
                  onAction: () => _showCreateBudgetSheet(context, provider),
                ),
              )
            else
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final budget = provider.budgets[index];
                    final cat = provider.getCategoryById(budget.categoryId);
                    return _BudgetCard(
                      budget: budget,
                      categoryName: cat?.name ?? 'Unknown',
                      categoryIcon: cat?.iconData ?? Icons.circle,
                      categoryColor: cat?.colorValue ?? AppColors.textTertiary,
                      onTap: () => _showBudgetDetails(context, budget, provider),
                      onDelete: () async {
                        if (await confirmSensitiveAction(context) && context.mounted) {
                          await provider.deleteBudget(budget.id);
                        }
                      },
                    );
                  },
                  childCount: provider.budgets.length,
                ),
              ),

            const SliverToBoxAdapter(child: SizedBox(height: 100)),
          ],
        );
      },
    );
  }

  void _showCreateBudgetSheet(BuildContext context, AppProvider provider) {
    final amountController = TextEditingController();
    String? selectedCategory;
    BudgetPeriod selectedPeriod = BudgetPeriod.monthly;

    showBossSheet(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          return Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40, height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.textTertiary,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text('Create Budget', style: Theme.of(ctx).textTheme.headlineSmall),
                  const SizedBox(height: 20),

                  DropdownButtonFormField<String>(
                    initialValue: selectedCategory,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: provider.categories.map((c) {
                      return DropdownMenuItem(
                        value: c.id,
                        child: Row(
                          children: [
                            Icon(c.iconData, size: 20, color: c.colorValue),
                            const SizedBox(width: 8),
                            Text(c.name),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (v) => setState(() => selectedCategory = v),
                  ),
                  const SizedBox(height: 12),

                  TextField(
                    controller: amountController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Budget Amount (GH₵)',
                      prefixText: 'GH₵ ',
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Period Toggle
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => selectedPeriod = BudgetPeriod.weekly),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: selectedPeriod == BudgetPeriod.weekly
                                  ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.1) : Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: selectedPeriod == BudgetPeriod.weekly
                                    ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outlineVariant,
                              ),
                            ),
                            child: Center(
                              child: Text('Weekly',
                                style: TextStyle(
                                  color: selectedPeriod == BudgetPeriod.weekly
                                      ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => selectedPeriod = BudgetPeriod.monthly),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: selectedPeriod == BudgetPeriod.monthly
                                  ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.1) : Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: selectedPeriod == BudgetPeriod.monthly
                                    ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outlineVariant,
                              ),
                            ),
                            child: Center(
                              child: Text('Monthly',
                                style: TextStyle(
                                  color: selectedPeriod == BudgetPeriod.monthly
                                      ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        final amount = double.tryParse(amountController.text);
                        if (amount == null || !amount.isFinite || amount <= 0 || selectedCategory == null) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a positive amount and category.')));
                          return;
                        }

                        final now = DateTime.now();
                        DateTime startDate, endDate;
                        if (selectedPeriod == BudgetPeriod.monthly) {
                          startDate = DateTime(now.year, now.month, 1);
                          endDate = DateTime(now.year, now.month + 1, 1).subtract(const Duration(microseconds: 1));
                        } else {
                          final weekday = now.weekday;
                          startDate = now.subtract(Duration(days: weekday - 1));
                          startDate = DateTime(startDate.year, startDate.month, startDate.day);
                          endDate = DateTime(startDate.year, startDate.month, startDate.day + 7).subtract(const Duration(microseconds: 1));
                        }

                        final budget = Budget(
                          id: DateTime.now().millisecondsSinceEpoch.toString(),
                          categoryId: selectedCategory!,
                          amount: amount,
                          period: selectedPeriod,
                          startDate: startDate,
                          endDate: endDate,
                        );
                        await provider.addBudget(budget);
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: const Text('Create Budget'),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
          );
        },
      ),
    );
  }

  void _showBudgetDetails(BuildContext context, Budget budget, AppProvider provider) {
    final cat = provider.getCategoryById(budget.categoryId);
    showBossSheet(
      context: context,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56, height: 56,
                decoration: BoxDecoration(
                  color: (cat?.colorValue ?? Theme.of(context).colorScheme.primary).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(cat?.iconData ?? Icons.circle,
                  color: cat?.colorValue ?? Theme.of(context).colorScheme.primary, size: 28),
              ),
              const SizedBox(height: 12),
              Text(cat?.name ?? 'Budget', style: Theme.of(ctx).textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(budget.statusLabel,
                style: TextStyle(
                  color: budget.isExceeded ? AppColors.danger
                      : budget.isWarning90 ? AppColors.warning
                      : AppColors.success,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 20),
              BudgetProgressBar(percent: budget.percentUsed, height: 12),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Spent: GH₵${budget.spent.toStringAsFixed(2)}',
                    style: Theme.of(ctx).textTheme.bodyMedium),
                  Text('Limit: GH₵${budget.amount.toStringAsFixed(2)}',
                    style: Theme.of(ctx).textTheme.bodyMedium),
                ],
              ),
              const SizedBox(height: 8),
              Text('Remaining: GH₵${budget.remaining.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w700,
                  color: budget.remaining >= 0 ? Theme.of(context).colorScheme.credit : Theme.of(context).colorScheme.debit,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${budget.period == BudgetPeriod.monthly ? 'Monthly' : 'Weekly'} • '
                '${DateFormat('dd MMM').format(budget.startDate)} - ${DateFormat('dd MMM').format(budget.endDate)}',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () async {
                    if (!await confirmSensitiveAction(ctx) || !ctx.mounted) return;
                    await provider.deleteBudget(budget.id);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    side: const BorderSide(color: AppColors.danger),
                  ),
                  child: const Text('Delete Budget'),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }
}

class _MonthlySummaryCard extends StatelessWidget {
  final AppProvider provider;
  const _MonthlySummaryCard({required this.provider});

  @override
  Widget build(BuildContext context) {
    final totalBudget = provider.budgets.fold<double>(0, (sum, b) => sum + b.amount);
    final totalSpent = provider.budgets.fold<double>(0, (sum, b) => sum + b.spent);
    final percent = totalBudget > 0 ? totalSpent / totalBudget : 0.0;

    return GlassCard(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: Text('Monthly Overview', style: Theme.of(context).textTheme.titleLarge)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: percent >= 1.0
                      ? AppColors.danger.withValues(alpha: 0.1)
                      : Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${(percent * 100).toInt()}%',
                  style: TextStyle(
                    color: percent >= 1.0 ? AppColors.danger : Theme.of(context).colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          BudgetProgressBar(percent: percent, height: 14),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('GH₵${totalSpent.toStringAsFixed(0)} spent',
                style: Theme.of(context).textTheme.bodySmall),
              Text('GH₵${totalBudget.toStringAsFixed(0)} total budget',
                style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ],
      ),
    );
  }
}

class _BudgetCard extends StatelessWidget {
  final Budget budget;
  final String categoryName;
  final IconData categoryIcon;
  final Color categoryColor;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _BudgetCard({
    required this.budget, required this.categoryName,
    required this.categoryIcon, required this.categoryColor,
    required this.onTap, required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 40, height: 40,
                decoration: BoxDecoration(
                  color: categoryColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(categoryIcon, color: categoryColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(categoryName, style: Theme.of(context).textTheme.titleMedium),
                    Text(
                      budget.period == BudgetPeriod.monthly ? 'Monthly' : 'Weekly',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'GH₵${budget.spent.toStringAsFixed(0)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: budget.isExceeded ? AppColors.danger : null,
                    ),
                  ),
                  Text('of GH₵${budget.amount.toStringAsFixed(0)}',
                    style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          BudgetProgressBar(percent: budget.percentUsed),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                budget.isExceeded
                    ? 'Over by GH₵${(budget.spent - budget.amount).toStringAsFixed(0)}'
                    : 'GH₵${budget.remaining.toStringAsFixed(0)} remaining',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: budget.isExceeded ? AppColors.danger : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              Text('${(budget.percentUsed * 100).toInt()}%',
                style: Theme.of(context).textTheme.labelSmall),
            ],
          ),
        ],
      ),
    );
  }
}
