import 'package:sqflite/sqflite.dart' hide Transaction;
import 'package:path/path.dart';
import 'package:uuid/uuid.dart';
import '../models/transaction.dart';
import '../models/budget.dart';
import '../models/savings_goal.dart';
import '../models/category.dart';
import '../core/constants/category_constants.dart';

/// Local SQLite database service — offline-first data persistence
class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  Database? _database;
  final _uuid = const Uuid();

  Future<Database> get database async {
    _database ??= await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'budget_boss.db');

    return await openDatabase(
      path,
      version: 1,
      onCreate: _createTables,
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

    // Create indexes for performance
    await db.execute('CREATE INDEX idx_transactions_date ON transactions(date)');
    await db.execute('CREATE INDEX idx_transactions_category ON transactions(categoryId)');
    await db.execute('CREATE INDEX idx_transactions_type ON transactions(type)');
    await db.execute('CREATE INDEX idx_budgets_category ON budgets(categoryId)');

    // Seed default categories
    await _seedCategories(db);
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

  //  CATEGORY OPERATIONS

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

  // ═══════════════════════════════════════════
  //  TRANSACTION OPERATIONS
  // ═══════════════════════════════════════════

  Future<void> insertTransaction(Transaction transaction) async {
    final db = await database;
    await db.insert('transactions', transaction.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> insertTransactions(List<Transaction> transactions) async {
    final db = await database;
    final batch = db.batch();
    for (final t in transactions) {
      batch.insert('transactions', t.toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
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
    final db = await database;
    await db.update('transactions', transaction.toMap(),
        where: 'id = ?', whereArgs: [transaction.id]);
  }

  Future<void> deleteTransaction(String id) async {
    final db = await database;
    await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> getTransactionCount() async {
    final db = await database;
    final result = await db.rawQuery('SELECT COUNT(*) as count FROM transactions');
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// Check for duplicate SMS to avoid re-importing
  Future<bool> isDuplicate(String rawSms) async {
    final db = await database;
    final result = await db.query(
      'transactions',
      where: 'rawSms = ?',
      whereArgs: [rawSms],
      limit: 1,
    );
    return result.isNotEmpty;
  }

  // ═══════════════════════════════════════════
  //  ANALYTICS QUERIES
  // ═══════════════════════════════════════════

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
      'SELECT COALESCE(SUM(amount), 0) as total FROM transactions WHERE $where',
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
      'SELECT COALESCE(SUM(amount), 0) as total FROM transactions WHERE $where',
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
      '''SELECT categoryId, SUM(amount) as total 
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
      '''SELECT DATE(date) as day, SUM(amount) as total 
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
      '''SELECT merchant, SUM(amount) as total, COUNT(*) as count 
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

  // ═══════════════════════════════════════════
  //  BUDGET OPERATIONS
  // ═══════════════════════════════════════════

  Future<void> insertBudget(Budget budget) async {
    final db = await database;
    await db.insert('budgets', budget.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Budget>> getBudgets({bool activeOnly = false}) async {
    final db = await database;
    String? where = activeOnly ? 'isActive = 1' : null;
    final maps = await db.query('budgets', where: where, orderBy: 'startDate DESC');
    return maps.map((m) => Budget.fromMap(m)).toList();
  }

  Future<void> updateBudget(Budget budget) async {
    final db = await database;
    await db.update('budgets', budget.toMap(),
        where: 'id = ?', whereArgs: [budget.id]);
  }

  Future<void> deleteBudget(String id) async {
    final db = await database;
    await db.delete('budgets', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> updateBudgetSpending(String categoryId, double additionalSpent) async {
    final db = await database;
    await db.rawUpdate(
      '''UPDATE budgets SET spent = spent + ? 
         WHERE categoryId = ? AND isActive = 1''',
      [additionalSpent, categoryId],
    );
  }

  /// Recalculate budget spending from actual transactions
  Future<void> recalculateBudgetSpending() async {
    final db = await database;
    final budgets = await getBudgets(activeOnly: true);

    for (final budget in budgets) {
      final result = await db.rawQuery(
        '''SELECT COALESCE(SUM(amount), 0) as total 
           FROM transactions 
           WHERE categoryId = ? AND type = ${TransactionType.debit.index}
             AND date >= ? AND date <= ?''',
        [budget.categoryId, budget.startDate.toIso8601String(), budget.endDate.toIso8601String()],
      );
      final spent = (result.first['total'] as num).toDouble();
      await db.update('budgets', {'spent': spent},
          where: 'id = ?', whereArgs: [budget.id]);
    }
  }

  // ═══════════════════════════════════════════
  //  SAVINGS GOAL OPERATIONS
  // ═══════════════════════════════════════════

  Future<void> insertSavingsGoal(SavingsGoal goal) async {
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
    final db = await database;
    await db.update('savings_goals', goal.toMap(),
        where: 'id = ?', whereArgs: [goal.id]);
  }

  Future<void> deleteSavingsGoal(String id) async {
    final db = await database;
    await db.delete('savings_goals', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> addToSavingsGoal(String goalId, double amount) async {
    final db = await database;
    await db.rawUpdate(
      'UPDATE savings_goals SET currentAmount = currentAmount + ? WHERE id = ?',
      [amount, goalId],
    );
  }

  // ═══════════════════════════════════════════
  //  UTILITY
  // ═══════════════════════════════════════════

  String generateId() => _uuid.v4();

  Future<void> close() async {
    final db = await database;
    await db.close();
    _database = null;
  }
}
