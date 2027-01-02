import 'analytics_summary.dart';
import 'custom_account.dart';
import 'transaction.dart';
import '../services/sms_source_service.dart';

/// Raw subscription IDs are preserved on transactions. A carrier view is a
/// presentation/assignment key, not a physical SIM or an SMS-source setting.
class WalletKey {
  final MomoProvider provider;
  final int? subscriptionId;
  final bool carrierView;
  final String? customAccountId;

  const WalletKey(this.provider, this.subscriptionId) : carrierView = false, customAccountId = null;
  const WalletKey.carrier(this.provider) : subscriptionId = null, carrierView = true, customAccountId = null;
  const WalletKey.custom(String accountId) : customAccountId = accountId, provider = MomoProvider.unknown, subscriptionId = null, carrierView = false;
  static const unassigned = WalletKey(MomoProvider.unknown, null);

  bool get isCustom => customAccountId != null;
  String get id => isCustom ? 'custom:$customAccountId' : '${provider.name}:${carrierView ? 'carrier' : subscriptionId ?? 'unknown'}';
  bool get isIdentified =>
      provider != MomoProvider.unknown && subscriptionId != null;

  static WalletKey? fromId(String? id) {
    if (id == null) return null;
    final parts = id.split(':');
    if (parts.length != 2) return null;
    if (parts.first == 'custom') {
      return parts.last.isNotEmpty ? WalletKey.custom(parts.last) : null;
    }
    final provider = MomoProvider.values.where((p) => p.name == parts.first).firstOrNull;
    if (provider == null) return null;
    if (parts.last == 'carrier') {
      return provider == MomoProvider.unknown ? null : WalletKey.carrier(provider);
    }
    final sub = parts.last == 'unknown' ? null : normalizeSmsSubscriptionId(parts.last);
    if (parts.last != 'unknown' && sub == null) return null;
    if (provider == MomoProvider.unknown && sub != null) return null;
    return WalletKey(provider, sub);
  }

  factory WalletKey.forTransaction(Transaction t) {
    if (t.isManual) return fromId(t.assignedWalletId) ?? unassigned;
    return t.provider == MomoProvider.unknown
        ? unassigned
        : WalletKey(t.provider, normalizeSmsSubscriptionId(t.smsSubscriptionId));
  }

  String get providerLabel => isCustom ? 'Custom account' : switch (provider) {
    MomoProvider.mtn => 'MTN MoMo',
    MomoProvider.vodafone => 'Telecel Cash',
    MomoProvider.airtelTigo => 'AT Money',
    MomoProvider.unknown => 'Unassigned / cash',
  };

  /// Raw label is retained for transaction detail/provenance and CSV export.
  String label(Iterable<SmsSimOption> sims) {
    if (provider == MomoProvider.unknown || carrierView) return providerLabel;
    if (subscriptionId == null) return '$providerLabel • SIM unknown';
    final sim = sims.where((s) => s.id == subscriptionId).firstOrNull;
    final simLabel = sim != null && sim.slotIndex >= 0
        ? 'SIM ${sim.slotIndex + 1}'
        : 'SIM profile $subscriptionId';
    return '$providerLabel • $simLabel';
  }

  @override
  bool operator ==(Object other) => other is WalletKey &&
      other.provider == provider && other.subscriptionId == subscriptionId &&
      other.carrierView == carrierView && other.customAccountId == customAccountId;
  @override
  int get hashCode => Object.hash(provider, subscriptionId, carrierView, customAccountId);
}

class WalletBalanceSnapshot {
  final WalletKey wallet;
  final double balance;
  final DateTime date;
  const WalletBalanceSnapshot(this.wallet, this.balance, this.date);
}

/// Opening balance is separate from income and spending. A null or partial
/// balance is never silently treated as zero. MoMo is based on recorded SMS,
/// not a live provider statement; managed accounts use their local ledger.
class MonthOpeningBalance {
  final double? amount;
  final int knownWallets;
  final int expectedWallets;
  final bool estimated;
  const MonthOpeningBalance(this.amount, this.knownWallets, this.expectedWallets,
      {this.estimated = false});

