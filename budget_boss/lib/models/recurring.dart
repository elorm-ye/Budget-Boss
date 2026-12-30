import 'transaction.dart';

/// Calendar dates, not 24-hour intervals: weekly and month/year schedules
/// remain on the chosen local date even across daylight-saving transitions.
DateTime recurringDate(DateTime value) =>
    DateTime(value.year, value.month, value.day);

String recurringDateKey(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

DateTime recurringDateFromKey(String value) {
  final parsed = DateTime.parse(value);
  return recurringDate(parsed);
}

int? parseRecurringAmount(String value) {
  final match = RegExp(r'^([0-9]+)(?:\.([0-9]{1,2}))?$').firstMatch(value.trim());
  if (match == null) return null;
  final units = int.tryParse(match.group(1)!);
  if (units == null || units > 9999999999) return null;
  final minor = units * 100 + int.parse((match.group(2) ?? '').padRight(2, '0'));
  return minor > 0 ? minor : null;
}

enum RecurringFrequency {
  daily,
  weekly,
  monthly,
  yearly;

  String get label => switch (this) {
    daily => 'Daily',
    weekly => 'Weekly',
    monthly => 'Monthly',
    yearly => 'Yearly',
  };
}

/// The original first due date is an anchor. Calculating each month from the
/// anchor (rather than the previous occurrence) preserves, for example, a
/// January 31 schedule on March 31 after February's shorter month.
class RecurringTemplate {
  final String id;
  final String title;
  final int amountMinor;
  final TransactionType type;
  final String categoryId;
  final String walletId;
  final RecurringFrequency frequency;
  final DateTime firstDueDate;
  final bool active;

  RecurringTemplate({
    required this.id,
    required this.title,
    required this.amountMinor,
    required this.type,
    required this.categoryId,
    required this.walletId,
    required this.frequency,
    required DateTime firstDueDate,
    this.active = true,
  }) : firstDueDate = recurringDate(firstDueDate) {
    if (id.isEmpty || title.trim().isEmpty || title.length > 100 ||
        amountMinor <= 0 || amountMinor > 999999999999 ||
        categoryId.isEmpty || walletId.isEmpty) {
      throw ArgumentError('Invalid recurring schedule');
    }
  }

  double get amount => amountMinor / 100;
  bool get isIncome => type == TransactionType.credit;

  DateTime dateAt(int index) {
    if (index < 0) throw ArgumentError('Invalid occurrence index');
    final anchor = firstDueDate;
    if (frequency == RecurringFrequency.daily ||
        frequency == RecurringFrequency.weekly) {
      return DateTime(
        anchor.year,
        anchor.month,
        anchor.day + index * (frequency == RecurringFrequency.weekly ? 7 : 1),
      );
    }
    final target = DateTime(
      anchor.year,
      anchor.month + index * (frequency == RecurringFrequency.yearly ? 12 : 1),
      1,
    );
    final lastDay = DateTime(target.year, target.month + 1, 0).day;
    return DateTime(
      target.year,
      target.month,
      anchor.day > lastDay ? lastDay : anchor.day,
    );
  }

  /// Index near a requested date without scanning the entire schedule.
  int firstIndexOnOrAfter(DateTime value) {
    final date = recurringDate(value);
    if (!date.isAfter(firstDueDate)) return 0;
    int index;
    if (frequency == RecurringFrequency.daily ||
        frequency == RecurringFrequency.weekly) {
      // Use UTC representations solely for calendar-day arithmetic, not for
      // storage or displaying the user's local dates.
      final days = DateTime.utc(date.year, date.month, date.day)
          .difference(DateTime.utc(
            firstDueDate.year, firstDueDate.month, firstDueDate.day,
          ))
          .inDays;
      index = days ~/ (frequency == RecurringFrequency.weekly ? 7 : 1);
    } else {
      final months = (date.year - firstDueDate.year) * 12 +
          date.month - firstDueDate.month;
      index = months ~/ (frequency == RecurringFrequency.yearly ? 12 : 1);
    }
    if (dateAt(index).isBefore(date)) index++;
    return index;
  }

  bool occursOn(DateTime value) {
    final date = recurringDate(value);
    return dateAt(firstIndexOnOrAfter(date)) == date;
  }

  Iterable<RecurringOccurrence> through(DateTime value) sync* {
    final until = recurringDate(value);
    for (var index = 0; ; index++) {
      final date = dateAt(index);
      if (date.isAfter(until)) return;
      yield RecurringOccurrence(this, date);
    }
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'title': title,
    'amountMinor': amountMinor,
    'type': type.name,
    'categoryId': categoryId,
    'walletId': walletId,
    'frequency': frequency.name,
    'firstDueDate': recurringDateKey(firstDueDate),
    'active': active ? 1 : 0,
  };

  factory RecurringTemplate.fromMap(Map<String, Object?> map) =>
      RecurringTemplate(
        id: map['id'] as String,
        title: map['title'] as String,
        amountMinor: map['amountMinor'] as int,
        type: TransactionType.values.byName(map['type'] as String),
        categoryId: map['categoryId'] as String,
        walletId: map['walletId'] as String,
        frequency: RecurringFrequency.values.byName(map['frequency'] as String),
        firstDueDate: recurringDateFromKey(map['firstDueDate'] as String),
        active: map['active'] == 1,
      );
}

class RecurringOccurrence {
  final RecurringTemplate template;
  final DateTime dueDate;

  RecurringOccurrence(this.template, DateTime dueDate)
      : dueDate = recurringDate(dueDate);

  /// Also the deterministic ID of any manual transaction produced by this
  /// occurrence. No duplicate transaction is possible on repeated submission.
  String get id => 'recurring:${template.id}:${recurringDateKey(dueDate)}';
}

enum RecurringResolutionKind { recorded, matched, skipped }

class RecurringResolution {
  final RecurringOccurrence occurrence;
  final RecurringResolutionKind kind;
  final String? transactionId;
  final DateTime resolvedAt;
  final bool transactionExists;
  final bool transactionValid;

  const RecurringResolution({
    required this.occurrence,
    required this.kind,
    required this.transactionId,
    required this.resolvedAt,
    this.transactionExists = true,
    this.transactionValid = true,
  });
}

class RecurringSchedule {
  final List<RecurringTemplate> templates;
  final List<RecurringOccurrence> due;
  final List<RecurringOccurrence> upcoming;
  final List<RecurringResolution> history;

  const RecurringSchedule({
    required this.templates,
    required this.due,
    required this.upcoming,
    required this.history,
  });
}

/// Cheap dashboard counts that do not materialize years of overdue dates.
class RecurringSummary {
  final int activeCount;
  final int dueCount;
  final int upcomingCount;

  const RecurringSummary({
    required this.activeCount,
    required this.dueCount,
    required this.upcomingCount,
  });
}
