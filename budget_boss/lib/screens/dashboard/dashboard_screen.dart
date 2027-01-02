import '../security/lock_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import '../../providers/app_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/common/widgets.dart';
import '../../models/transaction.dart';
import '../../models/wallet.dart';
import '../../widgets/common/wallet_selector.dart';
import '../../widgets/common/recurring_summary_card.dart';
import '../../services/export_service.dart';
import '../../services/sms_tracking_service.dart';
import '../settings/settings_screen.dart';
import '../accounts/accounts_screen.dart';
import '../goals/goals_screen.dart' show resolveGoalIcon;
import 'package:intl/intl.dart';

class DashboardScreen extends StatelessWidget {
  final void Function(int)? onSwitchTab;
  const DashboardScreen({super.key, this.onSwitchTab});

  @override
  Widget build(BuildContext context) {
    return Consumer<AppProvider>(
      builder: (context, provider, _) {
        if (provider.isLoading) {
          return const Center(child: CircularProgressIndicator());
        }
        if (provider.loadError != null) {
          return Center(child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(provider.loadError!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton(onPressed: provider.initialize, child: const Text('Retry')),
            ]),
          ));
        }
        final overview = provider.walletOverview;
        final selected = provider.selectedWallet;
        final records = overview.recordsFor(selected);
        final recent = records.take(10).toList();
        final now = DateTime.now();
        final monthly = overview.monthly(selected, now: now);
        final opening = overview.openingBalance(selected, now: now);
        final receipt = selected == null ? null : overview.latestReportedBalance(selected);
        final balance = selected == null ? overview.combinedReportedBalance : selected.isCustom ? overview.accountBalance(selected) : receipt?.balance;
        final balanceNote = selected == null
            ? overview.balanceSummary
            : selected.isCustom
                ? 'Calculated from opening balance and posted records'
                : receipt == null
                ? 'No reported balance for this wallet'
                : '${DateFormat("dd MMM, HH:mm").format(receipt.date.toLocal())} • SMS snapshot${overview.hasVerifiedCurrentBalance(selected) ? "" : " • SIM not verified"}';
        return RefreshIndicator(
          onRefresh: () async {
            try {
              final supported = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
              final report = await SmsTrackingService.instance.refreshHome(provider, supported: supported);
              if (supported && report == null && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('SMS access is off. Saved records refreshed. Enable SMS access in Settings to sync balances.')),
                );
              }
            } catch (_) {
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('SMS refresh failed. Your saved records are available; try again or check SMS source in Settings.')),
              );
            }
          },
          color: Theme.of(context).colorScheme.primary,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              SliverAppBar(
                floating: true,
                toolbarHeight: 76,
                backgroundColor: Theme.of(context).scaffoldBackgroundColor,
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Budget Boss',
                      style: Theme.of(context).textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(_getGreeting(),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
                actions: [
                  IconButton.filledTonal(
                    tooltip: provider.isDarkMode ? 'Light mode' : 'Dark mode',
                    icon: Icon(
                      provider.isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                    ),
                    onPressed: provider.toggleDarkMode,
                  ),
                  IconButton(
                    icon: const Icon(Icons.settings_rounded),
                    tooltip: 'Settings',
                    onPressed: () {
                      Navigator.push(context,
                        MaterialPageRoute(builder: (_) => const Scaffold(body: SettingsScreen())),
                      );
                    },
                  ),
                  const SizedBox(width: 4),
                ],
              ),

              
              SliverToBoxAdapter(child: WalletSelector(provider: provider)),
              SliverToBoxAdapter(
                child: BalanceCard(
                  balance: balance,
                  balanceTitle: selected == null ? 'Reported wallet balances' : selected.isCustom ? 'Account balance' : 'Latest MoMo Balance',
                  balanceNote: balanceNote,
                  spending: monthly.expenses,
                  income: monthly.income,
                  openingLabel: selected == null ? 'MoMo opening balance' : 'Opening balance',
                  openingBalance: opening.amount,
                  openingNote: opening.note,
                  monthLabel: DateFormat('MMMM').format(now),
                ),
              ),

              
              SliverToBoxAdapter(
                child: _QuickActions(
                  onSwitchTab: onSwitchTab,
                ),
              ),

              
              if (selected == null && overview.hasActiveCustomAccounts)
                SliverToBoxAdapter(child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Card(child: ListTile(
                    leading: const Icon(Icons.account_balance_wallet_outlined),
                    title: const Text('Managed account total'),
                    subtitle: const Text('Calculated ledger balances'),
                    trailing: Text('GH₵${overview.customAccountTotal.toStringAsFixed(2)}'),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AccountsScreen())),
                  )),
                )),

              if (selected == null && provider.budgets.isNotEmpty)
                SliverToBoxAdapter(
                  child: _BudgetOverview(budgets: provider.budgets, provider: provider, onManage: () => onSwitchTab?.call(2)),
                ),

              
              if (selected == null && provider.goals.isNotEmpty)
                SliverToBoxAdapter(
                  child: _GoalsPreview(goals: provider.goals, onViewAll: () => onSwitchTab?.call(3)),
                ),

              
              SliverToBoxAdapter(
                child: SectionHeader(
                  title: 'Recent Transactions',
                  actionText: 'See All',
                  onAction: () => onSwitchTab?.call(1),
                ),
              ),
              if (recent.isEmpty)
                SliverToBoxAdapter(
                  child: EmptyState(
                    icon: Icons.receipt_long_rounded,
                    title: 'No transactions yet',
                    subtitle: 'Your MoMo transactions will appear here automatically',
                  ),
                )
              else
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final t = recent[index];
                      final cat = provider.getCategoryById(t.categoryId);
                      return TransactionTile(
                        title: t.merchant,
                        subtitle: '${DateFormat('dd MMM, hh:mm a').format(t.date)} • ${overview.label(overview.keyForTransaction(t))}${t.kind == TransactionKind.ordinary ? '' : ' • ${t.kindLabel}'}',
                        amount: t.amount,
                        isCredit: t.isCredit,
                        icon: cat?.iconData ?? Icons.circle,
                        iconColor: cat?.colorValue ?? AppColors.textTertiary,
                      );
                    },
                    childCount: recent.length,
                  ),
                ),

              const SliverToBoxAdapter(child: RecurringSummaryCard()),
              const SliverToBoxAdapter(child: SizedBox(height: 100)),
            ],
          ),
        );
      },
    );
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good Morning';
    if (hour < 17) return 'Good Afternoon';
    return 'Good Evening';
  }
}

