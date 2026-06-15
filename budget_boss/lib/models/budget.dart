/// Budget period type
enum BudgetPeriod { weekly, monthly }

/// Budget model — tracks spending limits per category
class Budget {
  final String id;
  final String categoryId;
  final double amount;
  final BudgetPeriod period;
  final DateTime startDate;
  final DateTime endDate;
  final double spent;
  final bool isActive;

  Budget({
    required this.id,
    required this.categoryId,
    required this.amount,
    required this.period,
    required this.startDate,
    required this.endDate,
    this.spent = 0.0,
    this.isActive = true,
  });

  double get remaining => amount - spent;
  double get percentUsed => amount > 0 ? (spent / amount).clamp(0.0, 1.5) : 0.0;
  bool get isOverBudget => spent > amount;
  bool get isWarning80 => percentUsed >= 0.80 && percentUsed < 0.90;
  bool get isWarning90 => percentUsed >= 0.90 && percentUsed < 1.0;
  bool get isExceeded => percentUsed >= 1.0;

  String get statusLabel {
    if (isExceeded) return 'Over Budget';
    if (isWarning90) return 'Critical';
    if (isWarning80) return 'Warning';
    return 'On Track';
  }

  Budget copyWith({
    String? id,
    String? categoryId,
    double? amount,
    BudgetPeriod? period,
    DateTime? startDate,
    DateTime? endDate,
    double? spent,
    bool? isActive,
  }) {
    return Budget(
      id: id ?? this.id,
      categoryId: categoryId ?? this.categoryId,
      amount: amount ?? this.amount,
      period: period ?? this.period,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      spent: spent ?? this.spent,
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'categoryId': categoryId,
      'amount': amount,
      'period': period.index,
      'startDate': startDate.toIso8601String(),
      'endDate': endDate.toIso8601String(),
      'spent': spent,
      'isActive': isActive ? 1 : 0,
    };
  }

  factory Budget.fromMap(Map<String, dynamic> map) {
    return Budget(
      id: map['id'] as String,
      categoryId: map['categoryId'] as String,
      amount: (map['amount'] as num).toDouble(),
      period: BudgetPeriod.values[map['period'] as int],
      startDate: DateTime.parse(map['startDate'] as String),
      endDate: DateTime.parse(map['endDate'] as String),
      spent: (map['spent'] as num?)?.toDouble() ?? 0.0,
      isActive: (map['isActive'] as int) == 1,
    );
  }
}
