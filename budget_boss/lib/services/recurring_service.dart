import 'package:sqflite/sqflite.dart' hide Transaction;

import '../models/recurring.dart';
import '../models/transaction.dart';
import '../models/wallet.dart';
import 'database_service.dart';

/// Schedules and links live in the same encrypted database as financial data.
/// Creating/reading a schedule never inserts a financial transaction.
class RecurringService {
  static final instance = RecurringService();
  final DatabaseService _db = DatabaseService();

  RecurringService();

  Future<Database> _open() async {
    final db = await _db.database;
    // Additive, idempotent initialization supports old installations and both
    // foreground/background database connections without a second key/store.
    await db.transaction((tx) async {
      await tx.execute('''
        CREATE TABLE IF NOT EXISTS recurring_templates (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          amountMinor INTEGER NOT NULL CHECK(amountMinor > 0),
          type TEXT NOT NULL,
          categoryId TEXT NOT NULL,
          walletId TEXT NOT NULL,
          frequency TEXT NOT NULL,
          firstDueDate TEXT NOT NULL,
          active INTEGER NOT NULL DEFAULT 1
        )
      ''');
      await tx.execute('''
        CREATE TABLE IF NOT EXISTS recurring_resolutions (
          occurrenceId TEXT PRIMARY KEY,
          templateId TEXT NOT NULL,
          dueDate TEXT NOT NULL,
          kind TEXT NOT NULL,
          transactionId TEXT UNIQUE,
          resolvedAt TEXT NOT NULL
        )
      ''');
      await tx.execute('''
        CREATE INDEX IF NOT EXISTS idx_recurring_resolutions_template
        ON recurring_resolutions(templateId, dueDate)
      ''');
    });
    return db;
  }

  Future<List<RecurringTemplate>> _templates(DatabaseExecutor db) async =>
      (await db.query('recurring_templates', orderBy: 'active DESC, title COLLATE NOCASE'))
          .map(RecurringTemplate.fromMap)
          .toList();

  Future<List<RecurringTemplate>> listTemplates() async =>
      _templates(await _open());

  Future<void> _checkTemplate(DatabaseExecutor db, RecurringTemplate template) async {
    if (!template.active ||
        template.firstDueDate.isBefore(DateTime(2000)) ||
        template.firstDueDate.isAfter(DateTime(2100))) {
      throw ArgumentError('Invalid recurring schedule');
    }
    final categories = await db.query(
      'categories', columns: ['id'], where: 'id = ?',
      whereArgs: [template.categoryId], limit: 1,
    );
    if (categories.isEmpty) throw StateError('Choose an available category.');
    if (WalletKey.fromId(template.walletId) == null) {
      throw StateError('Choose an available wallet.');
    }
    if (template.walletId.startsWith('custom:')) {
      final accounts = await db.query(
        'custom_accounts', columns: ['id'],
        where: 'id = ? AND archived = 0',
        whereArgs: [template.walletId.substring('custom:'.length)], limit: 1,
      );
      if (accounts.isEmpty) throw StateError('Choose an active account.');
    }
  }

  Future<void> addTemplate(RecurringTemplate template) async {
    final db = await _open();
    await db.transaction((tx) async {
      await _checkTemplate(tx, template);
      await tx.insert('recurring_templates', template.toMap());
    });
  }

  /// A replacement starts a new schedule. Resolutions and transactions from
  /// the old schedule remain untouched rather than being relabelled.
  Future<void> replaceTemplate(String oldId, RecurringTemplate replacement) async {
    final db = await _open();
    await db.transaction((tx) async {
      await _checkTemplate(tx, replacement);
      final changed = await tx.update(
        'recurring_templates', {'active': 0},
        where: 'id = ? AND active = 1', whereArgs: [oldId],
      );
      if (changed != 1) throw StateError('Schedule is no longer active.');
      await tx.insert('recurring_templates', replacement.toMap());
    });
  }

  Future<void> archiveTemplate(String id) async {
    final db = await _open();
    await db.update(
      'recurring_templates', {'active': 0}, where: 'id = ?', whereArgs: [id],
    );
  }

