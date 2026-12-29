import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'encrypted_database.dart';
import 'package:sqflite/sqflite.dart' hide Transaction;
import 'package:path/path.dart';
import 'package:uuid/uuid.dart';
import '../models/transaction.dart';
import '../models/wallet.dart';
import '../models/budget.dart';
import '../models/savings_goal.dart';
import '../models/category.dart';
import '../core/constants/category_constants.dart';

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  Database? _database;
  Future<Database>? _opening;
  final _uuid = const Uuid();

  Future<Database> get database async {
    if (_database != null) return _database!;
    final opening = _opening ??= _initDatabase();
    try {
      return _database = await opening;
    } finally {
      if (identical(_opening, opening)) _opening = null;
    }
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'budget_boss.db');

    return openWallet(path, _createTables, (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          // Preserve all existing transactions, budgets and goals. Older SMS
          // records have no reliable SIM identity and remain unidentified.
          await db.execute('ALTER TABLE transactions ADD COLUMN smsSubscriptionId INTEGER');
          await db.execute('CREATE INDEX IF NOT EXISTS idx_transactions_sms_sim ON transactions(provider, smsSubscriptionId, date)');
        }
        if (oldVersion < 3) {
          await db.execute('ALTER TABLE transactions ADD COLUMN assignedWalletId TEXT');
        }
        if (oldVersion < 4) await _createBalanceSnapshots(db);
      },
    );
  }

  Future<void> _createTables(Database db, int version) async {
    await db.execute('''
      CREATE TABLE categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        icon TEXT NOT NULL,
        color INTEGER NOT NULL,
        parentId TEXT,
        isCustom INTEGER DEFAULT 0,
        keywords TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE transactions (
        id TEXT PRIMARY KEY,
        amount REAL NOT NULL,
        type INTEGER NOT NULL,
        categoryId TEXT NOT NULL,
        merchant TEXT NOT NULL,
        date TEXT NOT NULL,
        balance REAL,
        provider INTEGER NOT NULL,
        rawSms TEXT,
        smsSubscriptionId INTEGER,
        assignedWalletId TEXT,
        notes TEXT,
        isManual INTEGER DEFAULT 0,
        categoryConfidence REAL DEFAULT 0.0,
        receiptPath TEXT,
        tags TEXT,
        FOREIGN KEY (categoryId) REFERENCES categories(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE budgets (
        id TEXT PRIMARY KEY,
        categoryId TEXT NOT NULL,
        amount REAL NOT NULL,
        period INTEGER NOT NULL,
        startDate TEXT NOT NULL,
        endDate TEXT NOT NULL,
        spent REAL DEFAULT 0.0,
        isActive INTEGER DEFAULT 1,
        FOREIGN KEY (categoryId) REFERENCES categories(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE savings_goals (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        targetAmount REAL NOT NULL,
        currentAmount REAL DEFAULT 0.0,
        deadline TEXT,
        priority INTEGER DEFAULT 0,
        isRecurring INTEGER DEFAULT 0,
        createdDate TEXT NOT NULL,
        emoji TEXT,
        color INTEGER DEFAULT 0xFF0A8754
      )
    ''');

    await db.execute('CREATE INDEX idx_transactions_date ON transactions(date)');
    await db.execute('CREATE INDEX idx_transactions_category ON transactions(categoryId)');
    await db.execute('CREATE INDEX idx_transactions_type ON transactions(type)');
    await db.execute('CREATE INDEX idx_transactions_sms_sim ON transactions(provider, smsSubscriptionId, date)');
    await db.execute('CREATE INDEX idx_budgets_category ON budgets(categoryId)');


    await _createBalanceSnapshots(db);
    await _seedCategories(db);
  }

  Future<void> _createBalanceSnapshots(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS wallet_balance_snapshots (
        walletId TEXT PRIMARY KEY,
        balance REAL NOT NULL,
        reportedAt INTEGER NOT NULL
      )
    ''');
  }

  Future<bool> saveBalanceSnapshot(WalletBalanceSnapshot snapshot) async {
    if (snapshot.wallet.provider == MomoProvider.unknown ||
        !snapshot.balance.isFinite || snapshot.balance < 0) return false;
    final db = await database;
    return db.transaction((txn) async {
      final existing = await txn.query('wallet_balance_snapshots',
          columns: ['reportedAt'], where: 'walletId = ?', whereArgs: [snapshot.wallet.id]);
      final date = snapshot.date.millisecondsSinceEpoch;
      if (existing.isNotEmpty && (existing.first['reportedAt'] as int) >= date) return false;
      await txn.insert('wallet_balance_snapshots', {
        'walletId': snapshot.wallet.id, 'balance': snapshot.balance, 'reportedAt': date,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return true;
    });
  }

  Future<List<WalletBalanceSnapshot>> getBalanceSnapshots() async {
    final db = await database;
    final rows = await db.query('wallet_balance_snapshots');
    final result = <WalletBalanceSnapshot>[];
    for (final row in rows) {
      final key = WalletKey.fromId(row['walletId'] as String);
      if (key == null) continue;
      result.add(WalletBalanceSnapshot(key, (row['balance'] as num).toDouble(),
        DateTime.fromMillisecondsSinceEpoch(row['reportedAt'] as int)));
    }
    return result;
  }

  Future<void> _seedCategories(Database db) async {
    for (int i = 0; i < CategoryConstants.defaultCategories.length; i++) {
      final cat = CategoryConstants.defaultCategories[i];
      await db.insert('categories', {
        'id': 'cat_${i + 1}',
        'name': cat['name'],
        'icon': cat['icon'],
        'color': cat['color'],
        'isCustom': 0,
        'keywords': (cat['keywords'] as List).join(','),
      });
    }
  }


  Future<List<Category>> getCategories() async {
    final db = await database;
    final maps = await db.query('categories', orderBy: 'name ASC');
    return maps.map((m) => Category.fromMap(m)).toList();
  }

  Future<Category?> getCategoryById(String id) async {
    final db = await database;
    final maps = await db.query('categories', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return Category.fromMap(maps.first);
  }

  Future<void> insertCategory(Category category) async {
    final db = await database;
    await db.insert('categories', category.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteCategory(String id) async {
    final db = await database;
    await db.delete('categories', where: 'id = ?', whereArgs: [id]);
  }


  static void _requirePositive(double amount) {
    if (!amount.isFinite || amount <= 0) {
      throw ArgumentError.value(amount, 'amount', 'Must be positive and finite');
    }
  }

  static String _fingerprint(String sms) {
    if (RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(sms)) return sms;
    return 'sha256:${sha256.convert(utf8.encode(sms))}';
  }

  static Map<String, dynamic> _stored(Transaction transaction) {
    final row = transaction.toMap();
    if (transaction.rawSms != null) row['rawSms'] = _fingerprint(transaction.rawSms!);
    return row;
  }

  /// Insert once and update budget totals in the same SQLite transaction.
  /// Distinct payments with the same wording at different times are retained.
  Future<bool> insertTransaction(Transaction transaction) async {
    _requirePositive(transaction.amount);
    final db = await database;
    return db.transaction((txn) async {
      final rawSms = transaction.rawSms;
      if (rawSms != null) {
        final date = transaction.date;
        final subscription = transaction.smsSubscriptionId;
        // Two known, different SIM subscriptions can receive identical text
        // at the same time. Keep distinct records. Match older records with
        // unknown SIM only conservatively to avoid duplicating past imports.
        final simClause = subscription == null ? '' :
            ' AND (smsSubscriptionId = ? OR smsSubscriptionId IS NULL)';
        final duplicates = await txn.query(
          'transactions', columns: ['rawSms'],
          where: 'rawSms IS NOT NULL AND provider = ? AND date >= ? AND date <= ?$simClause',
          whereArgs: [
            transaction.provider.index,
            date.subtract(const Duration(minutes: 2)).toIso8601String(),
            date.add(const Duration(minutes: 2)).toIso8601String(),
            if (subscription != null) subscription,
          ],
        );
        final digest = _fingerprint(rawSms);
        if (duplicates.any((row) => _fingerprint(row['rawSms'] as String) == digest)) return false;
      }
      final existing = await txn.query('transactions', columns: ['id'],
          where: 'id = ?', whereArgs: [transaction.id], limit: 1);
      if (existing.isNotEmpty) return false;
      await txn.insert('transactions', _stored(transaction));
      await _recalculate(txn);
      return true;
    });
  }

  Future<void> insertTransactions(List<Transaction> transactions) async {
    for (final transaction in transactions) {
      await insertTransaction(transaction);
    }
  }

  Future<List<Transaction>> getTransactions({
    int? limit,
    int? offset,
    String? categoryId,
    TransactionType? type,
    DateTime? startDate,
    DateTime? endDate,
    String? searchQuery,
  }) async {
    final db = await database;
    String where = '1=1';
    List<dynamic> args = [];

    if (categoryId != null) {
      where += ' AND categoryId = ?';
      args.add(categoryId);
    }
    if (type != null) {
      where += ' AND type = ?';
      args.add(type.index);
    }
    if (startDate != null) {
      where += ' AND date >= ?';
      args.add(startDate.toIso8601String());
    }
    if (endDate != null) {
      where += ' AND date <= ?';
      args.add(endDate.toIso8601String());
    }
    if (searchQuery != null && searchQuery.isNotEmpty) {
      where += ' AND (merchant LIKE ? OR notes LIKE ?)';
      args.addAll(['%$searchQuery%', '%$searchQuery%']);
    }

    final maps = await db.query(
      'transactions',
      where: where,
      whereArgs: args,
      orderBy: 'date DESC',
      limit: limit,
      offset: offset,
    );
    return maps.map((m) => Transaction.fromMap(m)).toList();
  }

  Future<Transaction?> getTransactionById(String id) async {
    final db = await database;
    final maps = await db.query('transactions', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return Transaction.fromMap(maps.first);
  }

  Future<void> updateTransaction(Transaction transaction) async {
    _requirePositive(transaction.amount);
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('transactions', _stored(transaction),
          where: 'id = ?', whereArgs: [transaction.id]);
      await _recalculate(txn);
    });
  }

  Future<void> deleteTransaction(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('transactions', where: 'id = ?', whereArgs: [id]);
      await _recalculate(txn);
    });
  }

  Future<int> getTransactionCount() async {
    final db = await database;
    final result = await db.rawQuery('SELECT COUNT(*) as count FROM transactions');
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<double> getTotalSpending({DateTime? startDate, DateTime? endDate}) async {
    final db = await database;
    String where = 'type = ${TransactionType.debit.index}';
    List<dynamic> args = [];

    if (startDate != null) {
      where += ' AND date >= ?';
      args.add(startDate.toIso8601String());
    }
    if (endDate != null) {
      where += ' AND date <= ?';
      args.add(endDate.toIso8601String());
    }

    final result = await db.rawQuery(
      'SELECT COALESCE(ROUND(SUM(amount), 2), 0) as total FROM transactions WHERE $where',
      args,
    );
    return (result.first['total'] as num).toDouble();
  }

  Future<double> getTotalIncome({DateTime? startDate, DateTime? endDate}) async {
    final db = await database;
    String where = 'type = ${TransactionType.credit.index}';
    List<dynamic> args = [];

    if (startDate != null) {
      where += ' AND date >= ?';
      args.add(startDate.toIso8601String());
    }
    if (endDate != null) {
      where += ' AND date <= ?';
      args.add(endDate.toIso8601String());
    }

    final result = await db.rawQuery(
      'SELECT COALESCE(ROUND(SUM(amount), 2), 0) as total FROM transactions WHERE $where',
      args,
    );
    return (result.first['total'] as num).toDouble();
  }

  Future<Map<String, double>> getSpendingByCategory({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final db = await database;
    String where = 'type = ${TransactionType.debit.index}';
    List<dynamic> args = [];

    if (startDate != null) {
      where += ' AND date >= ?';
      args.add(startDate.toIso8601String());
    }
    if (endDate != null) {
      where += ' AND date <= ?';
      args.add(endDate.toIso8601String());
    }

    final result = await db.rawQuery(
      '''SELECT categoryId, ROUND(SUM(amount), 2) as total
         FROM transactions WHERE $where
         GROUP BY categoryId ORDER BY total DESC''',
      args,
    );

    return Map.fromEntries(
      result.map((r) => MapEntry(
        r['categoryId'] as String,
        (r['total'] as num).toDouble(),
      )),
    );
  }

  Future<List<Map<String, dynamic>>> getDailySpending({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final db = await database;
    final result = await db.rawQuery(
      '''SELECT DATE(date) as day, ROUND(SUM(amount), 2) as total
         FROM transactions
         WHERE type = ${TransactionType.debit.index}
           AND date >= ? AND date <= ?
         GROUP BY DATE(date) ORDER BY day ASC''',
      [startDate.toIso8601String(), endDate.toIso8601String()],
    );
    return result;
  }

  Future<List<Map<String, dynamic>>> getTopMerchants({
    int limit = 5,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final db = await database;
    String where = 'type = ${TransactionType.debit.index}';
    List<dynamic> args = [];

    if (startDate != null) {
      where += ' AND date >= ?';
      args.add(startDate.toIso8601String());
    }
    if (endDate != null) {
      where += ' AND date <= ?';
      args.add(endDate.toIso8601String());
    }

    final result = await db.rawQuery(
      '''SELECT merchant, ROUND(SUM(amount), 2) as total, COUNT(*) as count
         FROM transactions WHERE $where
         GROUP BY merchant ORDER BY total DESC LIMIT ?''',
      [...args, limit],
    );
    return result;
  }

  Future<double?> getLastKnownBalance() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT balance FROM transactions WHERE balance IS NOT NULL ORDER BY date DESC LIMIT 1',
    );
    if (result.isEmpty) return null;
    return (result.first['balance'] as num?)?.toDouble();
  }


  Future<void> insertBudget(Budget budget) async {
    _requirePositive(budget.amount);
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('budgets', budget.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await _recalculate(txn);
    });
  }

  Future<List<Budget>> getBudgets({bool activeOnly = false}) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    final maps = await db.query('budgets',
        where: activeOnly ? 'isActive = 1 AND startDate <= ? AND endDate >= ?' : null,
        whereArgs: activeOnly ? [now, now] : null,
        orderBy: 'startDate DESC');
    return maps.map((m) => Budget.fromMap(m)).toList();
  }

  Future<void> updateBudget(Budget budget) async {
    _requirePositive(budget.amount);
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('budgets', budget.toMap(),
          where: 'id = ?', whereArgs: [budget.id]);
      await _recalculate(txn);
    });
  }

  Future<void> deleteBudget(String id) async {
    final db = await database;
    await db.delete('budgets', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> recalculateBudgetSpending() async {
    final db = await database;
    await db.transaction(_recalculate);
  }

  Future<void> _recalculate(DatabaseExecutor db) async {
    await db.rawUpdate("""
      UPDATE budgets
      SET spent = COALESCE((
        SELECT ROUND(SUM(transactions.amount), 2)
        FROM transactions
        WHERE transactions.categoryId = budgets.categoryId
          AND transactions.type = ?
          AND transactions.date >= budgets.startDate
          AND transactions.date <= budgets.endDate
      ), 0)
      """, [TransactionType.debit.index]);
  }

  Future<void> insertSavingsGoal(SavingsGoal goal) async {
    _requirePositive(goal.targetAmount);
    final db = await database;
    await db.insert('savings_goals', goal.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<SavingsGoal>> getSavingsGoals() async {
    final db = await database;
    final maps = await db.query('savings_goals', orderBy: 'priority DESC, createdDate DESC');
    return maps.map((m) => SavingsGoal.fromMap(m)).toList();
  }

  Future<void> updateSavingsGoal(SavingsGoal goal) async {
    _requirePositive(goal.targetAmount);
    final db = await database;
    await db.update('savings_goals', goal.toMap(),
        where: 'id = ?', whereArgs: [goal.id]);
  }

  Future<void> deleteSavingsGoal(String id) async {
    final db = await database;
    await db.delete('savings_goals', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> addToSavingsGoal(String goalId, double amount) async {
    _requirePositive(amount);
    final db = await database;
    await db.rawUpdate(
      'UPDATE savings_goals SET currentAmount = ROUND(currentAmount + ?, 2) WHERE id = ?',
      [amount, goalId],
    );
  }



  String generateId() => _uuid.v4();

  Future<void> close() async {
    final db = await database;
    await db.close();
    _database = null;
  }
}