class _QuickActions extends StatelessWidget {
  final void Function(int)? onSwitchTab;
  const _QuickActions({this.onSwitchTab});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _ActionButton(
            icon: Icons.add_rounded,
            label: 'Add',
            color: colors.primary, foreground: colors.onPrimary,
            onTap: () => _showAddTransactionSheet(context),
          ),
          const SizedBox(width: 6),
          _ActionButton(
            icon: Icons.pie_chart_rounded,
            label: 'Reports',
            color: colors.secondaryContainer, foreground: colors.onSecondaryContainer,
            onTap: () => onSwitchTab?.call(4),
          ),
          const SizedBox(width: 6),
          _ActionButton(
            icon: Icons.savings_rounded,
            label: 'Goals',
            color: const Color(0xFFD5E6FF), foreground: const Color(0xFF0D3975),
            onTap: () => onSwitchTab?.call(3),
          ),
          const SizedBox(width: 6),
          _ActionButton(
            icon: Icons.file_download_outlined,
            label: 'Export',
            color: colors.surfaceContainer, foreground: colors.primary,
            onTap: () => showExportSheet(context),
          ),
        ],
      ),
    );
  }

  void _showAddTransactionSheet(BuildContext context) {
    final provider = context.read<AppProvider>();
    final amountController = TextEditingController();
    final merchantController = TextEditingController();
    String? selectedCategory;
    TransactionType selectedType = TransactionType.debit;
    final wallets = provider.walletOverview;
    final walletChoices = {WalletKey.unassigned, ...wallets.assignableKeys}.toList();
    WalletKey selectedWallet = walletChoices.contains(provider.selectedWallet) ? provider.selectedWallet! : WalletKey.unassigned;
    DateTime entryDate = DateTime.now();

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
                  Text('Add Transaction',
                    style: Theme.of(ctx).textTheme.headlineSmall),
                  const SizedBox(height: 20),

                  
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => selectedType = TransactionType.debit),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: selectedType == TransactionType.debit
                                  ? Theme.of(context).colorScheme.debit.withValues(alpha: 0.1)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: selectedType == TransactionType.debit
                                    ? Theme.of(context).colorScheme.debit : Theme.of(context).colorScheme.outlineVariant,
                              ),
                            ),
                            child: Center(
                              child: Text('Expense',
                                style: TextStyle(
                                  color: selectedType == TransactionType.debit
                                      ? Theme.of(context).colorScheme.debit : Theme.of(context).colorScheme.onSurfaceVariant,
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
                          onTap: () => setState(() => selectedType = TransactionType.credit),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: selectedType == TransactionType.credit
                                  ? Theme.of(context).colorScheme.credit.withValues(alpha: 0.1)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: selectedType == TransactionType.credit
                                    ? Theme.of(context).colorScheme.credit : Theme.of(context).colorScheme.outlineVariant,
                              ),
                            ),
                            child: Center(
                              child: Text('Income',
                                style: TextStyle(
                                  color: selectedType == TransactionType.credit
                                      ? Theme.of(context).colorScheme.credit : Theme.of(context).colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  TextField(
                    controller: amountController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Amount (GH₵)',
                      prefixText: 'GH₵ ',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: merchantController,
                    decoration: const InputDecoration(
                      labelText: 'Merchant / Description',
                    ),
                  ),
                  const SizedBox(height: 12),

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
                  DropdownButtonFormField<WalletKey>(
                    initialValue: selectedWallet,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Wallet'),
                    items: walletChoices.map((key) => DropdownMenuItem(
                      value: key,
                      child: Text(wallets.label(key), overflow: TextOverflow.ellipsis),
                    )).toList(),
                    onChanged: (v) => setState(() => selectedWallet = v ?? WalletKey.unassigned),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    icon: const Icon(Icons.event_outlined),
                    label: Text('Date: ${DateFormat('dd MMM yyyy').format(entryDate)}'),
                    onPressed: () async {
                      final chosen = await showDatePicker(context: ctx, initialDate: entryDate,
                        firstDate: DateTime(1970), lastDate: DateTime.now());
                      if (chosen != null && ctx.mounted) setState(() {
                        final now = DateTime.now();
                        entryDate = DateTime(chosen.year, chosen.month, chosen.day, now.hour, now.minute);
                      });
                    },
                  ),
                  const SizedBox(height: 16),

                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        final amount = double.tryParse(amountController.text);
                        if (amount == null || !amount.isFinite || amount <= 0 || merchantController.text.trim().isEmpty || selectedCategory == null) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a positive amount, merchant and category.')));
                          return;
                        }
                        try {
                          await provider.addManualTransaction(
                            amount: amount, type: selectedType, categoryId: selectedCategory!,
                            merchant: merchantController.text.trim(), wallet: selectedWallet,
                            date: entryDate,
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                        } catch (_) {
                          if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                            content: Text('Could not add transaction. Enter a valid amount and active wallet.')));
                        }
                      },
                      child: const Text('Add Transaction'),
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
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final Color foreground;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon, required this.label,
    required this.color, required this.foreground, required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          foregroundColor: foreground, backgroundColor: color,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 2),
        ).copyWith(
          shape: WidgetStateProperty.resolveWith((states) => RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(states.contains(WidgetState.pressed) ? 12 : 26),
          )),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 25),
          const SizedBox(height: 5),
          FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: const TextStyle(fontSize: 13))),
        ]),
      ),
    );
  }
}

