import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../models/recurring.dart';
import '../../models/transaction.dart';
import '../../models/wallet.dart';
import '../../providers/app_provider.dart';
import '../../services/recurring_service.dart';

final _money = NumberFormat.currency(symbol: 'GH₵ ', decimalDigits: 2);
final _date = DateFormat('EEE, d MMM yyyy');

class RecurringScreen extends StatefulWidget {
  const RecurringScreen({super.key, this.service});
  final RecurringService? service;

  @override
  State<RecurringScreen> createState() => _RecurringScreenState();
}

class _RecurringScreenState extends State<RecurringScreen>
    with WidgetsBindingObserver {
  RecurringService get _service => widget.service ?? RecurringService.instance;
  late Future<RecurringSchedule> _schedule;
  bool _busy = false;
  int _visibleDue = 30;
  int _visibleUpcoming = 30;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule = _service.schedule();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) _reload();
  }

  void _reload() => setState(() { _schedule = _service.schedule(); });

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _perform(Future<void> Function() action, String success) async {
    if (_busy) return;
    final provider = context.read<AppProvider>();
    setState(() => _busy = true);
    try {
      await action();
      try { await provider.refreshDashboard(); } catch (_) {}
      if (!mounted) return;
      _reload();
      _message(success);
    } catch (_) {
      _message('Could not update this schedule. Check the category/account and try again.');
      if (mounted) _reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
          ],
        ),
      ) ?? false;

  Future<void> _add([RecurringTemplate? old]) async {
    final provider = context.read<AppProvider>();
    if (provider.categories.isEmpty) {
      _message('Load or create a category first.');
      return;
    }
    final template = await showDialog<RecurringTemplate>(
      context: context,
      builder: (_) => _ScheduleDialog(provider: provider, existing: old),
    );
    if (template == null || !mounted) return;
    await _perform(
      () async {
        if (old == null) {
          await _service.addTemplate(template);
        } else {
          await _service.replaceTemplate(old.id, template);
        }
      },
      old == null ? 'Recurring schedule added.' : 'Future schedule replaced.',
    );
  }

  Future<void> _match(RecurringOccurrence occurrence) async {
    if (_busy) return;
    setState(() => _busy = true);
    List<Transaction> candidates;
    try {
      candidates = await _service.matchCandidates(occurrence);
    } catch (_) {
      _message('Could not search for recorded transactions.');
      if (mounted) setState(() => _busy = false);
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (candidates.isEmpty) {
      _message('No eligible recorded transaction within seven days of this due date.');
      return;
    }
    final choice = await showDialog<Transaction>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Match a transaction'),
        content: SizedBox(
          width: double.maxFinite,
          height: 300,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: candidates.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (ctx, i) {
              final transaction = candidates[i];
              final exact = (transaction.amount * 100).round() == occurrence.template.amountMinor;
              return ListTile(
                title: Text(transaction.merchant, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text('${_date.format(transaction.date)} • ${exact ? 'Expected amount' : 'Different amount'}'),
                trailing: Text(_money.format(transaction.amount)),
                onTap: () => Navigator.pop(ctx, transaction),
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    if (!await _confirm(
      'Confirm match',
      '${_money.format(choice.amount)} from ${choice.merchant} on ${_date.format(choice.date)} '
          'will satisfy this occurrence. The transaction itself will not be changed or counted twice.',
      'Match',
    ) || !mounted) return;
    await _perform(() async {
      await _service.match(occurrence, choice.id);
    }, 'Matched to the existing transaction.');
  }

  Future<void> _record(RecurringOccurrence occurrence) async {
    final result = await showDialog<(int, DateTime)>(
      context: context,
      builder: (_) => _RecordDialog(occurrence: occurrence),
    );
    if (result == null || !mounted) return;
    if (_busy) return;
    setState(() => _busy = true);
    final provider = context.read<AppProvider>();
    try {
      try {
        await _service.record(
          occurrence, actualAmountMinor: result.$1, actualDate: result.$2,
        );
      } on RecurringDuplicateWarning {
        if (!mounted) return;
        if (!await _confirm(
          'Possible duplicate',
          'A similar payment is already recorded. Cancel and use Match existing unless '
              'this is a different payment that really occurred.',
          'Record separate payment',
        )) return;
        await _service.record(
          occurrence, actualAmountMinor: result.$1, actualDate: result.$2,
          allowSeparateExisting: true,
        );
      }
      try { await provider.refreshDashboard(); } catch (_) {}
      if (mounted) {
        _reload();
        _message('Actual transaction recorded.');
      }
    } catch (_) {
      _message('Could not record the payment. Check the category/account and try again.');
      if (mounted) _reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _skip(RecurringOccurrence item) async {
    if (!await _confirm(
      'Skip this occurrence?',
      'No transaction will be created. Later dates in this schedule will still appear.',
      'Skip',
    ) || !mounted) return;
    await _perform(() async {
      await _service.skip(item);
    }, 'Occurrence skipped.');
  }

  void _handle(RecurringOccurrence item) {
    final manual = _service.canRecordManually(item.template);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.template.title, style: Theme.of(ctx).textTheme.titleLarge),
              Text('${_money.format(item.template.amount)} expected • ${_date.format(item.dueDate)}'),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.link_rounded),
                title: const Text('Match existing'),
                subtitle: const Text('Link a recorded payment or income; never post twice.'),
                onTap: () { Navigator.pop(ctx); _match(item); },
              ),
              ListTile(
                leading: const Icon(Icons.edit_note_rounded),
                title: const Text('Record actual payment'),
                enabled: manual,
                subtitle: Text(manual
                    ? 'Confirm what actually happened, including amount and date.'
                    : 'For MoMo, import the actual SMS and match it instead.'),
                onTap: !manual ? null : () { Navigator.pop(ctx); _record(item); },
              ),
              ListTile(
                leading: const Icon(Icons.skip_next_rounded),
                title: const Text('Skip this occurrence'),
                onTap: () { Navigator.pop(ctx); _skip(item); },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _archive(RecurringTemplate template) async {
    if (!await _confirm(
      'End this schedule?',
      'Outstanding and future reminders will stop. Your recorded transactions and '
          'past resolutions stay unchanged.',
      'End schedule',
    ) || !mounted) return;
    await _perform(() => _service.archiveTemplate(template.id), 'Schedule ended.');
  }

  Widget _section(String title, [String? subtitle]) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        if (subtitle != null) Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );

  Widget _occurrence(RecurringOccurrence item, AppProvider provider, {required bool due}) {
    final theme = Theme.of(context);
    final wallet = WalletKey.fromId(item.template.walletId);
    final category = provider.getCategoryById(item.template.categoryId);
    final walletName = wallet == null ? 'Unavailable account' : provider.walletOverview.label(wallet);
    return Card.filled(
      child: ListTile(
        leading: Icon(
          due ? Icons.event_busy_rounded : Icons.event_available_rounded,
          color: due ? theme.colorScheme.error : theme.colorScheme.primary,
        ),
        title: Text(item.template.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${_date.format(item.dueDate)} • ${item.template.isIncome ? 'Income' : 'Expense'}'
          '\n${category?.name ?? 'Unknown category'} • $walletName',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 108),
          child: Text(
            _money.format(item.template.amount),
            style: theme.textTheme.titleSmall,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
          ),
        ),
        onTap: _busy ? null : () => _handle(item),
      ),
    );
  }

  Widget _summary(RecurringSchedule schedule) {
    final remaining = [...schedule.due, ...schedule.upcoming];
    final expectedIncome = remaining
        .where((i) => i.template.isIncome)
        .fold<int>(0, (total, item) => total + item.template.amountMinor);
    final expectedExpenses = remaining
        .where((i) => !i.template.isIncome)
        .fold<int>(0, (total, item) => total + item.template.amountMinor);
    return Card.filled(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${schedule.due.length} due • ${schedule.upcoming.length} upcoming',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text('Expected income: ${_money.format(expectedIncome / 100)}'),
            Text('Expected expenses: ${_money.format(expectedExpenses / 100)}'),
            const SizedBox(height: 8),
            const Text('These are reminders, not paid transactions. Match or record only what happened.'),
          ],
        ),
      ),
    );
  }

  Widget _schedules(RecurringSchedule schedule) {
    final active = schedule.templates.where((t) => t.active).toList();
    if (active.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Text('No active schedules. Add your salary, rent, subscriptions or regular bills.'),
      );
    }
    return Column(
      children: [
        for (final template in active)
          Card(
            child: ListTile(
              leading: Icon(template.isIncome ? Icons.arrow_downward_rounded : Icons.repeat_rounded),
              title: Text(template.title),
              subtitle: Text('${template.frequency.label} • ${_money.format(template.amount)} expected'),
              trailing: PopupMenuButton<String>(
                tooltip: 'Manage schedule',
                enabled: !_busy,
                onSelected: (value) {
                  if (value == 'edit') {
                    _add(template);
                  } else if (value == 'end') {
                    _archive(template);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit future schedule')),
                  PopupMenuItem(value: 'end', child: Text('End schedule')),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _history(RecurringResolution resolution) {
    final status = switch (resolution.kind) {
      RecurringResolutionKind.recorded => !resolution.transactionExists
          ? 'Transaction removed' : !resolution.transactionValid
          ? 'Transaction changed — review in Activity' : 'Recorded',
      RecurringResolutionKind.matched => !resolution.transactionExists
          ? 'Transaction removed' : !resolution.transactionValid
          ? 'Transaction changed — reopen to match again' : 'Matched',
      RecurringResolutionKind.skipped => 'Skipped',
    };
    final reopen = resolution.occurrence.template.active &&
        (resolution.kind != RecurringResolutionKind.recorded || !resolution.transactionExists);
    return ListTile(
      title: Text(resolution.occurrence.template.title),
      subtitle: Text('$status • Due ${_date.format(resolution.occurrence.dueDate)}'),
      trailing: reopen ? TextButton(
        onPressed: _busy ? null : () async {
          if (!await _confirm(
            'Reopen occurrence?',
            'This date will return to the schedule. An existing transaction will not be deleted.',
            'Reopen',
          ) || !mounted) return;
          await _perform(() => _service.reopen(resolution), 'Occurrence reopened.');
        },
        child: const Text('Reopen'),
      ) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Recurring payments')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : () => _add(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add schedule'),
      ),
      body: SafeArea(
        child: FutureBuilder<RecurringSchedule>(
          future: _schedule,
          builder: (context, snapshot) {
            final schedule = snapshot.data;
            if (snapshot.hasError) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Could not load recurring payments.'),
                    TextButton(onPressed: _reload, child: const Text('Retry')),
                  ],
                ),
              );
            }
            if (schedule == null) return const Center(child: CircularProgressIndicator());
            return RefreshIndicator(
              onRefresh: () async { _reload(); try { await _schedule; } catch (_) {} },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
                children: [
                  if (_busy) const LinearProgressIndicator(),
                  _summary(schedule),
                  _section('Due & overdue'),
                  if (schedule.due.isEmpty)
                    const Padding(padding: EdgeInsets.all(12), child: Text('Nothing due.')),
                  for (final item in schedule.due.take(_visibleDue))
                    _occurrence(item, provider, due: true),
                  if (schedule.due.length > _visibleDue)
                    TextButton(
                      onPressed: () => setState(() => _visibleDue += 30),
                      child: const Text('Show more due dates'),
                    ),
                  _section('Upcoming (30 days)'),
                  if (schedule.upcoming.isEmpty)
                    const Padding(padding: EdgeInsets.all(12), child: Text('Nothing upcoming.')),
                  for (final item in schedule.upcoming.take(_visibleUpcoming))
                    _occurrence(item, provider, due: false),
                  if (schedule.upcoming.length > _visibleUpcoming)
                    TextButton(
                      onPressed: () => setState(() => _visibleUpcoming += 30),
                      child: const Text('Show more upcoming dates'),
                    ),
                  _section('Schedules'),
                  _schedules(schedule),
                  if (schedule.history.isNotEmpty) ...[
                    _section('Recently handled', 'Recent 20 scheduled dates'),
                    for (final resolution in schedule.history.take(20))
                      _history(resolution),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ScheduleDialog extends StatefulWidget {
  final AppProvider provider;
  final RecurringTemplate? existing;
  const _ScheduleDialog({required this.provider, this.existing});

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  late final TextEditingController _title;
  late final TextEditingController _amount;
  late RecurringFrequency _frequency;
  late DateTime _first;
  late TransactionType _type;
  String? _category;
  String? _wallet;
  String? _error;

  @override
  void initState() {
    super.initState();
    final old = widget.existing;
    final today = recurringDate(DateTime.now());
    _title = TextEditingController(text: old?.title ?? '');
    _amount = TextEditingController(text: old?.amount.toStringAsFixed(2) ?? '');
    _frequency = old?.frequency ?? RecurringFrequency.monthly;
    _type = old?.type ?? TransactionType.debit;
    _first = old == null ? today : old.dateAt(old.firstIndexOnOrAfter(today));
    _category = old != null && widget.provider.categories.any((c) => c.id == old.categoryId)
        ? old.categoryId : null;
    final wallets = widget.provider.walletOverview.assignableKeys.map((k) => k.id).toSet();
    _wallet = old == null || old.walletId == WalletKey.unassigned.id
        ? WalletKey.unassigned.id : wallets.contains(old.walletId) ? old.walletId : null;
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _submit() {
    final amount = parseRecurringAmount(_amount.text);
    if (_title.text.trim().isEmpty || amount == null || _category == null || _wallet == null) {
      setState(() => _error = 'Enter a name, positive amount (up to 2 decimal places), category and account.');
      return;
    }
    Navigator.pop(context, RecurringTemplate(
      id: const Uuid().v4(),
      title: _title.text.trim(),
      amountMinor: amount,
      type: _type,
      categoryId: _category!,
      walletId: _wallet!,
      frequency: _frequency,
      firstDueDate: _first,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final overview = widget.provider.walletOverview;
    final keys = {
      WalletKey.unassigned,
      ...overview.assignableKeys,
    };
    final now = DateTime.now();
    return AlertDialog(
      title: Text(widget.existing == null ? 'Add recurring schedule' : 'Replace future schedule'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.existing != null)
            const Text('The old schedule will end, including outstanding dates. Recorded transactions and past resolutions will stay.'),
          TextField(
            key: const Key('recurring-name'),
            controller: _title,
            maxLength: 100,
            decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. Rent or salary'),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('recurring-amount'),
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Expected amount', prefixText: 'GH₵ '),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<TransactionType>(
            initialValue: _type,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Type'),
            items: const [
              DropdownMenuItem(value: TransactionType.debit, child: Text('Expense')),
              DropdownMenuItem(value: TransactionType.credit, child: Text('Income')),
            ],
            onChanged: (value) { if (value != null) setState(() => _type = value); },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: const Key('recurring-category'),
            initialValue: _category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Category'),
            items: [
              for (final category in widget.provider.categories)
                DropdownMenuItem(value: category.id, child: Text(category.name, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (value) => setState(() => _category = value),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: const Key('recurring-wallet'),
            initialValue: _wallet,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Account / wallet'),
            items: [
              for (final key in keys)
                DropdownMenuItem(
                  value: key.id,
                  child: Text(overview.label(key), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) => setState(() => _wallet = value),
          ),
          if (WalletKey.fromId(_wallet)?.provider != null &&
              WalletKey.fromId(_wallet)?.provider != MomoProvider.unknown)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('MoMo schedules match actual recorded transactions; no SMS payment is fabricated.'),
            ),
          const SizedBox(height: 12),
          DropdownButtonFormField<RecurringFrequency>(
            initialValue: _frequency,
            decoration: const InputDecoration(labelText: 'Repeat'),
            items: [
              for (final frequency in RecurringFrequency.values)
                DropdownMenuItem(value: frequency, child: Text(frequency.label)),
            ],
            onChanged: (value) { if (value != null) setState(() => _frequency = value); },
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_today_rounded),
            label: Text('First due: ${_date.format(_first)}'),
            onPressed: () async {
              final minimum = DateTime(now.year - 10, 1, 1);
              final maximum = DateTime(now.year + 10, 12, 31);
              final initial = _first.isBefore(minimum) ? minimum : _first.isAfter(maximum) ? maximum : _first;
              final picked = await showDatePicker(
                context: context,
                initialDate: initial,
                firstDate: minimum,
                lastDate: maximum,
              );
              if (picked != null && mounted) setState(() => _first = picked);
            },
          ),
          const SizedBox(height: 8),
          const Text('Reminders repeat automatically. Nothing counts as income or spending until you confirm or match it.'),
          if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.existing == null ? 'Save schedule' : 'Replace schedule'),
        ),
      ],
    );
  }
}

class _RecordDialog extends StatefulWidget {
  final RecurringOccurrence occurrence;
  const _RecordDialog({required this.occurrence});

  @override
  State<_RecordDialog> createState() => _RecordDialogState();
}

class _RecordDialogState extends State<_RecordDialog> {
  late final _amount = TextEditingController(
    text: widget.occurrence.template.amount.toStringAsFixed(2),
  );
  DateTime _paidDate = recurringDate(DateTime.now());
  bool _confirmed = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Record actual transaction'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.occurrence.template.title),
        const SizedBox(height: 8),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Actual amount', prefixText: 'GH₵ '),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.calendar_today_rounded),
          label: Text('Actual date: ${_date.format(_paidDate)}'),
          onPressed: () async {
            final today = recurringDate(DateTime.now());
            final selected = await showDatePicker(
              context: context,
              initialDate: _paidDate,
              firstDate: DateTime(today.year - 10, 1, 1),
              lastDate: today,
            );
            if (selected != null && mounted) setState(() => _paidDate = selected);
          },
        ),
        CheckboxListTile(
          value: _confirmed,
          title: Text(widget.occurrence.template.isIncome
              ? 'I actually received this income'
              : 'I actually made this payment'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          onChanged: (value) => setState(() => _confirmed = value ?? false),
        ),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(
        onPressed: !_confirmed ? null : () {
          final amount = parseRecurringAmount(_amount.text);
          if (amount == null) {
            setState(() => _error = 'Enter a positive amount with up to 2 decimal places.');
            return;
          }
          Navigator.pop(context, (amount, _paidDate));
        },
        child: const Text('Record transaction'),
      ),
    ],
  );
}
