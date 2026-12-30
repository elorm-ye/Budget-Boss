
enum TransactionType { credit, debit }

/// Keep original enum indices stable; kind controls reporting, not movement direction.
enum TransactionKind { ordinary, transfer, fee, refund, reversal, pending }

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
  final TransactionKind kind;
  final double feeAmount;
  final String? linkedTransactionId;
  final String? impactCategoryId;
  final String? impactMerchant;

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
    this.kind = TransactionKind.ordinary,
    this.feeAmount = 0.0,
    this.linkedTransactionId,
    this.impactCategoryId,
    this.impactMerchant,
  });

  bool get isCredit => type == TransactionType.credit;
  bool get isDebit => type == TransactionType.debit;

  bool get isAdjustment => kind == TransactionKind.refund || kind == TransactionKind.reversal;
  static const feeCategoryId = 'cat_fees';
  String get reportCategoryId => kind == TransactionKind.fee ? feeCategoryId : impactCategoryId ?? categoryId;
  double get feeImpact => kind != TransactionKind.pending && isDebit ? feeAmount : 0.0;
  String get reportMerchant => impactMerchant ?? merchant;
  String get kindLabel => switch (kind) {
    TransactionKind.ordinary => isCredit ? 'Income' : 'Expense',
    TransactionKind.transfer => 'Transfer',
    TransactionKind.fee => 'Fee',
    TransactionKind.refund => 'Refund',
    TransactionKind.reversal => 'Reversal',
    TransactionKind.pending => 'Pending',
  };
  double get incomeImpact {
    if (isAdjustment) return isDebit ? -amount : 0.0;
    if (kind == TransactionKind.ordinary && isCredit) return amount;
    return 0.0;
  }
  double get expenseImpact {
    if (kind == TransactionKind.pending) return 0.0;
    final fee = feeImpact;
    if (isAdjustment) return (isCredit ? -amount : 0.0) + fee;
    if ((kind == TransactionKind.ordinary || kind == TransactionKind.fee) && isDebit) return amount + fee;
    return fee;
  }
  double get balanceImpact => kind == TransactionKind.pending ? 0.0 : isCredit ? amount : -(amount + feeAmount);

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
    TransactionKind? kind,
    double? feeAmount,
    String? linkedTransactionId,
    String? impactCategoryId,
    String? impactMerchant,
    bool clearReconciliation = false,
    bool clearWallet = false,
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
      assignedWalletId: clearWallet ? null : assignedWalletId ?? this.assignedWalletId,
      notes: notes ?? this.notes,
      isManual: isManual ?? this.isManual,
      categoryConfidence: categoryConfidence ?? this.categoryConfidence,
      receiptPath: receiptPath ?? this.receiptPath,
      tags: tags ?? this.tags,
      kind: clearReconciliation ? TransactionKind.ordinary : kind ?? this.kind,
      feeAmount: feeAmount ?? this.feeAmount,
      linkedTransactionId: clearReconciliation ? null : linkedTransactionId ?? this.linkedTransactionId,
      impactCategoryId: clearReconciliation ? null : impactCategoryId ?? this.impactCategoryId,
      impactMerchant: clearReconciliation ? null : impactMerchant ?? this.impactMerchant,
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
      'kind': kind.index,
      'feeAmount': feeAmount,
      'linkedTransactionId': linkedTransactionId,
      'impactCategoryId': impactCategoryId,
      'impactMerchant': impactMerchant,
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
      kind: TransactionKind.values[(map['kind'] as int?) ?? 0],
      feeAmount: (map['feeAmount'] as num?)?.toDouble() ?? 0.0,
      linkedTransactionId: map['linkedTransactionId'] as String?,
      impactCategoryId: map['impactCategoryId'] as String?,
      impactMerchant: map['impactMerchant'] as String?,
      tags: (map['tags'] as String?)?.isNotEmpty == true
          ? (map['tags'] as String).split(',')
          : [],
    );
  }

  @override
  String toString() => 'Transaction($id: ${type.name} $amount to $merchant)';
}
