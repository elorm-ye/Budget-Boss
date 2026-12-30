import 'transaction.dart';
import 'wallet.dart';

/// A candidate is evidence for a user's review, not an automatic reclassification.
/// Unidentified carrier/SIM or unassigned cash entries are never auto-suggested.
class TransferCandidate {
  final Transaction debit, credit;
  const TransferCandidate(this.debit, this.credit);

  static bool knownWallet(WalletKey key) => key.isIdentified || key.isCustom || key.carrierView;

  static bool distinctWallets(WalletKey a, WalletKey b) {
    if (!knownWallet(a) || !knownWallet(b) || a == b) return false;
    // Carrier-level manual entries can't distinguish same-provider SIMs.
    if (!a.isCustom && !b.isCustom && a.provider == b.provider &&
        (!a.isIdentified || !b.isIdentified)) return false;
    return true;
  }

  static bool isMoney(double amount, {bool allowZero = false}) {
    if (!amount.isFinite || amount < 0 || (!allowZero && amount == 0) || amount > 90000000000) return false;
    final cents = amount * 100;
    final rounded = cents.round();
    return (allowZero || rounded >= 1) && (cents - rounded).abs() < 0.00001;
  }

  static bool eligible(Transaction debit, Transaction credit) =>
      debit.id != credit.id && debit.isDebit && credit.isCredit &&
      debit.kind == TransactionKind.ordinary && credit.kind == TransactionKind.ordinary &&
      debit.linkedTransactionId == null && credit.linkedTransactionId == null &&
      isMoney(debit.amount) && isMoney(credit.amount) &&
      (debit.amount * 100).round() == (credit.amount * 100).round() &&
      distinctWallets(WalletKey.forTransaction(debit), WalletKey.forTransaction(credit));

  static List<TransferCandidate> suggest(Iterable<Transaction> records, {
    Duration window = const Duration(minutes: 10),
    int limit = 100,
  }) {
    if (limit <= 0) return [];
    // Index credit records by pesewa amount rather than comparing all pairs.
    final credits = <int,List<Transaction>>{};
    final debits = <Transaction>[];
    for (final t in records) {
      if (t.kind != TransactionKind.ordinary || t.linkedTransactionId != null ||
          !isMoney(t.amount) || !knownWallet(WalletKey.forTransaction(t))) continue;
      if (t.isDebit) {
        debits.add(t);
      } else {
        credits.putIfAbsent((t.amount * 100).round(), () => []).add(t);
      }
    }
    // Only suggest unambiguous one-to-one matches. The user can still link
    // multiple/older candidates explicitly from individual transaction details.
    final debitMatches = <String,List<Transaction>>{};
    final creditMatches = <String,int>{};
    for (final group in credits.values) { group.sort((a,b) => a.date.compareTo(b.date)); }
    for (final d in debits) {
      final group = credits[(d.amount * 100).round()] ?? const <Transaction>[];
      final from = d.date.subtract(window), to = d.date.add(window);
      var lo = 0, hi = group.length;
      while (lo < hi) {
        final mid = (lo + hi) ~/ 2;
        if (group[mid].date.isBefore(from)) { lo = mid + 1; } else { hi = mid; }
      }
      for (var i = lo; i < group.length && !group[i].date.isAfter(to); i++) {
        final c = group[i];
        if (!eligible(d,c)) continue;
        // More than one match disqualifies a suggestion; don't retain
        // an unbounded list of duplicate receipt candidates.
        final matches = debitMatches.putIfAbsent(d.id, () => []);
        if (matches.length < 2) matches.add(c);
        creditMatches.update(c.id, (_) => 2, ifAbsent: () => 1);
      }
    }
    debits.sort((a,b) => b.date.compareTo(a.date));
    return [
      for (final d in debits)
        if (debitMatches[d.id]?.length == 1 && creditMatches[debitMatches[d.id]!.single.id] == 1)
          TransferCandidate(d, debitMatches[d.id]!.single),
    ].take(limit).toList();
  }
}
