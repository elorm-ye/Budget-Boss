import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../models/transaction.dart';
import '../core/constants/app_constants.dart';

/// Conservative, offline parser. Unknown, failed and ambiguous messages are
/// left untouched; a balance notice is not a financial transaction.
class SmsParserService {
  SmsParserService._();
  static final SmsParserService instance = SmsParserService._();

  static final _senderFormat = RegExp(r'^[A-Za-z]+(?:[ _-][A-Za-z]+)*$');
  static final _separator = RegExp('[ _-]');
  static final _providers = <String, MomoProvider>{
    for (final entry in {
      MomoProvider.mtn: AppConstants.mtnSenders,
      MomoProvider.vodafone: AppConstants.vodafoneSenders,
      MomoProvider.airtelTigo: AppConstants.airtelTigoSenders,
    }.entries)
      for (final id in entry.value) ...{
        id.toLowerCase().replaceAll(_separator, ' '): entry.key,
        id.toLowerCase().replaceAll(_separator, ''): entry.key,
      },
  };

  bool isMomoSms(String sender) =>
      detectProvider(sender) != MomoProvider.unknown;

  MomoProvider detectProvider(String sender) {
    final id = sender.trim();
    if (!_senderFormat.hasMatch(id)) return MomoProvider.unknown;
    return _providers[id.toLowerCase().replaceAll(_separator, ' ')] ??
        MomoProvider.unknown;
  }

  static const _currency = r'(?:GH(?:S|C|₵|¢)|GHS)';
  static const _number =
      r'((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{1,2})?)(?![\d,]|\.\d)';
  static final _unsafe = RegExp(
    r'[\x00-\x08\x0b\x0c\x0e-\x1f\u200b-\u200f\u202a-\u202e\u2066-\u2069]|https?://|www\.|'
    r'\b(?:otp\d*|one[ -]?time(?:[ -]?(?:code|pin|password|passcode))?|passcode|password|security code|verification code|'
    r'not (?:yet )?(?:sent|paid|received|successful|completed|processed|approved|confirmed)|unsuccessful|failed|failure|declined|rejected|expired|'
    r'in progress|processing|on hold|awaiting|pending|to (?:confirm|approve|authorize)|enter (?:your )?pin|pin code|auth(?:entication)? code|has not been|could not be|will be (?:sent|credited|debited|paid))\b',
    caseSensitive: false,
  );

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

  // Strip only the exact, observed MTN promotional suffix, never a general
  // URL or arbitrary trailing text. Sender, completed-payment and security
  // checks still apply to the entire remaining receipt. No URL is opened.
  static final _mtnPromo = RegExp(
    r'\s*Download the MoMo App for a Faster & Easier Experience\. Click here:\s*https://mtnmymomo\.onelink\.me/XJOt/MoMo\s*$',
    caseSensitive: false,
  );
  static final _mtnId = RegExp(
    r'\bTransaction\s+ID\s*:\s*([0-9]{6,30})(?=\s*(?:[.;]|$))',
    caseSensitive: false,
  );

  /// An explicit MTN receipt ID, not a merchant/amount/time similarity guess.
  /// Hash it with the original direction; never persist the actual ID.
  static String? mtnReceiptKey(String body, TransactionType type) {
    final matches = _mtnId.allMatches(body).toList();
    if (matches.length != 1) return null;
    final id = matches.single.group(1)!;
    return sha256.convert(utf8.encode('mtn-receipt-v1:${type.index}:$id')).toString();
  }

  ParsedTransaction? parseSms(
    String body,
    String sender, {
    DateTime? timestamp,
  }) {
    final provider = detectProvider(sender);
    if (provider == MomoProvider.unknown || body.length > 4096) return null;
    final originalBody = body;
    if (provider == MomoProvider.mtn && _mtnId.hasMatch(body)) {
      body = body.replaceFirst(_mtnPromo, '');
    }
    if (_unsafe.hasMatch(body) || _notCompleted.hasMatch(body)) return null;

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
    if (amounts.length != 1) return null;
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
      feeAmount: type == TransactionType.debit && cutoff != null
          ? _explicitFee(body, cutoff.start, amount)
          : 0,
      merchant: _extractMerchant(transactionText, type),
      provider: provider,
      rawSms: originalBody,
      timestamp: timestamp ?? DateTime.now(),
    );
  }

  /// Balance snapshots are separate from spending/income. In particular the
  /// T-CASH bundle request reports a new cash balance before final confirmation.
  /// Never infer a transaction from that message and never accept failed/OTP notices.
  double? parseBalanceOnlyNotice(String body, String sender) {
    final provider = detectProvider(sender);
    if (provider == MomoProvider.unknown || body.length > 4096 || _unsafe.hasMatch(body) ||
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

  /// Accept a visibly itemised fee, never infer a charge from a balance
  /// difference, tax wording, an inclusive total, or an ambiguous receipt.
  static double _explicitFee(String body, int footerStart, double principal) {
    if (RegExp(
      r'\b(?:including|inclusive of|fee included|total (?:amount )?charged|total debit)\b',
      caseSensitive: false,
    ).hasMatch(body)) return 0;
    final matches = RegExp(
      r'(?:^|[.;]\s*|\n\s*)\s*(?:transaction\s+fee|fee(?:\s+charged)?|charge|you were charged)\s*'
      r'(?:[:=]\s*|is\s+)?' + '$_currency\\s*' + _number,
      caseSensitive: false,
    ).allMatches(body.substring(footerStart)).toList();
    if (matches.length != 1) return 0;
    final amount = _parseNumber(matches.single.group(1));
    // Unexpected values require manual review, not a guessed entry.
    if (amount == null || amount < 0 || amount > principal) return 0;
    return amount;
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
  final double feeAmount;
  final String merchant;
  final MomoProvider provider;
  final String rawSms;
  final DateTime timestamp;

  ParsedTransaction({
    required this.amount,
    required this.type,
    this.balance,
    this.feeAmount = 0,
    required this.merchant,
    required this.provider,
    required this.rawSms,
    required this.timestamp,
  });
}
