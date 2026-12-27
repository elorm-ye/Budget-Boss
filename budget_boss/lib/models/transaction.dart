
enum TransactionType { credit, debit }

enum MomoProvider { mtn, vodafone, airtelTigo, unknown }

class Transaction {
  final String id;
  final double amount;
  final TransactionType type;
  final String categoryId;
  final String merchant;
  final DateTime date;
  final double? balance;
  final MomoProvider provider;
  final String? rawSms;
  final int? smsSubscriptionId;
  final String? assignedWalletId;
  final String? notes;
  final bool isManual;
  final double categoryConfidence;
  final String? receiptPath;
  final List<String> tags;

  Transaction({
    required this.id,
    required this.amount,
    required this.type,
    required this.categoryId,
    required this.merchant,
    required this.date,
    this.balance,
    this.provider = MomoProvider.unknown,
    this.rawSms,
    this.smsSubscriptionId,
    this.assignedWalletId,
    this.notes,
    this.isManual = false,
    this.categoryConfidence = 0.0,
    this.receiptPath,
    this.tags = const [],
  });

  bool get isCredit => type == TransactionType.credit;
  bool get isDebit => type == TransactionType.debit;

  Transaction copyWith({
    String? id,
    double? amount,
    TransactionType? type,
    String? categoryId,
    String? merchant,
    DateTime? date,
    double? balance,
    MomoProvider? provider,
    String? rawSms,
    int? smsSubscriptionId,
    String? assignedWalletId,
    String? notes,
    bool? isManual,
    double? categoryConfidence,
    String? receiptPath,
    List<String>? tags,
  }) {
    return Transaction(
      id: id ?? this.id,
      amount: amount ?? this.amount,
      type: type ?? this.type,
      categoryId: categoryId ?? this.categoryId,
      merchant: merchant ?? this.merchant,
      date: date ?? this.date,
      balance: balance ?? this.balance,
      provider: provider ?? this.provider,
      rawSms: rawSms ?? this.rawSms,
      smsSubscriptionId: smsSubscriptionId ?? this.smsSubscriptionId,
      assignedWalletId: assignedWalletId ?? this.assignedWalletId,
      notes: notes ?? this.notes,
      isManual: isManual ?? this.isManual,
      categoryConfidence: categoryConfidence ?? this.categoryConfidence,
      receiptPath: receiptPath ?? this.receiptPath,
      tags: tags ?? this.tags,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'amount': amount,
      'type': type.index,
      'categoryId': categoryId,
      'merchant': merchant,
      'date': date.toIso8601String(),
      'balance': balance,
      'provider': provider.index,
      'rawSms': rawSms,
      'smsSubscriptionId': smsSubscriptionId,
      'assignedWalletId': assignedWalletId,
      'notes': notes,
      'isManual': isManual ? 1 : 0,
      'categoryConfidence': categoryConfidence,
      'receiptPath': receiptPath,
      'tags': tags.join(','),
    };
  }

  factory Transaction.fromMap(Map<String, dynamic> map) {
    return Transaction(
      id: map['id'] as String,
      amount: (map['amount'] as num).toDouble(),
      type: TransactionType.values[map['type'] as int],
      categoryId: map['categoryId'] as String,
      merchant: map['merchant'] as String,
      date: DateTime.parse(map['date'] as String),
      balance: map['balance'] != null ? (map['balance'] as num).toDouble() : null,
      provider: MomoProvider.values[map['provider'] as int],
      rawSms: map['rawSms'] as String?,
      smsSubscriptionId: map['smsSubscriptionId'] as int?,
      assignedWalletId: map['assignedWalletId'] as String?,
      notes: map['notes'] as String?,
      isManual: (map['isManual'] as int) == 1,
      categoryConfidence: (map['categoryConfidence'] as num?)?.toDouble() ?? 0.0,
      receiptPath: map['receiptPath'] as String?,
      tags: (map['tags'] as String?)?.isNotEmpty == true
          ? (map['tags'] as String).split(',')
          : [],
    );
  }

  @override
  String toString() => 'Transaction($id: ${type.name} $amount to $merchant)';
}
