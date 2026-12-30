import '../security/lock_screen.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/app_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/common/widgets.dart';
import '../../models/transaction.dart';
import '../../models/wallet.dart';
import 'reconciliation_screen.dart';
import '../../widgets/common/wallet_selector.dart';
import 'package:intl/intl.dart';

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  String _searchQuery = '';
  TransactionType? _typeFilter;
  String? _categoryFilter;

  @override
  Widget build(BuildContext context) {
    return Consumer<AppProvider>(
      builder: (context, provider, _) {
        final overview = provider.walletOverview;
        final filtered = _applyFilters(provider.walletTransactions);
        return CustomScrollView(
          slivers: [
            SliverAppBar(
              floating: true,
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              title: Text('Transactions'),
              actions: [
                IconButton.filledTonal(
                  tooltip: 'Reconciliation',
                  icon: const Icon(Icons.swap_horiz_rounded),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReconciliationScreen())),
                ),
                IconButton.filledTonal(
                  tooltip: 'Filter by category',
                  icon: const Icon(Icons.filter_list_rounded),
                  onPressed: () => _showFilterSheet(context, provider),
                ),
              ],
            ),

            SliverToBoxAdapter(child: WalletSelector(provider: provider)),

            // Search Bar
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Search transactions...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => setState(() => _searchQuery = ''),
                          )
                        : null,
                  ),
                ),
              ),
            ),

            // Type Filter Chips
            SliverToBoxAdapter(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    _FilterChip(
                      label: 'All',
                      isSelected: _typeFilter == null,
                      onTap: () => setState(() => _typeFilter = null),
                    ),
                    const SizedBox(width: 8),
                    _FilterChip(
                      label: 'Expenses',
                      isSelected: _typeFilter == TransactionType.debit,
                      onTap: () => setState(() => _typeFilter = TransactionType.debit),
                      color: Theme.of(context).colorScheme.debit,
                    ),
                    const SizedBox(width: 8),
                    _FilterChip(
                      label: 'Income',
                      isSelected: _typeFilter == TransactionType.credit,
                      onTap: () => setState(() => _typeFilter = TransactionType.credit),
                      color: Theme.of(context).colorScheme.credit,
                    ),
                  ],
                ),
              ),
            ),

            const SliverToBoxAdapter(child: SizedBox(height: 8)),

            // Transaction List
            if (filtered.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.receipt_long_rounded,
                  title: 'No transactions found',
                  subtitle: _searchQuery.isNotEmpty
                      ? 'Try a different search term'
                      : 'Your MoMo transactions will show up here',
                ),
              )
            else
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final t = filtered[index];
                    final cat = provider.getCategoryById(t.categoryId);
                    final showDateHeader = index == 0 ||
                        !_isSameDay(filtered[index - 1].date, t.date);

                    return Column(
                      key: ValueKey(t.id),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (showDateHeader)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                            child: Text(
                              _formatDateHeader(t.date),
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                          ),
                        Dismissible(
                          key: Key(t.id),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 20),
                            color: AppColors.danger.withValues(alpha: 0.1),
                            child: const Icon(Icons.delete_rounded, color: AppColors.danger),
                          ),
                          confirmDismiss: (_) async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Delete transaction?'),
                                content: Text(t.linkedTransactionId != null ||
                                  provider.transactions.any((other) => other.linkedTransactionId == t.id)
                                    ? 'This removes the transaction. Any linked counterpart or adjustment is returned to ordinary income or expense; totals will be recalculated.'
                                    : 'This removes the local transaction and recalculates your totals.'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                  TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
                                ],
                              ),
                            );
                            if (confirm != true || !context.mounted ||
                                !await confirmSensitiveAction(context) || !context.mounted) return false;
                            try {
                              await provider.deleteTransaction(t.id);
                            } catch (_) {
                              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not delete the transaction.')));
                            }
                            // The provider removes the row; don't leave a dismissed widget in the tree.
                            return false;
                          },
                          child: TransactionTile(
                            title: t.merchant,
                            subtitle: '${DateFormat('hh:mm a').format(t.date)} • ${overview.label(overview.keyForTransaction(t))}${t.kind == TransactionKind.ordinary ? '' : ' • ${t.kindLabel}'}',
                            amount: t.amount,
                            isCredit: t.isCredit,
                            icon: cat?.iconData ?? Icons.circle,
                            iconColor: cat?.colorValue ?? AppColors.textTertiary,
                            onTap: () => _showTransactionDetails(context, t, provider),
                          ),
                        ),
                      ],
                    );
                  },
                  childCount: filtered.length,
                ),
              ),

            const SliverToBoxAdapter(child: SizedBox(height: 100)),
          ],
        );
      },
    );
  }

  List<Transaction> _applyFilters(List<Transaction> transactions) {
    return transactions.where((t) {
      if (_typeFilter == TransactionType.debit && t.expenseImpact == 0) return false;
      if (_typeFilter == TransactionType.credit && t.incomeImpact == 0) return false;
      if (_categoryFilter != null && t.reportCategoryId != _categoryFilter &&
          !(_categoryFilter == Transaction.feeCategoryId && t.feeImpact != 0)) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        return t.merchant.toLowerCase().contains(q) ||
            (t.notes?.toLowerCase().contains(q) ?? false);
      }
      return true;
    }).toList();
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _formatDateHeader(DateTime date) {
    final now = DateTime.now();
    if (_isSameDay(date, now)) return 'Today';
    if (_isSameDay(date, now.subtract(const Duration(days: 1)))) return 'Yesterday';
    return DateFormat('EEEE, dd MMM yyyy').format(date);
  }

  void _showFilterSheet(BuildContext context, AppProvider provider) {
    showBossSheet(
      context: context,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Filter by Category', style: Theme.of(ctx).textTheme.headlineSmall),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8, runSpacing: 8,
                children: [
                  GestureDetector(
                    onTap: () {
                      setState(() => _categoryFilter = null);
                      Navigator.pop(ctx);
                    },
                    child: Chip(
                      label: const Text('All'),
                      backgroundColor: _categoryFilter == null
                          ? Theme.of(context).colorScheme.primaryContainer : null,
                    ),
                  ),
                  ...provider.categories.map((c) => GestureDetector(
                    onTap: () {
                      setState(() => _categoryFilter = c.id);
                      Navigator.pop(ctx);
                    },
                    child: Chip(
                      avatar: Icon(c.iconData, size: 16, color: c.colorValue),
                      label: Text(c.name),
                      backgroundColor: _categoryFilter == c.id
                          ? c.colorValue.withValues(alpha: 0.15) : null,
                    ),
                  )),
                ],
              ),
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }

  Future<void> _changeAccount(BuildContext context, AppProvider provider, Transaction t) async {
    final overview = provider.walletOverview;
    final choices = {WalletKey.unassigned, ...overview.assignableKeys}.toList();
    final selected = await showDialog<WalletKey>(context: context, builder: (ctx) => SimpleDialog(
      title: const Text('Choose account'),
      children: [
        for (final key in choices) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, key),
          child: Text(overview.label(key))),
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
      ],
    ));
    if (selected == null || !context.mounted || !await confirmSensitiveAction(context) || !context.mounted) return;
    try {
      await provider.assignManualWallet(t, selected);
    } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not change account. Unlink any reconciliation first.')));
    }
  }

  void _showTransactionDetails(BuildContext context, Transaction t, AppProvider provider) {
    final cat = provider.getCategoryById(t.categoryId);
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
              Text(t.merchant, style: Theme.of(ctx).textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(
                '${t.isCredit ? '+' : '-'} GH₵${t.amount.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 28, fontWeight: FontWeight.w700,
                  color: t.isCredit ? Theme.of(context).colorScheme.credit : Theme.of(context).colorScheme.debit,
                ),
              ),
              const SizedBox(height: 16),
              _DetailRow('Date', DateFormat('dd MMM yyyy, hh:mm a').format(t.date)),
              _DetailRow('Category', cat?.name ?? 'Unknown'),
              _DetailRow('Type', t.kindLabel),
              if (t.feeAmount > 0) _DetailRow('Fee', 'GH₵${t.feeAmount.toStringAsFixed(2)}'),
              if (t.balance != null)
                _DetailRow('Balance After', 'GH₵${t.balance!.toStringAsFixed(2)}'),
              _DetailRow('Wallet', provider.walletOverview.label(provider.walletOverview.keyForTransaction(t))),
              if (t.isManual)
                _DetailRow('Source', 'Manual Entry'),
              const SizedBox(height: 16),
              SizedBox(width: double.infinity, child: OutlinedButton.icon(
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Reconcile transaction'),
                onPressed: () async {
                  Navigator.pop(ctx);
                  if (context.mounted) await showTransactionReconciliation(context, provider, t);
                },
              )),
              if (t.isManual)
                SizedBox(width: double.infinity, child: TextButton.icon(
                  icon: const Icon(Icons.account_balance_wallet_outlined),
                  label: const Text('Change account'),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    if (context.mounted) await _changeAccount(context, provider, t);
                  },
                )),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final Color? color;

  const _FilterChip({
    required this.label, required this.isSelected,
    required this.onTap, this.color,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tint = color ?? colors.primary;
    return ChoiceChip(
      selected: isSelected,
      onSelected: (_) => onTap(),
      label: Text(label),
      labelStyle: TextStyle(color: isSelected ? tint : colors.onSurfaceVariant),
      checkmarkColor: tint,
      selectedColor: tint.withValues(alpha: .13),
      backgroundColor: colors.surfaceContainer,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(isSelected ? 24 : 12)),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  const _DetailRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(width: 12),
          Flexible(child: Text(value, textAlign: TextAlign.end, style: Theme.of(context).textTheme.titleMedium)),
        ],
      ),
    );
  }
}
