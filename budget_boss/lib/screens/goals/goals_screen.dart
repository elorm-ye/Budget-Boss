import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/app_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/common/widgets.dart';
import '../../models/savings_goal.dart';
import 'package:intl/intl.dart';

class GoalsScreen extends StatelessWidget {
  const GoalsScreen({super.key});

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
              title: const Text('Savings Goals'),
              actions: [
                IconButton(
                  icon: const Icon(Icons.add_rounded),
                  onPressed: () => _showCreateGoalSheet(context, provider),
                ),
              ],
            ),

            // Total Savings Summary
            SliverToBoxAdapter(
              child: _TotalSavingsCard(goals: provider.goals),
            ),

            if (provider.goals.isEmpty)
              SliverFillRemaining(
                child: EmptyState(
                  icon: Icons.savings_rounded,
                  title: 'No savings goals',
                  subtitle: 'Set goals to stay motivated and track your savings progress',
                  actionLabel: 'Create Goal',
                  onAction: () => _showCreateGoalSheet(context, provider),
                ),
              )
            else
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    return _GoalCard(
                      goal: provider.goals[index],
                      onContribute: () => _showContributeSheet(
                        context, provider, provider.goals[index],
                      ),
                      onDelete: () => provider.deleteGoal(provider.goals[index].id),
                    );
                  },
                  childCount: provider.goals.length,
                ),
              ),

            const SliverToBoxAdapter(child: SizedBox(height: 100)),
          ],
        );
      },
    );
  }

  void _showCreateGoalSheet(BuildContext context, AppProvider provider) {
    final nameController = TextEditingController();
    final amountController = TextEditingController();
    String selectedEmoji = '🎯';
    DateTime? deadline;

    final emojis = ['🎯', '🏠', '🚗', '📱', '✈️', '🎓', '💍', '🛍️', '💰', '🏥'];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return Container(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Padding(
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
                  Text('New Savings Goal', style: Theme.of(ctx).textTheme.headlineSmall),
                  const SizedBox(height: 20),

                  // Emoji picker
                  Text('Choose an icon', style: Theme.of(ctx).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: emojis.map((e) => GestureDetector(
                      onTap: () => setState(() => selectedEmoji = e),
                      child: Container(
                        width: 44, height: 44,
                        decoration: BoxDecoration(
                          color: selectedEmoji == e
                              ? AppColors.primary.withValues(alpha: 0.15) : null,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selectedEmoji == e
                                ? AppColors.primary : AppColors.border,
                          ),
                        ),
                        child: Center(child: Text(e, style: const TextStyle(fontSize: 20))),
                      ),
                    )).toList(),
                  ),
                  const SizedBox(height: 16),

                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(labelText: 'Goal Name'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Target Amount (GH₵)',
                      prefixText: 'GH₵ ',
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Deadline picker
                  GestureDetector(
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: DateTime.now().add(const Duration(days: 30)),
                        firstDate: DateTime.now(),
                        lastDate: DateTime.now().add(const Duration(days: 3650)),
                      );
                      if (picked != null) setState(() => deadline = picked);
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Deadline (Optional)',
                        suffixIcon: Icon(Icons.calendar_today_rounded, size: 20),
                      ),
                      child: Text(
                        deadline != null
                            ? DateFormat('dd MMM yyyy').format(deadline!)
                            : 'No deadline set',
                        style: Theme.of(ctx).textTheme.bodyMedium,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        final amount = double.tryParse(amountController.text);
                        if (amount == null || nameController.text.isEmpty) return;

                        final goal = SavingsGoal(
                          id: DateTime.now().millisecondsSinceEpoch.toString(),
                          name: nameController.text,
                          targetAmount: amount,
                          deadline: deadline,
                          createdDate: DateTime.now(),
                          emoji: selectedEmoji,
                        );
                        await provider.addGoal(goal);
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: const Text('Create Goal'),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showContributeSheet(BuildContext context, AppProvider provider, SavingsGoal goal) {
    final amountController = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Container(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${goal.emoji ?? '🎯'} ${goal.name}',
                  style: Theme.of(ctx).textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text('GH₵${goal.remaining.toStringAsFixed(2)} remaining',
                  style: Theme.of(ctx).textTheme.bodySmall),
                const SizedBox(height: 20),
                TextField(
                  controller: amountController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Amount to save (GH₵)',
                    prefixText: 'GH₵ ',
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () async {
                      final amount = double.tryParse(amountController.text);
                      if (amount == null || amount <= 0) return;
                      await provider.contributeToGoal(goal.id, amount);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    child: const Text('Save'),
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TotalSavingsCard extends StatelessWidget {
  final List<SavingsGoal> goals;
  const _TotalSavingsCard({required this.goals});

  @override
  Widget build(BuildContext context) {
    final totalTarget = goals.fold<double>(0, (s, g) => s + g.targetAmount);
    final totalSaved = goals.fold<double>(0, (s, g) => s + g.currentAmount);
    final completed = goals.where((g) => g.isCompleted).length;

    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: AppColors.goldGradient,
        boxShadow: [
          BoxShadow(
            color: AppColors.secondary.withValues(alpha: 0.3),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.savings_rounded, color: Colors.white, size: 28),
              const SizedBox(width: 10),
              Text('Total Savings',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9),
                  fontSize: 16, fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'GH₵ ${totalSaved.toStringAsFixed(2)}',
            style: const TextStyle(
              color: Colors.white, fontSize: 32, fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'of GH₵${totalTarget.toStringAsFixed(0)} target • $completed/${goals.length} completed',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _GoalCard extends StatelessWidget {
  final SavingsGoal goal;
  final VoidCallback onContribute;
  final VoidCallback onDelete;

  const _GoalCard({
    required this.goal, required this.onContribute, required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(goal.emoji ?? '🎯', style: const TextStyle(fontSize: 28)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(goal.name, style: Theme.of(context).textTheme.titleMedium),
                    if (goal.deadline != null)
                      Text(
                        '${goal.daysRemaining} days left',
                        style: TextStyle(
                          fontSize: 12,
                          color: (goal.daysRemaining ?? 0) < 7
                              ? AppColors.warning : AppColors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (goal.isCompleted)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text('✅ Done',
                    style: TextStyle(color: AppColors.success, fontSize: 12, fontWeight: FontWeight.w600)),
                )
              else
                PopupMenuButton(
                  icon: const Icon(Icons.more_vert, size: 20),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                  onSelected: (v) { if (v == 'delete') onDelete(); },
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'GH₵${goal.currentAmount.toStringAsFixed(0)}',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18,
                  color: Color(goal.color)),
              ),
              Text(
                'GH₵${goal.targetAmount.toStringAsFixed(0)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 8),
          BudgetProgressBar(percent: goal.progress, color: Color(goal.color), height: 10),
          const SizedBox(height: 10),

          Row(
            children: [
              Text('${goal.percentComplete}% complete',
                style: Theme.of(context).textTheme.labelSmall),
              const Spacer(),
              if (!goal.isCompleted)
                SizedBox(
                  height: 32,
                  child: ElevatedButton.icon(
                    onPressed: onContribute,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add', style: TextStyle(fontSize: 12)),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      backgroundColor: Color(goal.color),
                    ),
                  ),
                ),
            ],
          ),

          if (goal.dailySavingsNeeded != null && !goal.isCompleted) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: (isDark ? AppColors.darkSurfaceVariant : AppColors.surfaceVariant),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '💡 Save GH₵${goal.dailySavingsNeeded!.toStringAsFixed(2)}/day to reach your goal',
                style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
