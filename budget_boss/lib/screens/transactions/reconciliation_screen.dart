import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/transaction.dart';
import '../../models/wallet.dart';
import '../../models/reconciliation.dart';
import '../../providers/app_provider.dart';
import '../security/lock_screen.dart';

String _movement(Transaction t) => '${t.isCredit ? '+' : '−'}GH₵${t.amount.toStringAsFixed(2)}';

Future<bool> _confirm(BuildContext context, String title, String description, String button) async {
  final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
    title: Text(title), content: Text(description),
    actions: [
      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(button)),
    ],
  ));
  return yes == true && context.mounted && await confirmSensitiveAction(context);
}

Future<void> _safe(BuildContext context, Future<void> Function() apply) async {
  try {
    await apply();
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Records updated.')));
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not update these records. Check account, amount and existing links.')));
  }
}

String _walletLabel(WalletOverview overview, Transaction t) {
  final key = WalletKey.forTransaction(t);
  return key.isCustom ? overview.label(key) : key.label(overview.sims);
}

Future<void> _link(BuildContext context, AppProvider provider, Transaction first, Transaction second) async {
  final overview = provider.walletOverview;
  final debit = first.isDebit ? first : second;
  final credit = first.isCredit ? first : second;
  if (!await _confirm(context, 'Confirm own-account transfer',
      '${_walletLabel(overview, debit)} → ${_walletLabel(overview, credit)} • GH₵${debit.amount.toStringAsFixed(2)}. '
      'Only confirm if both records belong to your accounts. This excludes the principal from income and expenses; recorded fees remain expenses.',
      'Link transfer') || !context.mounted) return;
  await _safe(context, () => provider.linkTransfer(first.id, second.id));
}

class ReconciliationScreen extends StatelessWidget {
  const ReconciliationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final overview = provider.walletOverview;
    final suggestions = provider.transferSuggestions;
    final reconciled = provider.transactions.where((t) => t.kind != TransactionKind.ordinary || t.linkedTransactionId != null).toList();
    final manualAccounts = overview.assignableKeys.where((key) => key.isCustom).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Reconciliation')),
      floatingActionButton: manualAccounts.length < 2 ? null : FloatingActionButton.extended(
        icon: const Icon(Icons.swap_horiz_rounded),
        label: const Text('New transfer'),
        onPressed: () async {
          final result = await showDialog<(WalletKey, WalletKey, double, double)>(
            context: context, builder: (_) => _TransferEditor(overview: overview, choices: manualAccounts));
          if (result == null || !context.mounted) return;
          await _safe(context, () => provider.createTransfer(result.$1, result.$2, result.$3, result.$4, DateTime.now()));
        },
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        children: [
          const Text('Review matching payments across owned accounts. Nothing is linked automatically. Confirm only real transfers; separate fees and refund/reversal adjustments from spending.'),
          Padding(padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text('Suggested transfers', style: Theme.of(context).textTheme.titleLarge)),
          if (suggestions.isEmpty) const Card(child: Padding(
            padding: EdgeInsets.all(16), child: Text('No unambiguous matching receipts. Open a transaction to reconcile it manually.'))),
          for (final pair in suggestions)
            Card(child: ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: Text('GH₵${pair.debit.amount.toStringAsFixed(2)}'),
              subtitle: Text('${_walletLabel(overview, pair.debit)} → ${_walletLabel(overview, pair.credit)}\n${DateFormat('dd MMM, HH:mm').format(pair.debit.date)}'),
              isThreeLine: true,
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _link(context, provider, pair.debit, pair.credit),
            )),
          if (manualAccounts.length < 2) const Padding(padding: EdgeInsets.all(12),
            child: Text('Add two managed accounts to record transfers between them in one operation. For MoMo, review imported receipt pairs or add the missing manual leg.')),
          Padding(padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text('Classified records', style: Theme.of(context).textTheme.titleLarge)),
          if (reconciled.isEmpty) const Text('No classified records yet.'),
          for (final record in reconciled)
            ListTile(
              title: Text('${record.kindLabel} • ${record.merchant}'),
              subtitle: Text('${_walletLabel(overview, record)} • ${_movement(record)}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showTransactionReconciliation(context, provider, record),
            ),
        ],
      ),
    );
  }
}

