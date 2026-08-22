import '../models/transaction.dart';
import '../core/constants/app_constants.dart';

class SmsParserService {
  SmsParserService._();
  static final SmsParserService instance = SmsParserService._();

  bool isMomoSms(String sender) {
    final s = sender.trim().toLowerCase();
    return AppConstants.allMomoSenders.any((id) => s.contains(id.toLowerCase()));
  }

  MomoProvider detectProvider(String sender) {
    final s = sender.trim().toLowerCase();
    if (AppConstants.mtnSenders.any((id) => s.contains(id.toLowerCase()))) return MomoProvider.mtn;
    if (AppConstants.vodafoneSenders.any((id) => s.contains(id.toLowerCase()))) return MomoProvider.vodafone;
    if (AppConstants.airtelTigoSenders.any((id) => s.contains(id.toLowerCase()))) return MomoProvider.airtelTigo;
    return MomoProvider.unknown;
  }

  ParsedTransaction? parseSms(String body, String sender, {DateTime? timestamp}) {
    try {
      final provider = detectProvider(sender);
      final type = _detectType(body);
      final amount = _extractAmount(body);
      final balance = _extractBalance(body);
      final merchant = _extractMerchant(body, type);
      if (amount == null) return null;
      return ParsedTransaction(
        amount: amount, type: type, balance: balance,
        merchant: merchant ?? 'Unknown', provider: provider,
        rawSms: body, timestamp: timestamp ?? DateTime.now(),
      );
    } catch (_) { return null; }
  }

  TransactionType _detectType(String body) {
    final l = body.toLowerCase();
    for (final kw in ['received', 'credited', 'deposit', 'refund', 'reversal']) {
      if (l.contains(kw)) return TransactionType.credit;
    }
    return TransactionType.debit;
  }

  // Note: Anchored amount patterns need validation against real SMS samples from MTN/Vodafone/AirtelTigo.
  double? _extractAmount(String body) {
    final anchoredPatterns = [
      RegExp(r'(?:you have\s+)?(?:sent|received|paid|transferred|credited|debited)\s+.*?(?:GH[S₵C]?|Ghc)\s*([0-9,]+\.?[0-9]*)', caseSensitive: false),
      RegExp(r'amount[:\s]+(?:GH[S₵C]?|Ghc)?\s*([0-9,]+\.?[0-9]*)', caseSensitive: false),
    ];
    for (final p in anchoredPatterns) {
      final m = p.firstMatch(body);
      if (m != null) {
        final v = double.tryParse(m.group(1)!.replaceAll(',', ''));
        if (v != null && v > 0) return v;
      }
    }

    final fallbackPatterns = [
      RegExp(r'GH[S₵C]?\s*([0-9,]+\.?[0-9]*)', caseSensitive: false),
      RegExp(r'Ghc\s*([0-9,]+\.?[0-9]*)', caseSensitive: false),
    ];
    for (final p in fallbackPatterns) {
      final m = p.firstMatch(body);
      if (m != null) {
        final v = double.tryParse(m.group(1)!.replaceAll(',', ''));
        if (v != null && v > 0) return v;
      }
    }
    return null;
  }

  double? _extractBalance(String body) {
    final patterns = [
      RegExp(r'balance[:\s]+(?:is\s+)?(?:GH[S₵C]?\s*)?([0-9,]+\.?[0-9]*)', caseSensitive: false),
      RegExp(r'bal[:\s]+(?:GH[S₵C]?\s*)?([0-9,]+\.?[0-9]*)', caseSensitive: false),
    ];
    for (final p in patterns) {
      final m = p.firstMatch(body);
      if (m != null) return double.tryParse(m.group(1)!.replaceAll(',', ''));
    }
    return null;
  }

  String? _extractMerchant(String body, TransactionType type) {
    final l = body.toLowerCase();
    if (l.contains('airtime') || l.contains('bundle')) return 'Airtime/Data';
    if (l.contains('cash out') || l.contains('withdraw')) return 'Cash Withdrawal';

    final pattern = type == TransactionType.debit
        ? RegExp(r'(?:sent to|paid to)\s+([A-Za-z\s]{2,30}?)(?:\.|,|with|on|$)', caseSensitive: false)
        : RegExp(r'(?:received from)\s+([A-Za-z\s]{2,30}?)(?:\.|,|with|on|$)', caseSensitive: false);

    final m = pattern.firstMatch(body);
    if (m != null) {
      final name = m.group(1)!.trim();
      if (name.isNotEmpty) return name;
    }
    return null;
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
    required this.amount, required this.type, this.balance,
    required this.merchant, required this.provider,
    required this.rawSms, required this.timestamp,
  });
}