  bool get partial => knownWallets < expectedWallets;
  String get note {
    if (amount == null) return 'No opening balance available';
    if (partial) return '$knownWallets of $expectedWallets wallets known • ${estimated ? 'partial estimate' : 'partial'}';
    return estimated ? 'Estimate from saved MoMo receipts' : 'Calculated from the account ledger';
  }
}

/// Current Android subscription IDs can change after SIM swaps or restore.
/// Group historical profiles without changing their stored transaction IDs.
/// If active subscriptions cannot all be resolved, report at most one balance
/// per carrier; do not pretend that historical IDs are multiple current SIMs.
/// Two confirmed active SIMs of the same carrier stay independent, and their
/// historical/unknown profiles never contribute to the combined balance.
class WalletOverview {
  final List<Transaction> transactions;
  final List<SmsSimOption> sims;
  final Map<String, CustomAccount> _custom;
  final Map<WalletKey, List<Transaction>> _groups = {};
  final Map<WalletKey, List<WalletBalanceSnapshot>> _snapshots = {};
  final Map<MomoProvider, Set<int>> _activeByCarrier = {};
  final Set<WalletKey> _current = {};
  late final bool activeSimsVerified;

  WalletOverview(
    Iterable<Transaction> records, {
    Iterable<SmsSimOption> activeSims = const [],
    Iterable<WalletBalanceSnapshot> balanceSnapshots = const [],
    Iterable<CustomAccount> customAccounts = const [],
  }) : transactions = List.of(records), sims = List.of(activeSims),
       _custom = {for (final account in customAccounts) account.id: account} {
    for (final account in _custom.values) {
      _groups[WalletKey.custom(account.id)] = [];
    }
    final snapshots = balanceSnapshots.toList();
    final providersById = <int, Set<MomoProvider>>{};
    for (final key in [
      ...transactions.where((t) => !t.isManual).map(WalletKey.forTransaction),
      ...snapshots.map((s) => s.wallet),
    ]) {
      if (key.isIdentified) providersById.putIfAbsent(key.subscriptionId!, () => {}).add(key.provider);
    }
    final validSims = {for (final s in sims) if (normalizeSmsSubscriptionId(s.id) != null && s.slotIndex >= 0) s.id: s};
    final uniqueSlots = validSims.values.map((s) => s.slotIndex).toSet();
    var resolved = 0;
    for (final sim in validSims.values) {
      final reported = providersById[sim.id] ?? const <MomoProvider>{};
      final network = _network(sim.carrier);
      final provider = network ?? (reported.length == 1 ? reported.single : null);
      if (provider == null) continue;
      _activeByCarrier.putIfAbsent(provider, () => {}).add(sim.id);
      resolved++;
    }
    activeSimsVerified = validSims.isNotEmpty && resolved == validSims.length && uniqueSlots.length == validSims.length && validSims.length == sims.length;

    if (activeSimsVerified) {
      for (final entry in _activeByCarrier.entries) {
        for (final id in entry.value) {
          final key = WalletKey(entry.key, id);
          _current.add(key);
          _groups[key] = [];
        }
      }
    } else {
      // A carrier identified from the partial active list can have an empty view.
      for (final provider in _activeByCarrier.keys) {
        final key = WalletKey.carrier(provider);
        _groups[key] = [];
        _current.add(key);
      }
    }
    for (final t in transactions) {
      final raw = WalletKey.forTransaction(t);
      final key = canonicalKey(raw);
      _groups.putIfAbsent(key, () => []).add(t);
      if (!activeSimsVerified && !t.isManual && raw.isIdentified) _current.add(key);
    }
    for (final snapshot in snapshots) {
      if (snapshot.wallet.provider == MomoProvider.unknown ||
          !snapshot.balance.isFinite || snapshot.balance < 0) continue;
      final key = canonicalKey(snapshot.wallet);
      _groups.putIfAbsent(key, () => []);
      _snapshots.putIfAbsent(key, () => []).add(snapshot);
      if (!activeSimsVerified && snapshot.wallet.isIdentified) _current.add(key);
    }
  }

