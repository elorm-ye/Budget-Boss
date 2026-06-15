/// Savings goal model — tracks progress towards financial targets
class SavingsGoal {
  final String id;
  final String name;
  final double targetAmount;
  final double currentAmount;
  final DateTime? deadline;
  final int priority;
  final bool isRecurring;
  final DateTime createdDate;
  final String? emoji;
  final int color;

  SavingsGoal({
    required this.id,
    required this.name,
    required this.targetAmount,
    this.currentAmount = 0.0,
    this.deadline,
    this.priority = 0,
    this.isRecurring = false,
    required this.createdDate,
    this.emoji,
    this.color = 0xFF0A8754,
  });

  double get progress => targetAmount > 0 ? (currentAmount / targetAmount).clamp(0.0, 1.0) : 0.0;
  double get remaining => (targetAmount - currentAmount).clamp(0.0, double.infinity);
  bool get isCompleted => currentAmount >= targetAmount;
  int get percentComplete => (progress * 100).round();

  int? get daysRemaining {
    if (deadline == null) return null;
    return deadline!.difference(DateTime.now()).inDays;
  }

  double? get dailySavingsNeeded {
    if (deadline == null || remaining <= 0) return null;
    final days = daysRemaining ?? 0;
    if (days <= 0) return remaining;
    return remaining / days;
  }

  SavingsGoal copyWith({
    String? id,
    String? name,
    double? targetAmount,
    double? currentAmount,
    DateTime? deadline,
    int? priority,
    bool? isRecurring,
    DateTime? createdDate,
    String? emoji,
    int? color,
  }) {
    return SavingsGoal(
      id: id ?? this.id,
      name: name ?? this.name,
      targetAmount: targetAmount ?? this.targetAmount,
      currentAmount: currentAmount ?? this.currentAmount,
      deadline: deadline ?? this.deadline,
      priority: priority ?? this.priority,
      isRecurring: isRecurring ?? this.isRecurring,
      createdDate: createdDate ?? this.createdDate,
      emoji: emoji ?? this.emoji,
      color: color ?? this.color,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'targetAmount': targetAmount,
      'currentAmount': currentAmount,
      'deadline': deadline?.toIso8601String(),
      'priority': priority,
      'isRecurring': isRecurring ? 1 : 0,
      'createdDate': createdDate.toIso8601String(),
      'emoji': emoji,
      'color': color,
    };
  }

  factory SavingsGoal.fromMap(Map<String, dynamic> map) {
    return SavingsGoal(
      id: map['id'] as String,
      name: map['name'] as String,
      targetAmount: (map['targetAmount'] as num).toDouble(),
      currentAmount: (map['currentAmount'] as num?)?.toDouble() ?? 0.0,
      deadline: map['deadline'] != null ? DateTime.parse(map['deadline'] as String) : null,
      priority: map['priority'] as int? ?? 0,
      isRecurring: (map['isRecurring'] as int?) == 1,
      createdDate: DateTime.parse(map['createdDate'] as String),
      emoji: map['emoji'] as String?,
      color: map['color'] as int? ?? 0xFF0A8754,
    );
  }
}