class _BudgetOverview extends StatelessWidget {
  final List budgets;
  final AppProvider provider;

  final VoidCallback onManage;
  const _BudgetOverview({required this.budgets, required this.provider, required this.onManage});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SectionHeader(title: 'Budget Status', actionText: 'Manage', onAction: onManage),
        ...budgets.take(3).map((b) {
          final cat = provider.getCategoryById(b.categoryId);
          return GlassCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(cat?.iconData ?? Icons.circle,
                      color: cat?.colorValue ?? AppColors.textTertiary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(cat?.name ?? 'Budget',
                        style: Theme.of(context).textTheme.titleMedium),
                    ),
                    Text(
                      'GH₵${b.spent.toStringAsFixed(0)} / ${b.amount.toStringAsFixed(0)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                BudgetProgressBar(percent: b.percentUsed),
              ],
            ),
          );
        }),
      ],
    );
  }
}

class _GoalsPreview extends StatelessWidget {
  final List goals;

  final VoidCallback onViewAll;
  const _GoalsPreview({required this.goals, required this.onViewAll});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SectionHeader(title: 'Savings Goals', actionText: 'View All', onAction: onViewAll),
        SizedBox(
          height: 130,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: goals.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final g = goals[index];
              return Container(
                width: 160,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(g.color).withValues(alpha: 0.15),
                      Color(g.color).withValues(alpha: 0.05),
                    ],
                  ),
                  border: Border.all(color: Color(g.color).withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(resolveGoalIcon(g.emoji), size: 24, color: Color(g.color)),
                    const SizedBox(height: 6),
                    Text(g.name,
                      style: Theme.of(context).textTheme.titleSmall,
                      overflow: TextOverflow.ellipsis),
                    const Spacer(),
                    BudgetProgressBar(
                      percent: g.progress,
                      color: Color(g.color),
                    ),
                    const SizedBox(height: 4),
                    Text('${g.percentComplete}%',
                      style: TextStyle(
                        color: Color(g.color),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

void showExportSheet(BuildContext context) {
  final provider = context.read<AppProvider>();
  final wallet = provider.selectedWallet;
  final overview = provider.walletOverview;
  final walletLabel = wallet == null ? 'All Wallets' : overview.label(wallet);
  showBossSheet(
    context: context,
    builder: (ctx) => Container(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Export Data', style: Theme.of(ctx).textTheme.headlineSmall),
          Text(walletLabel),
          const SizedBox(height: 16),
          ListTile(
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.table_chart, color: AppColors.success),
            ),
            title: const Text('Export as CSV'),
            subtitle: const Text('Spreadsheet format'),
            onTap: () async {
              Navigator.pop(ctx);
              try {
                if (!await confirmSensitiveAction(context) || !context.mounted) return;
                await ExportService.instance.exportToCsv(wallet: wallet, activeSims: overview.sims);
              } catch (_) {
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('CSV export failed. Please try again.')),
                );
              }
            },
          ),
          ListTile(
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.picture_as_pdf, color: AppColors.danger),
            ),
            title: const Text('Export as PDF'),
            subtitle: const Text('Printable report'),
            onTap: () async {
              Navigator.pop(ctx);
              try {
                if (!await confirmSensitiveAction(context) || !context.mounted) return;
                final messenger = ScaffoldMessenger.of(context);
                final progress = messenger.showSnackBar(const SnackBar(
                  content: Text('Preparing PDF statement…'),
                  duration: Duration(seconds: 30),
                ));
                try {
                  await ExportService.instance.exportToPdf(wallet: wallet, activeSims: overview.sims);
                } finally {
                  progress.close();
                }
              } catch (_) {
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('PDF export failed. Please try again.')),
                );
              }
            },
          ),
          const SizedBox(height: 12),
        ],
      ),
    ),
  );
}
