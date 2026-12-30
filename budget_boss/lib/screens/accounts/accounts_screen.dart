import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/custom_account.dart';
import '../../models/wallet.dart';
import '../../providers/app_provider.dart';
import '../security/lock_screen.dart';

class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key});

  Future<void> _edit(BuildContext context, AppProvider provider, [CustomAccount? account]) async {
    final result = await showDialog<(String, CustomAccountType, int)>(
      context: context, builder: (_) => _AccountEditor(account: account),
    );
    if (result == null || !context.mounted) return;
    if (account != null && (!await confirmSensitiveAction(context) || !context.mounted)) return;
    try {
      await provider.saveCustomAccount(existing: account, name: result.$1,
        type: result.$2, openingPesewas: result.$3);
    } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save this account. Try again.')));
    }
  }

  Future<void> _archive(BuildContext context, AppProvider provider, CustomAccount account) async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(account.archived ? 'Restore account?' : 'Archive account?'),
      content: Text(account.archived ? 'Allow new records in this account again.'
        : 'Existing transactions and balances stay available. Archived accounts are excluded from the active account total and new assignments.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true),
          child: Text(account.archived ? 'Restore' : 'Archive')),
      ],
    ));
    if (ok != true || !context.mounted || !await confirmSensitiveAction(context) || !context.mounted) return;
    try {
      await provider.archiveCustomAccount(account, !account.archived);
    } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update this account. Try again.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final overview = provider.walletOverview;
    return Scaffold(
      appBar: AppBar(title: const Text('Accounts')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, provider),
        icon: const Icon(Icons.add_rounded), label: const Text('Add account'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
        children: [
          Card(child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Managed account total', style: Theme.of(context).textTheme.titleMedium),
              Text('GH₵${overview.customAccountTotal.toStringAsFixed(2)}',
                style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 8),
              const Text('Local ledger balances, including liabilities. These are separate from your MoMo SMS snapshots.'),
            ]),
          )),
          const SizedBox(height: 12),
          if (provider.customAccounts.isEmpty)
            const Padding(padding: EdgeInsets.all(16),
              child: Text('Add a cash, bank, debt or business account. Assign manual transactions to track its balance.')),
          for (final account in provider.customAccounts)
            Card(child: ListTile(
              leading: Icon(switch (account.type) {
                CustomAccountType.cash => Icons.payments_outlined,
                CustomAccountType.bank => Icons.account_balance_outlined,
                CustomAccountType.debt => Icons.credit_card_outlined,
                CustomAccountType.business => Icons.business_center_outlined,
                CustomAccountType.other => Icons.account_balance_wallet_outlined,
              }),
              title: Text(account.name),
              subtitle: Text('${account.type.label}${account.archived ? ' • archived' : ''}\nGH₵${(overview.accountBalance(WalletKey.custom(account.id)) ?? 0).toStringAsFixed(2)}'),
              isThreeLine: true,
              onTap: () => _edit(context, provider, account),
              trailing: PopupMenuButton<String>(
                tooltip: 'Account options',
                onSelected: (action) => action == 'edit' ? _edit(context, provider, account) : _archive(context, provider, account),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(value: 'archive', child: Text(account.archived ? 'Restore' : 'Archive')),
                ],
              ),
            )),
        ],
      ),
    );
  }
}

class _AccountEditor extends StatefulWidget {
  final CustomAccount? account;
  const _AccountEditor({this.account});
  @override
  State<_AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<_AccountEditor> {
  late final _name = TextEditingController(text: widget.account?.name);
  late final _balance = TextEditingController(text: widget.account?.openingBalance.toStringAsFixed(2) ?? '0.00');
  late CustomAccountType _type = widget.account?.type ?? CustomAccountType.cash;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _balance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.account == null ? 'Add account' : 'Edit account'),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          controller: _name, maxLength: 80,
          decoration: const InputDecoration(labelText: 'Account name'),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<CustomAccountType>(
          initialValue: _type, isExpanded: true,
          decoration: const InputDecoration(labelText: 'Account type'),
          items: [for (final type in CustomAccountType.values)
            DropdownMenuItem(value: type, child: Text(type.label))],
          onChanged: (value) => setState(() => _type = value ?? _type),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _balance,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          decoration: const InputDecoration(labelText: 'Opening balance (GH₵)'),
        ),
        const SizedBox(height: 8),
        const Text('Enter the balance before any assigned transactions. Use a negative balance for money you owe.'),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () {
          final balance = double.tryParse(_balance.text);
          if (_name.text.trim().isEmpty || balance == null || !balance.isFinite ||
              balance.abs() > 90000000000 || !RegExp(r'^[-+]?[0-9]+(?:\.[0-9]{1,2})?$').hasMatch(_balance.text.trim())) {
            setState(() => _error = 'Enter an account name and a valid balance (up to two decimals).');
            return;
          }
          Navigator.pop(context, (_name.text.trim(), _type, (balance * 100).round()));
        }, child: const Text('Save account')),
      ],
    );
  }
}
