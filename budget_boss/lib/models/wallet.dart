import 'analytics_summary.dart';
import 'transaction.dart';
import '../services/sms_source_service.dart';

/// A viewing/assignment key is not an SMS-source selection. Carrier and
/// Android subscription identity are both preserved (even on same-network SIMs).
class WalletKey {
  final MomoProvider provider;
  final int? subscriptionId;

  const WalletKey(this.provider, this.subscriptionId);
  static const unassigned = WalletKey(MomoProvider.unknown, null);

  String get id => '${provider.name}:${subscriptionId ?? 'unknown'}';
  bool get isIdentified =>
      provider != MomoProvider.unknown && subscriptionId != null;

  static WalletKey? fromId(String? id) {
    if (id == null) return null;
    final parts = id.split(':');
    if (parts.length != 2) return null;
    final provider = MomoProvider.values
        .where((p) => p.name == parts.first)
        .firstOrNull;
    if (provider == null) return null;
    final sub = parts.last == 'unknown'
        ? null
        : normalizeSmsSubscriptionId(parts.last);
    if (parts.last != 'unknown' && sub == null) return null;
    if (provider == MomoProvider.unknown && sub != null) return null;
    return WalletKey(provider, sub);
  }

  factory WalletKey.forTransaction(Transaction t) {
    if (t.isManual) return fromId(t.assignedWalletId) ?? unassigned;
    return t.provider == MomoProvider.unknown
        ? unassigned
        : WalletKey(
            t.provider,
            normalizeSmsSubscriptionId(t.smsSubscriptionId),
          );
  }

  String get providerLabel => switch (provider) {
    MomoProvider.mtn => 'MTN MoMo',
    MomoProvider.vodafone => 'Telecel Cash',
    MomoProvider.airtelTigo => 'AT Money',
    MomoProvider.unknown => 'Unassigned / cash',
  };

  String label(Iterable<SmsSimOption> sims) {
    if (provider == MomoProvider.unknown) return providerLabel;
    if (subscriptionId == null) return '$providerLabel • SIM unknown';
    final sim = sims.where((s) => s.id == subscriptionId).firstOrNull;
    final simLabel = sim != null && sim.slotIndex >= 0
        ? 'SIM ${sim.slotIndex + 1}'
        : 'SIM profile $subscriptionId';
    return '$providerLabel • $simLabel';
  }

  @override
  bool operator ==(Object other) =>
      other is WalletKey &&
      other.provider == provider &&
      other.subscriptionId == subscriptionId;
  @override
  int get hashCode => Object.hash(provider, subscriptionId);
}

/// Balance-only carrier receipt, never included in income, spending or budgets.
class WalletBalanceSnapshot {
  final WalletKey wallet;
  final double balance;
  final DateTime date;
  const WalletBalanceSnapshot(this.wallet, this.balance, this.date);
}

/// Current wallet balances are latest receipt snapshots, not net cash flow.
/// Unknown-SIM receipts may overlap a known wallet and are never added to the
/// combined balance. Manual records never fabricate a carrier balance.
class WalletOverview {
  final List<Transaction> transactions;
  final List<SmsSimOption> sims;
  final Map<WalletKey, List<Transaction>> _groups;
  final Map<WalletKey, WalletBalanceSnapshot> _balanceOnly = {};

  WalletOverview(
    Iterable<Transaction> records, {
    Iterable<SmsSimOption> activeSims = const [],
    Iterable<WalletBalanceSnapshot> balanceSnapshots = const [],
  }) : transactions = List.of(records),
       sims = List.of(activeSims),
       _groups = {} {
    for (final t in transactions) {
      _groups.putIfAbsent(WalletKey.forTransaction(t), () => []).add(t);
    }
    for (final snapshot in balanceSnapshots) {
      if (snapshot.wallet.provider == MomoProvider.unknown || !snapshot.balance.isFinite || snapshot.balance < 0) continue;
      _groups.putIfAbsent(snapshot.wallet, () => []);
      final previous = _balanceOnly[snapshot.wallet];
      if (previous == null || snapshot.date.isAfter(previous.date)) {
        _balanceOnly[snapshot.wallet] = snapshot;
      }
    }
    // Active SIM labels may create empty wallet views; never use carrier name
    // to assign unknown-SIM transactions or to change existing provenance.
    for (final sim in sims) {
      if (normalizeSmsSubscriptionId(sim.id) == null) continue;
      final carrier = sim.carrier.toLowerCase().replaceAll(
        RegExp(r'[^a-z0-9]'),
        '',
      );
      final provider = carrier.startsWith('mtn')
          ? MomoProvider.mtn
          : carrier.startsWith('telecel') || carrier.startsWith('vodafone')
          ? MomoProvider.vodafone
          : carrier == 'at' ||
                carrier.startsWith('atghana') ||
                carrier.startsWith('atmoney') ||
                carrier.startsWith('airteltigo')
          ? MomoProvider.airtelTigo
          : null;
      if (provider != null)
        _groups.putIfAbsent(WalletKey(provider, sim.id), () => []);
    }
  }

  List<WalletKey> get keys => _groups.keys.toList()
    ..sort((a, b) {
      final byProvider = a.provider.index.compareTo(b.provider.index);
      if (byProvider != 0) return byProvider;
      if (a.subscriptionId == null) return b.subscriptionId == null ? 0 : 1;
      if (b.subscriptionId == null) return -1;
      return a.subscriptionId!.compareTo(b.subscriptionId!);
    });

  List<Transaction> recordsFor(WalletKey? key) =>
      key == null ? transactions : List.of(_groups[key] ?? const []);

  Transaction? latestReceipt(WalletKey key) {
    Transaction? latest;
    for (final t in _groups[key] ?? const <Transaction>[]) {
      if (t.isManual || t.balance == null || !t.balance!.isFinite) continue;
      if (latest == null ||
          t.date.isAfter(latest.date) ||
          (t.date.isAtSameMomentAs(latest.date) &&
              t.id.compareTo(latest.id) > 0)) {
        latest = t;
      }
    }
    return latest;
  }

  WalletBalanceSnapshot? latestReportedBalance(WalletKey key) {
    final receipt = latestReceipt(key);
    final snapshot = _balanceOnly[key];
    if (snapshot != null && (receipt == null || snapshot.date.isAfter(receipt.date))) return snapshot;
    if (receipt == null || receipt.balance == null) return null;
    return WalletBalanceSnapshot(key, receipt.balance!, receipt.date);
  }

  List<WalletKey> get identified =>
      keys.where((key) => key.isIdentified).toList();
  int get reportedCount =>
      identified.where((key) => latestReportedBalance(key) != null).length;
  double? get combinedReportedBalance {
    final balances = identified
        .map(latestReportedBalance)
        .whereType<WalletBalanceSnapshot>()
        .map((t) => t.balance);
    if (balances.isEmpty) return null;
    // Round to cedis/cents rather than displaying floating point artifacts.
    return (balances.fold<double>(0, (a, b) => a + b) * 100).round() / 100;
  }

  AnalyticsSummary monthly(WalletKey? key, {DateTime? now}) =>
      AnalyticsSummary.fromTransactions(
        recordsFor(key),
        AnalyticsPeriod.thisMonth,
        now: now,
      );
}