  static MomoProvider? _network(String value) {
    final carrier = value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (carrier.startsWith('mtn')) return MomoProvider.mtn;
    if (carrier.startsWith('telecel') || carrier.startsWith('vodafone')) return MomoProvider.vodafone;
    if (carrier == 'at' || carrier.startsWith('atghana') ||
        carrier.startsWith('atmoney') || carrier.startsWith('airteltigo')) return MomoProvider.airtelTigo;
    return null;
  }

  WalletKey canonicalKey(WalletKey raw) {
    if (raw.isCustom) return raw;
    if (raw.provider == MomoProvider.unknown) return WalletKey.unassigned;
    if (!activeSimsVerified) return WalletKey.carrier(raw.provider);
    final active = _activeByCarrier[raw.provider] ?? const <int>{};
    if (active.length == 1) return WalletKey(raw.provider, active.single);
    if (raw.subscriptionId != null && active.contains(raw.subscriptionId)) return raw;
    // Inactive carrier or multiple same-network SIMs: never guess which physical
    // SIM owned an older receipt. Keep those transactions in a historical view.
    return WalletKey.carrier(raw.provider);
  }

  WalletKey keyForTransaction(Transaction tx) => canonicalKey(WalletKey.forTransaction(tx));

  String label(WalletKey key) {
    final canonical = canonicalKey(key);
    if (canonical.isCustom) {
      final account = _custom[canonical.customAccountId];
      return account == null ? 'Custom account' : '${account.name}${account.archived ? ' • archived' : ''}';
    }
    if (canonical.carrierView && activeSimsVerified) {
      return '${canonical.providerLabel} • historical';
    }
    return canonical.label(sims);
  }

  List<WalletKey> get keys => _groups.keys.toList()
    ..sort((a, b) {
      if (a.isCustom && b.isCustom) return label(a).compareTo(label(b));
      if (a.isCustom != b.isCustom) return a.isCustom ? 1 : -1;
      final byProvider = a.provider.index.compareTo(b.provider.index);
      if (byProvider != 0) return byProvider;
      final byCurrent = (_current.contains(b) ? 1 : 0).compareTo(_current.contains(a) ? 1 : 0);
      if (byCurrent != 0) return byCurrent;
      return (a.subscriptionId ?? 2147483647).compareTo(b.subscriptionId ?? 2147483647);
    });

  List<WalletKey> get assignableKeys => keys.where((key) =>
    !key.isCustom || _custom[key.customAccountId]?.archived == false).toList();

  CustomAccount? customAccount(WalletKey key) => _custom[key.customAccountId];
  double? accountBalance(WalletKey key) {
    final account = customAccount(key);
    if (account == null) return null;
    return (account.openingPesewas + recordsFor(key).fold<int>(0,
      (sum, record) => sum + (record.balanceImpact * 100).round())) / 100;
  }

  // A separate ledger total, never confused with carrier-reported SMS balances.
  double get customAccountTotal => _custom.values.where((a) => !a.archived)
      .fold<int>(0, (sum, a) => sum + ((accountBalance(WalletKey.custom(a.id)) ?? 0) * 100).round()) / 100;
  bool get hasActiveCustomAccounts => _custom.values.any((a) => !a.archived);

  List<Transaction> recordsFor(WalletKey? key) =>
      key == null ? List.of(transactions) : List.of(_groups[canonicalKey(key)] ?? const []);

  bool _eligible(WalletKey key, WalletKey raw) {
    // Only identified SMS receipts contribute to a current/estimated wallet.
    // Unknown-SIM records remain accessible in history but cannot double count.
    if (!_current.contains(key)) return true;
    return raw.isIdentified;
  }

