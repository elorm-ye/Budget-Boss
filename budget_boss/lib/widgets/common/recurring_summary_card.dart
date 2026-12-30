import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/recurring.dart';
import '../../providers/app_provider.dart';
import '../../screens/recurring/recurring_screen.dart';
import '../../services/recurring_service.dart';

/// A lightweight reminder entry point for the dashboard. Schedule counts are
/// separate from actual income and expense totals and refresh on resume.
class RecurringSummaryCard extends StatefulWidget {
  const RecurringSummaryCard({super.key});

  @override
  State<RecurringSummaryCard> createState() => _RecurringSummaryCardState();
}

class _RecurringSummaryCardState extends State<RecurringSummaryCard>
    with WidgetsBindingObserver {
  final _service = RecurringService.instance;
  late Future<RecurringSummary> _schedule;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The schedule screen refreshes the provider after a change. Depend on
    // that notification as well as navigation to keep the dashboard current.
    context.watch<AppProvider>();
    _schedule = _service.summary();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      setState(() { _schedule = _service.summary(); });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _open() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const RecurringScreen()),
    );
    if (mounted) setState(() { _schedule = _service.summary(); });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: FutureBuilder<RecurringSummary>(
      future: _schedule,
      builder: (context, snapshot) {
        final schedule = snapshot.data;
        final subtitle = snapshot.hasError
            ? 'Open to retry loading your schedules'
            : schedule == null
                ? 'Checking upcoming reminders…'
                : schedule.activeCount == 0
                    ? 'Set up bills, subscriptions and regular income'
                    : '${schedule.dueCount} due • ${schedule.upcomingCount} upcoming in 30 days';
        return Card.filled(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
              child: const Icon(Icons.repeat_rounded),
            ),
            title: const Text('Recurring payments'),
            subtitle: Text(subtitle),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _open,
          ),
        );
      },
    ),
  );
}