  /// Count reminders by calendar arithmetic. The dashboard may refresh often,
  /// so it must not allocate the complete historical backlog.
  Future<RecurringSummary> summary({DateTime? now, int horizonDays = 30}) async {
    if (horizonDays < 0 || horizonDays > 366) {
      throw ArgumentError('Choose a forecast window of up to one year.');
    }
    final today = recurringDate(now ?? DateTime.now());
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final afterHorizon = DateTime(today.year, today.month, today.day + horizonDays + 1);
    final db = await _open();
    return db.transaction((tx) async {
      final active = (await _templates(tx)).where((t) => t.active).toList();
      final byId = {for (final template in active) template.id: template};
      var due = 0;
      var upcoming = 0;
      for (final template in active) {
        final past = template.firstIndexOnOrAfter(tomorrow);
        due += past;
        upcoming += template.firstIndexOnOrAfter(afterHorizon) - past;
      }
      final resolved = await tx.query(
        'recurring_resolutions',
        columns: ['templateId', 'dueDate'],
        where: 'dueDate < ?', whereArgs: [recurringDateKey(afterHorizon)],
      );
      for (final row in resolved) {
        final template = byId[row['templateId']];
        if (template == null) continue;
        final date = recurringDateFromKey(row['dueDate'] as String);
        if (!template.occursOn(date)) continue;
        if (date.isBefore(tomorrow)) {
          due--;
        } else {
          upcoming--;
        }
      }
      return RecurringSummary(
        activeCount: active.length, dueCount: due, upcomingCount: upcoming,
      );
    });
  }

  Future<RecurringSchedule> schedule({DateTime? now, int horizonDays = 30}) async {
    if (horizonDays < 0 || horizonDays > 366) {
      throw ArgumentError('Choose a forecast window of up to one year.');
    }
    final today = recurringDate(now ?? DateTime.now());
    final horizon = DateTime(today.year, today.month, today.day + horizonDays);
    final db = await _open();
    return db.transaction((tx) async {
      final templates = await _templates(tx);
      final byId = {for (final template in templates) template.id: template};
      final rows = await tx.rawQuery('''
        SELECT r.*, CASE WHEN r.transactionId IS NULL OR t.id IS NOT NULL
          THEN 1 ELSE 0 END AS transactionExists
        FROM recurring_resolutions r LEFT JOIN transactions t ON t.id = r.transactionId
        ORDER BY r.resolvedAt DESC
      ''');
      final linkedRows = await tx.rawQuery('''
        SELECT t.* FROM transactions t
        INNER JOIN recurring_resolutions r ON r.transactionId = t.id
      ''');
      final linked = {
        for (final row in linkedRows)
          row['id'] as String: Transaction.fromMap(row),
      };
      final resolvedIds = <String>{};
      final history = <RecurringResolution>[];
      for (final row in rows) {
        final template = byId[row['templateId']];
        if (template == null) continue;
        resolvedIds.add(row['occurrenceId'] as String);
        history.add(_resolution(template, row,
          transaction: linked[row['transactionId']]));
      }
      final due = <RecurringOccurrence>[];
      final upcoming = <RecurringOccurrence>[];
      for (final template in templates.where((t) => t.active)) {
        for (final occurrence in template.through(horizon)) {
          if (resolvedIds.contains(occurrence.id)) continue;
          (occurrence.dueDate.isAfter(today) ? upcoming : due).add(occurrence);
        }
      }
      int compare(RecurringOccurrence a, RecurringOccurrence b) {
        final date = a.dueDate.compareTo(b.dueDate);
        return date == 0 ? a.template.title.compareTo(b.template.title) : date;
      }
      return RecurringSchedule(
        templates: List.unmodifiable(templates),
        due: List.unmodifiable(due..sort(compare)),
        upcoming: List.unmodifiable(upcoming..sort(compare)),
        history: List.unmodifiable(history),
      );
    });
  }

  RecurringResolution _resolution(
    RecurringTemplate template, Map<String, Object?> row, {Transaction? transaction},
  ) {
    final occurrence = RecurringOccurrence(
      template, recurringDateFromKey(row['dueDate'] as String),
    );
    final kind = RecurringResolutionKind.values.byName(row['kind'] as String);
    return RecurringResolution(
      occurrence: occurrence,
      kind: kind,
      transactionId: row['transactionId'] as String?,
      resolvedAt: DateTime.parse(row['resolvedAt'] as String),
      transactionExists: row['transactionExists'] != 0,
      transactionValid: transaction == null || _compatible(template, transaction) &&
          (kind != RecurringResolutionKind.matched ||
           _nearDate(transaction, occurrence.dueDate)),
    );
  }

