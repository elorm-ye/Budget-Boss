import 'package:flutter/material.dart';
import '../../services/sms_source_service.dart';

/// Returns true only after a choice has been explicitly saved.
Future<bool> chooseSmsSource(BuildContext context) async {
  final initial = await SmsSourceService.instance.readSelection();
  if (!context.mounted) return false;
  return await showDialog<bool>(
        context: context,
        builder: (_) => _SmsSourceDialog(initial: initial),
      ) ??
      false;
}

class _SmsSourceDialog extends StatefulWidget {
  const _SmsSourceDialog({required this.initial});
  final SmsSourceSelection initial;

  @override
  State<_SmsSourceDialog> createState() => _SmsSourceDialogState();
}

class _SmsSourceDialogState extends State<_SmsSourceDialog> {
  late SmsSourceSelection _choice = widget.initial;
  List<SmsSimOption> _sims = [];
  bool _loading = false;
  bool _saving = false;
  bool _loaded = false;
  String? _message;

  Future<void> _findSims() async {
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final service = SmsSourceService.instance;
      if (!await service.requestSimPermission()) {
        if (mounted)
          setState(() {
            _message =
                'Phone permission is needed only to identify your SIM slots. You can keep the existing selection or choose All SIMs.';
          });
        return;
      }
      final sims = await service.activeSubscriptions();
      if (!mounted) return;
      setState(() {
        _sims = sims;
        _loaded = true;
        if (sims.isEmpty)
          _message =
              'No active SIMs were reported by Android. Check your SIM settings and try again.';
        if (_choice.subscriptionId != null) {
          final match = sims
              .where((s) => s.id == _choice.subscriptionId)
              .firstOrNull;
          if (match != null) {
            _choice = SmsSourceSelection.forSim(match);
          } else {
            _message =
                'Your saved SIM is no longer active. Select an active SIM or All SIMs. Until then the saved selection stays restricted.';
          }
        }
      });
    } catch (_) {
      if (mounted)
        setState(
          () => _message =
              'Could not identify SIMs. Check phone permission and try again.',
        );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (!_choice.canSave || _saving) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await SmsSourceService.instance.saveSelection(_choice);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _message = 'Could not save the selection. Please retry.';
        });
    }
  }

  Widget _option(String title, String subtitle, SmsSourceSelection choice) {
    final selected = choice.isAll
        ? _choice.isAll
        : !_choice.isAll && _choice.subscriptionId == choice.subscriptionId;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        color: selected ? Theme.of(context).colorScheme.primary : null,
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      selected: selected,
      onTap: _saving ? null : () => setState(() => _choice = choice),
    );
  }

  @override
  Widget build(BuildContext context) {
    final savedKnown =
        _choice.subscriptionId != null &&
        !_sims.any((s) => s.id == _choice.subscriptionId);
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: const Text('SMS source'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Choose which SIM Budget Boss can import and track. Existing transactions will not be removed.',
              ),
              const SizedBox(height: 12),
              _option(
                'All SIMs',
                'Import recognised MoMo messages from any SIM',
                const SmsSourceSelection.all(),
              ),
              if (savedKnown)
                _option(
                  _choice.label,
                  _loaded
                      ? 'Saved SIM (not currently active)'
                      : 'Saved SIM selection',
                  _choice,
                ),
              for (final sim in _sims)
                _option(
                  sim.label,
                  'Only import and track messages for this SIM',
                  SmsSourceSelection.forSim(sim),
                ),
              if (_loading)
                const LinearProgressIndicator()
              else
                OutlinedButton.icon(
                  onPressed: _saving ? null : _findSims,
                  icon: const Icon(Icons.sim_card_outlined),
                  label: Text(
                    _loaded ? 'Refresh SIMs' : 'Choose individual SIM',
                  ),
                ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _message!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 6),
              const Text('Phone permission is only used to identify SIM slots. Phone numbers and contacts are not read.', style: TextStyle(fontSize: 12)),
              const SizedBox(height: 6),
              const Text(
                'Messages with no identifiable SIM are skipped when a specific SIM is selected.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _choice.canSave && !_loading && !_saving ? _save : null,
          child: Text(_saving ? 'Saving…' : 'Save source'),
        ),
      ],
    );
  }
}