  /// If a current SIM has any identified reported balance, prefer its exact
  /// subscription over older mapped profiles. This avoids treating a replaced
  /// SIM's older account balance as the current SIM's balance.
  bool _hasExactBalance(WalletKey key) {
    if (!key.isIdentified || !_current.contains(key)) return false;
    final fromSms = (_groups[key] ?? const <Transaction>[]).any((t) =>
        !t.isManual && t.kind != TransactionKind.pending && t.balance != null && t.balance!.isFinite &&
        WalletKey.forTransaction(t) == key);
    return fromSms || (_snapshots[key] ?? const <WalletBalanceSnapshot>[]).any((s) => s.wallet == key);
  }

  Transaction? latestReceipt(WalletKey rawKey) {
    final key = canonicalKey(rawKey);
    final exact = _hasExactBalance(key);
    Transaction? latest;
    for (final t in _groups[key] ?? const <Transaction>[]) {
      final raw = WalletKey.forTransaction(t);
      if (t.isManual || t.kind == TransactionKind.pending || t.balance == null || !t.balance!.isFinite ||
          !_eligible(key, raw) || (exact && raw != key)) continue;
      if (latest == null || t.date.isAfter(latest.date) ||
          (t.date.isAtSameMomentAs(latest.date) && t.id.compareTo(latest.id) > 0)) latest = t;
    }
    return latest;
  }

  WalletBalanceSnapshot? latestReportedBalance(WalletKey rawKey) {
    final key = canonicalKey(rawKey);
    final receipt = latestReceipt(key);
    final exact = _hasExactBalance(key);
    WalletBalanceSnapshot? latest;
    if (receipt != null && receipt.balance != null) {
      latest = WalletBalanceSnapshot(key, receipt.balance!, receipt.date);
    }
    for (final snapshot in _snapshots[key] ?? const <WalletBalanceSnapshot>[]) {
      if (!_eligible(key, snapshot.wallet) || (exact && snapshot.wallet != key)) continue;
      if (latest == null || snapshot.date.isAfter(latest.date)) {
        latest = WalletBalanceSnapshot(key, snapshot.balance, snapshot.date);
      }
    }
    return latest;
  }

  List<WalletKey> get identified => keys.where(_current.contains).toList();
  bool hasVerifiedCurrentBalance(WalletKey key) => activeSimsVerified && _hasExactBalance(canonicalKey(key));

  // An active SIM with no exact receipt has no current known balance. Its
  // history remains visible, but cannot inflate the combined balance.
  WalletBalanceSnapshot? _currentBalance(WalletKey key) =>
      activeSimsVerified && !hasVerifiedCurrentBalance(key) ? null : latestReportedBalance(key);
  int get reportedCount => identified.where((key) => _currentBalance(key) != null).length;
  double? get combinedReportedBalance {
    final balances = identified.map(_currentBalance).whereType<WalletBalanceSnapshot>().map((s) => s.balance);
    if (balances.isEmpty) return null;
    return (balances.fold<double>(0, (a, b) => a + b) * 100).round() / 100;
  }

  /// Carry balances into a new calendar month without inventing any income.
  /// Never add an inactive/unknown SIM to the current combined total.
  MonthOpeningBalance openingBalance(WalletKey? selected, {DateTime? now}) {
    final today = (now ?? DateTime.now()).toLocal();
    final start = DateTime(today.year, today.month);
    final keys = selected == null ? identified : [canonicalKey(selected)];
    var count = 0, sum = 0;
    var estimated = false;
    for (final key in keys) {
      final account = customAccount(key);
      int? pesewas;
      if (account != null) {
        pesewas = account.openingPesewas + recordsFor(key)
            .where((t) => t.date.isBefore(start))
            .fold<int>(0, (total, t) => total + (t.balanceImpact * 100).round());
      } else {
        pesewas = _momoOpening(key, start, today);
        if (pesewas != null) estimated = true;
      }
      if (pesewas != null) {
        count++;
        sum += pesewas;
      }
    }
    return MonthOpeningBalance(count == 0 ? null : sum / 100, count,
        keys.length, estimated: estimated);
  }