  Future<Transaction?> _linkedTransaction(DatabaseExecutor db, Object? id) async {
    if (id == null) return null;
    final rows = await db.query('transactions', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Transaction.fromMap(rows.single);
  }


  Future<RecurringTemplate> _currentTemplate(
    DatabaseExecutor db, RecurringOccurrence occurrence,
  ) async {
    final rows = await db.query(
      'recurring_templates', where: 'id = ?',
      whereArgs: [occurrence.template.id], limit: 1,
    );
    if (rows.isEmpty) throw StateError('Schedule is unavailable.');
    final template = RecurringTemplate.fromMap(rows.single);
    if (!template.active || !template.occursOn(occurrence.dueDate)) {
      throw StateError('Schedule is no longer active for this date.');
    }
    return template;
  }

  Future<Map<String, Object?>?> _existingResolution(
    DatabaseExecutor db, String occurrenceId,
  ) async {
    final rows = await db.rawQuery('''
      SELECT r.*, CASE WHEN r.transactionId IS NULL OR t.id IS NOT NULL
        THEN 1 ELSE 0 END AS transactionExists
      FROM recurring_resolutions r LEFT JOIN transactions t ON t.id = r.transactionId
      WHERE r.occurrenceId = ? LIMIT 1
    ''', [occurrenceId]);
    return rows.isEmpty ? null : rows.single;
  }

  Future<RecurringResolution> _saveResolution(
    DatabaseExecutor db, RecurringOccurrence occurrence,
    RecurringResolutionKind kind, String? transactionId, DateTime now,
  ) async {
    final row = <String, Object?>{
      'occurrenceId': occurrence.id,
      'templateId': occurrence.template.id,
      'dueDate': recurringDateKey(occurrence.dueDate),
      'kind': kind.name,
      'transactionId': transactionId,
      'resolvedAt': now.toIso8601String(),
    };
    await db.insert('recurring_resolutions', row);
    return _resolution(occurrence.template, row);
  }

  /// For MoMo schedules an actual imported (or previously entered) transaction
  /// must be matched. Never synthesize another payment in the same SMS wallet.
  bool canRecordManually(RecurringTemplate template) =>
      WalletKey.fromId(template.walletId)?.provider == MomoProvider.unknown;

  bool _walletMatches(RecurringTemplate template, Transaction transaction) {
    final expected = WalletKey.fromId(template.walletId);
    final actual = WalletKey.forTransaction(transaction);
    return expected != null &&
        (actual == expected ||
         (expected.carrierView && actual.provider == expected.provider));
  }

  bool _compatible(RecurringTemplate template, Transaction transaction) =>
      transaction.type == template.type &&
      transaction.kind == TransactionKind.ordinary &&
      _walletMatches(template, transaction);

  bool _nearDate(Transaction transaction, DateTime nearby) {
    final date = recurringDate(transaction.date);
    final start = DateTime(nearby.year, nearby.month, nearby.day - 7);
    final end = DateTime(nearby.year, nearby.month, nearby.day + 7);
    return !date.isBefore(start) && !date.isAfter(end);
  }

  bool _eligible(
    RecurringTemplate template, Transaction transaction, DateTime nearby,
  ) => _compatible(template, transaction) && _nearDate(transaction, nearby);

  Future<List<Transaction>> _candidates(
    DatabaseExecutor db, RecurringTemplate template, DateTime nearby,
  ) async {
    final start = DateTime(nearby.year, nearby.month, nearby.day - 7);
    final end = DateTime(nearby.year, nearby.month, nearby.day + 8);
    final rows = await db.rawQuery('''
      SELECT t.* FROM transactions t
      WHERE t.date >= ? AND t.date < ?
        AND NOT EXISTS (
          SELECT 1 FROM recurring_resolutions r WHERE r.transactionId = t.id
        )
      ORDER BY t.date DESC
    ''', [start.toIso8601String(), end.toIso8601String()]);
    final matches = rows.map(Transaction.fromMap)
        .where((t) => _eligible(template, t, nearby))
        .toList();
    // Exact expected amount first; variable bills can be matched as well.
    matches.sort((a, b) {
      final amountA = ((a.amount * 100).round() - template.amountMinor).abs();
      final amountB = ((b.amount * 100).round() - template.amountMinor).abs();
      final amount = amountA.compareTo(amountB);
      if (amount != 0) return amount;
      return a.date.difference(nearby).inSeconds.abs()
          .compareTo(b.date.difference(nearby).inSeconds.abs());
    });
    return matches;
  }

  /// Suggestions are never automatically accepted. A person chooses the actual
  /// transaction; no existing amount, category, or wallet is overwritten.
  Future<List<Transaction>> matchCandidates(
    RecurringOccurrence occurrence,
  ) async {
    final db = await _open();
    return db.transaction((tx) async {
      final template = await _currentTemplate(tx, occurrence);
      return _candidates(tx, template, occurrence.dueDate);
    });
  }

  Future<RecurringResolution> match(
    RecurringOccurrence occurrence, String transactionId, {DateTime? now},
  ) async {
    final db = await _open();
    return db.transaction((tx) async {
      final template = await _currentTemplate(tx, occurrence);
      final current = RecurringOccurrence(template, occurrence.dueDate);
      final existing = await _existingResolution(tx, current.id);
      if (existing != null) {
        if (existing['kind'] == RecurringResolutionKind.matched.name &&
            existing['transactionId'] == transactionId) {
          final linked = await _linkedTransaction(tx, transactionId);
          if (linked != null && _eligible(template, linked, current.dueDate)) {
            return _resolution(template, existing, transaction: linked);
          }
        }
        throw StateError('This occurrence is already handled.');
      }
      final candidates = await _candidates(tx, template, current.dueDate);
      if (!candidates.any((t) => t.id == transactionId)) {
        throw StateError('That transaction cannot be matched to this schedule.');
      }
      return _saveResolution(
        tx, current, RecurringResolutionKind.matched, transactionId,
        now ?? DateTime.now(),
      );
    });
  }

  /// Records a payment/income only when the user confirms that it happened.
  /// An occurrence and its deterministic transaction are committed together,
  /// including budget recalculation, so retries cannot double-post.
  Future<RecurringResolution> record(
    RecurringOccurrence occurrence, {
    required int actualAmountMinor,
    required DateTime actualDate,
    bool allowSeparateExisting = false,
    DateTime? now,
  }) async {
    final clock = now ?? DateTime.now();
    final paid = recurringDate(actualDate);
    if (paid.isAfter(recurringDate(clock)) ||
        actualAmountMinor <= 0 || actualAmountMinor > 999999999999) {
      throw ArgumentError('Enter an actual positive amount and payment date.');
    }
    final db = await _open();
    return db.transaction((tx) async {
      final template = await _currentTemplate(tx, occurrence);
      final current = RecurringOccurrence(template, occurrence.dueDate);
      final existing = await _existingResolution(tx, current.id);
      if (existing != null) {
        if (existing['kind'] == RecurringResolutionKind.recorded.name &&
            existing['transactionExists'] == 1) {
          final linked = await _linkedTransaction(tx, existing['transactionId']);
          if (linked != null && _compatible(template, linked)) {
            return _resolution(template, existing, transaction: linked);
          }
        }
        throw StateError('This occurrence is already handled.');
      }
      if (!canRecordManually(template)) {
        throw StateError('Import or match the actual MoMo transaction instead.');
      }
      await _checkTemplate(tx, template);
      final candidates = await _candidates(tx, template, paid);
      if (!allowSeparateExisting &&
          candidates.any((t) => (t.amount * 100).round() == actualAmountMinor)) {
        throw const RecurringDuplicateWarning();
      }
      final inserted = await _db.insertTransactionInExecutor(
        tx,
        Transaction(
          id: current.id,
          amount: actualAmountMinor / 100,
          type: template.type,
          categoryId: template.categoryId,
          merchant: template.title,
          date: paid,
          assignedWalletId: template.walletId,
          notes: 'Recurring schedule • Due ${recurringDateKey(current.dueDate)}',
          isManual: true,
        ),
      );
      if (!inserted) throw StateError('This recurring record is already present.');
      return _saveResolution(
        tx, current, RecurringResolutionKind.recorded, current.id, clock,
      );
    });
  }

  Future<RecurringResolution> skip(RecurringOccurrence occurrence, {DateTime? now}) async {
    final db = await _open();
    return db.transaction((tx) async {
      final template = await _currentTemplate(tx, occurrence);
      final current = RecurringOccurrence(template, occurrence.dueDate);
      final existing = await _existingResolution(tx, current.id);
      if (existing != null) {
        if (existing['kind'] == RecurringResolutionKind.skipped.name) {
          return _resolution(template, existing);
        }
        throw StateError('This occurrence is already handled.');
      }
      return _saveResolution(
        tx, current, RecurringResolutionKind.skipped, null, now ?? DateTime.now(),
      );
    });
  }

  /// Correct an accidental skip/match, or reopen a manually recorded
  /// occurrence if its transaction was subsequently deleted. Transactions
  /// themselves are never erased by a scheduling action.
  Future<void> reopen(RecurringResolution resolution) async {
    final db = await _open();
    await db.transaction((tx) async {
      final current = resolution.occurrence;
      await _currentTemplate(tx, current);
      final existing = await _existingResolution(tx, current.id);
      if (existing == null) return;
      if (existing['kind'] == RecurringResolutionKind.recorded.name &&
          existing['transactionExists'] == 1) {
        throw StateError('Edit or delete the recorded transaction in Activity first.');
      }
      await tx.delete('recurring_resolutions',
        where: 'occurrenceId = ?', whereArgs: [current.id]);
    });
  }
}

class RecurringDuplicateWarning implements Exception {
  const RecurringDuplicateWarning();
}
