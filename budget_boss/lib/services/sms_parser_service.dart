import '../models/transaction.dart';
import '../core/constants/app_constants.dart';

/// Conservative, offline parser. Unknown, failed and ambiguous messages are
/// left untouched; a balance notice is not a financial transaction.
class SmsParserService {
  SmsParserService._();
  static final SmsParserService instance = SmsParserService._();

  static String _normalizeSender(String sender) =>
      sender.trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');

  bool isMomoSms(String sender) =>
      detectProvider(sender) != MomoProvider.unknown;

  MomoProvider detectProvider(String sender) {
    final s = _normalizeSender(sender);
    bool matches(List<String> ids) =>
        ids.any((id) => s == _normalizeSender(id));
    if (matches(AppConstants.mtnSenders)) return MomoProvider.mtn;
    if (matches(AppConstants.vodafoneSenders)) return MomoProvider.vodafone;
    if (matches(AppConstants.airtelTigoSenders)) return MomoProvider.airtelTigo;
    return MomoProvider.unknown;
  }

  static const _currency = r'(?:GH(?:S|C|₵|¢)|GHS)';
  static const _number =
      r'((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{1,2})?)(?![\d,]|\.\d)';
  static final _notCompleted = RegExp(
    r'\b(?:failed|unsuccessful|declined|cancelled|canceled|pending|insufficient|otp|verification code|request(?:ed)? to pay|payment request|wait for confirmation|awaiting confirmation|(?:bundle|airtime) purchase request)\b',
    caseSensitive: false,
  );
  static final _credit = RegExp(
    r'\b(?:received|credited|deposited|deposit(?:ed)? of|refund(?:ed)? to (?:you|your)|reversal credited)\b',
    caseSensitive: false,
  );
  static final _debit = RegExp(
    r'\b(?:sent|paid|transferred|debited|payment (?:of|made)|cash out|cash withdrawal|withdrew|withdrawn|airtime (?:purchase|top.up)|bundle (?:purchase|activation))\b',
    caseSensitive: false,
  );

  ParsedTransaction? parseSms(
    String body,
    String sender, {
    DateTime? timestamp,
  }) {
    final provider = detectProvider(sender);
    if (provider == MomoProvider.unknown || _notCompleted.hasMatch(body))
      return null;

    // Ignore footer text containing the remaining balance or fee when identifying direction.
    final cutoff = RegExp(
      r'\b(?:new |available |current |wallet )?bal(?:ance)?\s*(?=[:=]|is\b|GH[S₵C¢]|[0-9])|\b(?:fee|charges?)\s*(?=[:=]|GH[S₵C¢]|[0-9])',
      caseSensitive: false,
    ).firstMatch(body);
    final transactionText = cutoff == null
        ? body
        : body.substring(0, cutoff.start);
    final credit = _credit.firstMatch(transactionText);
    final debit = _debit.firstMatch(transactionText);
    if ((credit == null && debit == null) || (credit != null && debit != null))
      return null;
    final type = credit != null
        ? TransactionType.credit
        : TransactionType.debit;

    // Amount must be in the transaction portion, not the remaining balance/fee.
    final anchored = RegExp(
      r'\b(?:amount\s*[:=]?\s*|sent\s+|received\s+|paid\s+|transferred\s+|credited\s+|debited\s+|payment\s+(?:of|made\s+for)\s+|cash\s+(?:out|withdrawal)\s+(?:of\s+)?|withdrawn\s+|withdrew\s+|airtime\s+purchase\s+(?:of\s+)?|bundle\s+purchase\s+(?:of\s+)?|deposit\s+of\s+)' +
          '$_currency\\s*' +
          _number,
      caseSensitive: false,
    );
    final currencyAmount = RegExp(
      '$_currency\\s*$_number',
      caseSensitive: false,
    );
    final amounts = currencyAmount.allMatches(transactionText).toList();
    final match = anchored.firstMatch(transactionText);
    // A single, explicitly denominated amount is safe to accept with a known direction.
    final amount = _parseNumber(
      match?.group(1) ?? (amounts.length == 1 ? amounts.single.group(1) : null),
    );
    if (amount == null || amount <= 0) return null;

    final balanceMatch = RegExp(
      r'\b(?:balance|bal)\s*(?:[:=]\s*|is\s+)?' +
          '(?:$_currency\\s*)?' +
          _number,
      caseSensitive: false,
    ).firstMatch(body);

    return ParsedTransaction(
      amount: amount,
      type: type,
      balance: _parseNumber(balanceMatch?.group(1)),
      merchant: _extractMerchant(transactionText, type),
      provider: provider,
      rawSms: body,
      timestamp: timestamp ?? DateTime.now(),
    );
  }