Future<Transaction?> _chooseRecord(BuildContext context, WalletOverview overview, String title, List<Transaction> options) {
  options.sort((a,b) => b.date.compareTo(a.date));
  return showDialog<Transaction>(context: context, builder: (ctx) => AlertDialog(
    title: Text(title),
    content: SizedBox(
      width: double.maxFinite,
      height: 320,
      child: options.isEmpty ? const Center(child: Text('No matching records.'))
        : ListView.builder(itemCount: options.length, itemBuilder: (_, i) {
          final t = options[i];
          return ListTile(
            title: Text('${_movement(t)} • ${t.merchant}'),
            subtitle: Text('${_walletLabel(overview, t)} • ${DateFormat('dd MMM yyyy, HH:mm').format(t.date)}'),
            onTap: () => Navigator.pop(ctx, t),
          );
        }),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel'))],
  ));
}

Future<void> showTransactionReconciliation(BuildContext context, AppProvider provider, Transaction t) async {
  final linked = t.linkedTransactionId != null ||
    provider.transactions.any((other) => other.linkedTransactionId == t.id);
  final action = await showDialog<String>(context: context, builder: (ctx) => SimpleDialog(
    title: const Text('Reconcile transaction'),
    children: [
      if (linked || t.kind != TransactionKind.ordinary)
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'clear'), child: const Text('Return to ordinary / unlink')),
      if (!linked && t.kind == TransactionKind.ordinary) ...[
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'transfer'), child: const Text('Link own-account transfer')),
        if (t.isCredit)
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'refund'), child: const Text('Link refund to original expense')),
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'reversal'), child: const Text('Link reversal to original transaction')),
        if (t.isDebit && t.feeAmount == 0)
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'fee'), child: const Text('Mark as fee')),
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'pending'), child: const Text('Mark pending / unconfirmed')),
      ],
      SimpleDialogOption(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
    ],
  ));
  if (action == null || !context.mounted) return;
  final overview = provider.walletOverview;
  if (action == 'clear') {
    if (await _confirm(context, 'Clear classification?',
      'This returns the record and any reconciliation links pointing to it to ordinary income or expenses. Receipt data and fees are preserved.',
      'Clear') && context.mounted) await _safe(context, () => provider.clearReconciliation(t.id));
    return;
  }
  if (action == 'transfer') {
    final referenced = provider.transactions.map((entry) => entry.linkedTransactionId).whereType<String>().toSet();
    final matches = provider.transactions.where((other) =>
        !referenced.contains(other.id) &&
        (t.isDebit ? TransferCandidate.eligible(t,other) : TransferCandidate.eligible(other,t))).toList();
    final other = await _chooseRecord(context, overview, 'Choose the other transfer leg', matches);
    if (other != null && context.mounted) await _link(context, provider, t, other);
    return;
  }
  if (action == 'refund' || action == 'reversal') {
    final originals = provider.transactions.where((original) =>
      (original.kind == TransactionKind.ordinary || original.kind == TransactionKind.fee) &&
      original.linkedTransactionId == null && original.id != t.id && original.type != t.type &&
      !original.date.isAfter(t.date) && original.amount >= t.amount &&
      WalletKey.forTransaction(original) == WalletKey.forTransaction(t)).toList();
    final original = await _chooseRecord(context, overview, 'Choose the original transaction', originals);
    if (original == null || !context.mounted) return;
    if (!await _confirm(context, action == 'refund' ? 'Confirm refund' : 'Confirm reversal',
        '${_movement(t)} adjusts the original ${_movement(original)}. Totals are corrected without deleting either record.',
        'Confirm') || !context.mounted) return;
    await _safe(context, () => provider.classifyTransaction(t.id,
      action == 'refund' ? TransactionKind.refund : TransactionKind.reversal, originalId: original.id));
    return;
  }
  if (!await _confirm(context, action == 'fee' ? 'Mark as fee?' : 'Mark as pending?',
      action == 'fee' ? 'This payment becomes an expense under Fees.' : 'Pending entries do not affect balances, income, expenses or budgets until marked ordinary again.',
      'Confirm') || !context.mounted) return;
  await _safe(context, () => provider.classifyTransaction(t.id,
    action == 'fee' ? TransactionKind.fee : TransactionKind.pending));
}

class _TransferEditor extends StatefulWidget {
  final WalletOverview overview;
  final List<WalletKey> choices;
  const _TransferEditor({required this.overview, required this.choices});
  @override
  State<_TransferEditor> createState() => _TransferEditorState();
}

class _TransferEditorState extends State<_TransferEditor> {
  WalletKey? _from, _to;
  final _amount = TextEditingController();
  final _fee = TextEditingController(text: '0.00');
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _fee.dispose();
    super.dispose();
  }

  DropdownButtonFormField<WalletKey> _wallet(String label, WalletKey? selected, ValueChanged<WalletKey?> change) =>
    DropdownButtonFormField<WalletKey>(
      initialValue: selected, isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [for (final key in widget.choices) DropdownMenuItem(value: key,
        child: Text(widget.overview.label(key), overflow: TextOverflow.ellipsis))],
      onChanged: change,
    );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New transfer'),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Record a movement between two managed accounts. The principal does not count as income or spending.'),
        const SizedBox(height: 8),
        _wallet('From account', _from, (v) => setState(() => _from = v)),
        const SizedBox(height: 12),
        _wallet('To account', _to, (v) => setState(() => _to = v)),
        const SizedBox(height: 12),
        TextField(controller: _amount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Amount (GH₵)')),
        const SizedBox(height: 12),
        TextField(controller: _fee, keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Fee (GH₵)')),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () {
          final amount = double.tryParse(_amount.text), fee = double.tryParse(_fee.text);
          final money = RegExp(r'^[0-9]+(?:\.[0-9]{1,2})?$');
          if (_from == null || _to == null || _from == _to || amount == null || fee == null ||
              !amount.isFinite || !fee.isFinite || amount <= 0 || fee < 0 ||
              !money.hasMatch(_amount.text.trim()) || !money.hasMatch(_fee.text.trim())) {
            setState(() => _error = 'Choose two different accounts and enter valid amounts.');
            return;
          }
          Navigator.pop(context, (_from!, _to!, amount, fee));
        }, child: const Text('Record transfer')),
      ],
    );
  }
}