  int? _momoOpening(WalletKey key, DateTime start, DateTime now) {
    if (key.provider == MomoProvider.unknown || key.isCustom) return null;
    final exact = _hasExactBalance(key);
    // Current verified SIMs need exact evidence, rather than inheriting a
    // balance from an old SIM profile that happens to share the same network.
    if (activeSimsVerified && _current.contains(key) && !exact) return null;
    bool eligible(WalletKey raw) => _eligible(key, raw) && (!exact || raw == key);
    final records = (_groups[key] ?? const <Transaction>[]).where((t) =>
        !t.isManual && t.kind != TransactionKind.pending &&
        t.amount.isFinite && t.amount > 0 && t.feeAmount.isFinite &&
        eligible(WalletKey.forTransaction(t)) && !t.date.isAfter(now)).toList()
      ..sort((a,b) => a.date.compareTo(b.date));
    final reports = <WalletBalanceSnapshot>[
      for (final t in records)
        if (t.balance != null && t.balance!.isFinite && t.balance! >= 0)
          WalletBalanceSnapshot(WalletKey.forTransaction(t), t.balance!, t.date),
      for (final s in _snapshots[key] ?? const <WalletBalanceSnapshot>[])
        if (eligible(s.wallet) && !s.date.isAfter(now)) s,
    ]..sort((a,b) => a.date.compareTo(b.date));

    // Prefer the last known pre-month balance, including historical balance-only
    // messages. If any subsequent activity used another raw SIM profile, do
    // not infer amounts across the two physical accounts.
    final latest = reports.lastOrNull;
    final before = reports.where((s) => s.date.isBefore(start) &&
        s.wallet == latest?.wallet).lastOrNull;
    if (before != null) {
      if (reports.any((s) => s.wallet == before.wallet &&
          s.date.isAtSameMomentAs(before.date) && s.balance != before.balance)) return null;
      final movements = records.where((t) => t.date.isAfter(before.date) &&
          t.date.isBefore(start)).toList();
      if (movements.any((t) => WalletKey.forTransaction(t) != before.wallet)) {
        return null;
      }
      final value = (before.balance * 100).round() + movements.fold<int>(0,
          (total, t) => total + (t.balanceImpact * 100).round());
      return value >= 0 ? value : null;
    }

    // If there is no older report, roll back the earliest current-month
    // completed receipt carrying a post-transaction balance. Do not use a
    // pending balance-only notice to reverse unposted movements.
    final first = records.where((t) => !t.date.isBefore(start) &&
        t.balance != null && t.balance!.isFinite && t.balance! >= 0 &&
        WalletKey.forTransaction(t) == latest?.wallet).firstOrNull;
    if (first == null) return null;
    final raw = WalletKey.forTransaction(first);
    final movements = records.where((t) => !t.date.isBefore(start) &&
        !t.date.isAfter(first.date)).toList();
    if (movements.any((t) => WalletKey.forTransaction(t) != raw) ||
        movements.where((t) => t.date.isAtSameMomentAs(first.date)).length != 1) {
      return null;
    }
    final value = (first.balance! * 100).round() - movements.fold<int>(0,
        (total, t) => total + (t.balanceImpact * 100).round());
    return value >= 0 ? value : null;
  }

  String get balanceSummary => activeSimsVerified
      ? '$reportedCount of ${identified.length} active SIM wallets reported • historical and cash excluded'
      : '$reportedCount of ${identified.length} carrier wallets reported • latest per network; SIM details unverified';
  AnalyticsSummary monthly(WalletKey? key, {DateTime? now}) =>
      AnalyticsSummary.fromTransactions(recordsFor(key), AnalyticsPeriod.thisMonth, now: now);
}