  /// Balance snapshots are separate from spending/income. In particular the
  /// T-CASH bundle request reports a new cash balance before final confirmation.
  /// Never infer a transaction from that message and never accept failed/OTP notices.
  double? parseBalanceOnlyNotice(String body, String sender) {
    final provider = detectProvider(sender);
    if (provider == MomoProvider.unknown ||
        RegExp(r'\b(?:failed|unsuccessful|declined|cancelled|canceled|insufficient|otp|verification code|pin|password)\b',
          caseSensitive: false).hasMatch(body)) return null;
    final explicitlyReported = RegExp(
      r'\bYour\s+(?:(?:new|current|available)\s+)?(?:Telecel Cash|MTN MoMo|AT Money|wallet|MoMo)\s+balance\s*(?:is\s+|[:=]\s*)' +
          '$_currency\\s*' + _number,
      caseSensitive: false,
    );
    final match = explicitlyReported.firstMatch(body);
    if (match == null) return null;
    final label = match.group(0)!.toLowerCase();
    if ((label.contains('telecel cash') && provider != MomoProvider.vodafone) ||
        (label.contains('mtn momo') && provider != MomoProvider.mtn) ||
        (label.contains('at money') && provider != MomoProvider.airtelTigo)) return null;
    if (_notCompleted.hasMatch(body)) {
      final knownTelecelRequest = provider == MomoProvider.vodafone &&
          label.contains('telecel cash') &&
          RegExp(r'\bconfirmed\b', caseSensitive: false).hasMatch(body) &&
          RegExp(r'\b(?:bundle|airtime) purchase request\b', caseSensitive: false).hasMatch(body) &&
          RegExp(r'\bwait for confirmation\b', caseSensitive: false).hasMatch(body);
      if (!knownTelecelRequest) return null;
    } else {
      // A standalone balance notice is safe; a transaction with ambiguous
      // direction is not interpreted as a payment. Only accept a direct report.
      final before = body.substring(0, match.start).trim();
      if (before.isNotEmpty) return null;
    }
    return _parseNumber(match.group(1));
  }

  static double? _parseNumber(String? text) {
    final value = text == null
        ? null
        : double.tryParse(text.replaceAll(',', ''));
    return value != null && value.isFinite ? value : null;
  }

  String _extractMerchant(String body, TransactionType type) {
    final l = body.toLowerCase();
    if (l.contains('airtime') || l.contains('bundle')) return 'Airtime/Data';
    if (l.contains('cash out') || l.contains('withdraw'))
      return 'Cash Withdrawal';
    final separator = type == TransactionType.debit ? 'to' : 'from';
    final pattern = RegExp(
      '\\b$separator\\s+(.+?)(?=\\.(?:\\s|\$)|,\\s|;|\\s+(?:with|on|at|new|available|current|balance|fee|transaction|reference)\\b|\$)',
      caseSensitive: false,
    );
    final name = pattern.firstMatch(body)?.group(1)?.trim();
    return name == null || name.isEmpty ? 'Unknown' : name;
  }
}

class ParsedTransaction {
  final double amount;
  final TransactionType type;
  final double? balance;
  final String merchant;
  final MomoProvider provider;
  final String rawSms;
  final DateTime timestamp;

  ParsedTransaction({
    required this.amount,
    required this.type,
    this.balance,
    required this.merchant,
    required this.provider,
    required this.rawSms,
    required this.timestamp,
  });
}
