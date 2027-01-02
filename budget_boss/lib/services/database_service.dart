import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'encrypted_database.dart';
import 'sms_parser_service.dart';
import 'package:sqflite/sqflite.dart' hide Transaction;
import 'package:path/path.dart';
import 'package:uuid/uuid.dart';
import '../models/transaction.dart';
import '../models/wallet.dart';
import '../models/custom_account.dart';
import '../models/reconciliation.dart';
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
        if (oldVersion < 5) {
          await upgradeFinanceSchema(db);
        }
        if (oldVersion < 6) await upgradeReceiptSchema(db);
        if (oldVersion < 7) await upgradeBalanceHistorySchema(db);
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
        smsReceiptKey TEXT,
        smsSubscriptionId INTEGER,
        assignedWalletId TEXT,
        notes TEXT,
        isManual INTEGER DEFAULT 0,
        categoryConfidence REAL DEFAULT 0.0,
        receiptPath TEXT,
        tags TEXT,
        kind INTEGER NOT NULL DEFAULT 0,
        feeAmount REAL NOT NULL DEFAULT 0,
        linkedTransactionId TEXT,
        impactCategoryId TEXT,
        impactMerchant TEXT,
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
    await upgradeBalanceHistorySchema(db);
    await _createFinanceTables(db);
    await _createReceiptIndexes(db);
    await _seedCategories(db);
  }

  /// v4 -> v5 is additive. All previous transactions remain ordinary with zero fees.
  /// Public for migration regression tests.
  static Future<void> upgradeFinanceSchema(DatabaseExecutor db) async {
    await db.execute('ALTER TABLE transactions ADD COLUMN kind INTEGER NOT NULL DEFAULT 0');
    await db.execute('ALTER TABLE transactions ADD COLUMN feeAmount REAL NOT NULL DEFAULT 0');
    await db.execute('ALTER TABLE transactions ADD COLUMN linkedTransactionId TEXT');
    await db.execute('ALTER TABLE transactions ADD COLUMN impactCategoryId TEXT');
    await db.execute('ALTER TABLE transactions ADD COLUMN impactMerchant TEXT');
    await _createFinanceTables(db);
  }

  static Future<void> _createReceiptIndexes(DatabaseExecutor db) async {
    await db.execute('CREATE INDEX IF NOT EXISTS idx_mtn_receipt_key ON transactions(provider, smsReceiptKey, smsSubscriptionId)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_sms_fingerprint ON transactions(provider, rawSms)');
  }

  /// Additive: existing IDs, categories, links and financial rows are retained.
  /// Raw legacy messages (before hashing was introduced) can be indexed now;
  /// hashed older receipts are recovered only by an exact inbox fingerprint.
  static Future<void> upgradeReceiptSchema(DatabaseExecutor db) async {
    await db.execute('ALTER TABLE transactions ADD COLUMN smsReceiptKey TEXT');
    await _createReceiptIndexes(db);
    final rows = await db.query('transactions', columns: ['id', 'rawSms'],
      where: 'provider = ? AND isManual = 0 AND rawSms IS NOT NULL AND rawSms NOT LIKE ?',
      whereArgs: [MomoProvider.mtn.index, 'sha256:%']);
    for (final row in rows) {
      final body = row['rawSms'] as String;
      final parsed = SmsParserService.instance.parseSms(body, 'MobileMoney');
      final key = parsed == null ? null : SmsParserService.mtnReceiptKey(body, parsed.type);
      if (key != null) {
        await db.update('transactions', {'smsReceiptKey': key},
          where: 'id = ?', whereArgs: [row['id']]);
      }
    }
  }

  // Never bind a different known subscription. If Android cannot identify a
  // SIM, retain the existing conservative unknown-SIM behavior.
  static String _receiptSimClause(int? subscription) => subscription == null
      ? '' : ' AND (smsSubscriptionId = ? OR smsSubscriptionId IS NULL)';

  static Future<void> _bindExistingMtnReceipt(
    DatabaseExecutor txn, String body, String key, int? subscription,
  ) async {
    await txn.update('transactions', {'smsReceiptKey': key},
      where: 'provider = ? AND isManual = 0 AND smsReceiptKey IS NULL AND '
          '(rawSms = ? OR rawSms = ?)${_receiptSimClause(subscription)}',
      whereArgs: [MomoProvider.mtn.index, _fingerprint(body), body,
        if (subscription != null) subscription]);
  }

  /// Before importing variants from an inbox, recover identities for existing
  /// records in one transaction. This covers an older hash-only receipt even
  /// when the promotional or reformatted copy appears first in the inbox.
  Future<void> indexExistingMtnReceipts(
    Iterable<(String, String, int?)> receipts,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final (body, key, subscription) in receipts) {
        await _bindExistingMtnReceipt(txn, body, key, subscription);
      }
    });
  }

  static Future<void> _createFinanceTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS custom_accounts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        type INTEGER NOT NULL,
        openingPesewas INTEGER NOT NULL,
        archived INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_transactions_link ON transactions(linkedTransactionId)');
    await db.insert('categories', {
      'id': Transaction.feeCategoryId, 'name': 'Fees', 'icon': 'account_balance_wallet',
      'color': 0xFF64748B, 'isCustom': 0, 'keywords': '',
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<List<CustomAccount>> getCustomAccounts() async {
    final db = await database;
    return (await db.query('custom_accounts', orderBy: 'archived, name COLLATE NOCASE'))
      .map(CustomAccount.fromMap).toList();
  }

  Future<void> saveCustomAccount(CustomAccount account) async {
    if (account.id.isEmpty || account.id.contains(':') || account.name.trim().isEmpty ||
        account.name.length > 80 || account.openingPesewas.abs() > 9000000000000) {
      throw ArgumentError('Invalid account');
    }
    final db = await database;
    await db.transaction((txn) async {
      final existing = await txn.query('custom_accounts', where: 'id = ?', whereArgs: [account.id]);
      if (existing.isEmpty) {
        await txn.insert('custom_accounts', account.toMap());
      } else {
        await txn.update('custom_accounts', account.toMap(), where: 'id = ?', whereArgs: [account.id]);
      }
    });
  }

  static Future<void> _validateCustomWallet(DatabaseExecutor txn, String? assignedWalletId) async {
    final key = WalletKey.fromId(assignedWalletId);
    if (key?.isCustom != true) return;
    final rows = await txn.query('custom_accounts', where: 'id = ? AND archived = 0',
      whereArgs: [key!.customAccountId]);
    if (rows.isEmpty) throw StateError('Choose an active account');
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

  /// Retain historical balance-only notices for month boundary reporting.
  /// The existing latest-snapshot table is preserved for current balances.
  static Future<void> upgradeBalanceHistorySchema(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS wallet_balance_history (
        walletId TEXT NOT NULL,
        balance REAL NOT NULL,
        reportedAt INTEGER NOT NULL,
        PRIMARY KEY(walletId, reportedAt)
      )
    ''');
    await db.execute('''
      INSERT OR IGNORE INTO wallet_balance_history(walletId, balance, reportedAt)
      SELECT walletId, balance, reportedAt FROM wallet_balance_snapshots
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
      final row = {'walletId': snapshot.wallet.id, 'balance': snapshot.balance, 'reportedAt': date};
      final known = await txn.query('wallet_balance_history', columns: ['walletId'],
          where: 'walletId = ? AND reportedAt = ?', whereArgs: [snapshot.wallet.id, date]);
      if (known.isEmpty) {
        await txn.insert('wallet_balance_history', row, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      if (existing.isNotEmpty && (existing.first['reportedAt'] as int) >= date) {
        return known.isEmpty;
      }
      await txn.insert('wallet_balance_snapshots', row, conflictAlgorithm: ConflictAlgorithm.replace);
      return true;
    });
  }

  Future<List<WalletBalanceSnapshot>> getBalanceSnapshots({bool includeHistory = false}) async {
    final db = await database;
    final rows = includeHistory
        ? await db.rawQuery('SELECT walletId, balance, reportedAt FROM wallet_balance_history UNION SELECT walletId, balance, reportedAt FROM wallet_balance_snapshots')
        : await db.query('wallet_balance_snapshots');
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
  static void _validateTransaction(Transaction transaction) {
    if (!TransferCandidate.isMoney(transaction.amount)) throw ArgumentError('Amount must be at least one pesewa');
    if (!TransferCandidate.isMoney(transaction.feeAmount, allowZero: true) ||
        (transaction.isCredit || transaction.kind == TransactionKind.fee) && transaction.feeAmount != 0.0 ||
        transaction.kind == TransactionKind.fee && !transaction.isDebit) {
      throw ArgumentError('Invalid transaction fee');
    }
  }

  Future<bool> insertTransaction(Transaction transaction) async {
    final db = await database;
    return db.transaction((txn) => insertTransactionInExecutor(txn, transaction));
  }

  /// Used by recurring payments to commit its occurrence and posted record
  /// atomically in the same encrypted SQLite transaction.
  Future<bool> insertTransactionInExecutor(DatabaseExecutor txn, Transaction transaction) async {
    _validateTransaction(transaction);
    if (transaction.linkedTransactionId != null || transaction.isAdjustment ||
        transaction.kind == TransactionKind.transfer ||
        transaction.impactCategoryId != null || transaction.impactMerchant != null) {
      throw StateError('Reconcile an existing transaction instead');
    }
    if (transaction.isManual) {
      await _validateCustomWallet(txn, transaction.assignedWalletId);
    }
      final rawSms = transaction.rawSms;
      final parsedMtn = rawSms != null && !transaction.isManual &&
          transaction.provider == MomoProvider.mtn
          ? SmsParserService.instance.parseSms(rawSms, 'MobileMoney') : null;
      final receiptKey = parsedMtn != null
          ? SmsParserService.mtnReceiptKey(parsedMtn.rawSms, parsedMtn.type) : null;
      if (receiptKey != null) {
        final subscription = transaction.smsSubscriptionId;
        await _bindExistingMtnReceipt(txn, parsedMtn!.rawSms, receiptKey, subscription);
        final existingReceipt = await txn.query('transactions', columns: ['id'],
          where: 'provider = ? AND isManual = 0 AND smsReceiptKey = ?${_receiptSimClause(subscription)}',
          whereArgs: [MomoProvider.mtn.index, receiptKey,
            if (subscription != null) subscription], limit: 1);
        if (existingReceipt.isNotEmpty) return false;
      }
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
      await txn.insert('transactions', {
        ..._stored(transaction),
        if (receiptKey != null) 'smsReceiptKey': receiptKey,
      });
      await _recalculate(txn);
      return true;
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

  static Future<Transaction?> _byId(DatabaseExecutor txn, String id) async {
    final rows = await txn.query('transactions', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Transaction.fromMap(rows.single);
  }

  static Future<bool> _hasLinks(DatabaseExecutor txn, Transaction t) async =>
    t.linkedTransactionId != null || (await txn.query('transactions',
      columns: ['id'], where: 'linkedTransactionId = ?', whereArgs: [t.id], limit: 1)).isNotEmpty;

  static const _cleared = <String,dynamic>{
    'kind': 0, 'linkedTransactionId': null, 'impactCategoryId': null, 'impactMerchant': null,
  };

  static Future<void> _unlink(DatabaseExecutor txn, String id) async {
    // A transfer's opposite leg points back; an original payment may have many
    // refunds. A refund alone points at its original, which remains unchanged.
    await txn.update('transactions', _cleared, where: 'id = ? OR linkedTransactionId = ?',
      whereArgs: [id, id]);
  }

  Future<void> updateTransaction(Transaction transaction) async {
    _validateTransaction(transaction);
    final db = await database;
    await db.transaction((txn) async {
      final old = await _byId(txn, transaction.id);
      if (old == null) throw StateError('Transaction no longer exists');
      if (old.kind != transaction.kind || old.linkedTransactionId != transaction.linkedTransactionId ||
          old.impactCategoryId != transaction.impactCategoryId || old.impactMerchant != transaction.impactMerchant) {
        throw StateError('Use reconciliation to change transaction kind');
      }
      if (old.isManual != transaction.isManual || old.provider != transaction.provider ||
          old.smsSubscriptionId != transaction.smsSubscriptionId) {
        throw StateError('Original wallet and SMS provenance cannot change');
      }
      final changedFinancial = old.amount != transaction.amount || old.type != transaction.type ||
        old.feeAmount != transaction.feeAmount || old.date != transaction.date ||
        old.categoryId != transaction.categoryId || old.merchant != transaction.merchant ||
        WalletKey.forTransaction(old) != WalletKey.forTransaction(transaction);
      if (changedFinancial && await _hasLinks(txn, old)) {
        throw StateError('Unlink the reconciliation before changing its details');
      }
      if (old.assignedWalletId != transaction.assignedWalletId) {
        if (!old.isManual) throw StateError('Imported wallet cannot be reassigned');
        await _validateCustomWallet(txn, transaction.assignedWalletId);
      }
      await txn.update('transactions', _stored(transaction), where: 'id = ?', whereArgs: [transaction.id]);
      await _recalculate(txn);
    });
  }

  Future<void> deleteTransaction(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      await _unlink(txn, id);
      await txn.delete('transactions', where: 'id = ?', whereArgs: [id]);
      await _recalculate(txn);
    });
  }

  /// Explicit confirmation is required by UI. Re-read both records inside the
  /// transaction, so a suggestion stale after import/edit cannot corrupt totals.
  Future<void> linkTransfer(String firstId, String secondId) async {
    final db = await database;
    await db.transaction((txn) async {
      final first = await _byId(txn, firstId), second = await _byId(txn, secondId);
      if (first == null || second == null) throw StateError('Transfer no longer available');
      final debit = first.isDebit ? first : second;
      final credit = first.isCredit ? first : second;
      if (!TransferCandidate.eligible(debit, credit) || await _hasLinks(txn, debit) || await _hasLinks(txn, credit)) {
        throw StateError('Transfer records must be unmatched opposite movements of the same amount in different accounts');
      }
      for (final (a,b) in [(debit,credit),(credit,debit)]) {
        await txn.update('transactions', {
          'kind': TransactionKind.transfer.index, 'linkedTransactionId': b.id,
        }, where: 'id = ?', whereArgs: [a.id]);
      }
      await _recalculate(txn);
    });
  }

  Future<void> createTransfer({
    required WalletKey from, required WalletKey to, required double amount,
    required String categoryId, required DateTime date, double fee = 0.0,
  }) async {
    if (!from.isCustom || !to.isCustom || !TransferCandidate.distinctWallets(from, to)) throw ArgumentError('Choose two different managed accounts');
    final firstId = generateId(), secondId = generateId();
    final debit = Transaction(id: firstId, amount: amount, type: TransactionType.debit,
      categoryId: categoryId, merchant: 'Own-account transfer', date: date, isManual: true,
      assignedWalletId: from.id, kind: TransactionKind.transfer, linkedTransactionId: secondId,
      feeAmount: fee);
    final credit = Transaction(id: secondId, amount: amount, type: TransactionType.credit,
      categoryId: categoryId, merchant: 'Own-account transfer', date: date, isManual: true,
      assignedWalletId: to.id, kind: TransactionKind.transfer, linkedTransactionId: firstId);
    _validateTransaction(debit);
    _validateTransaction(credit);
    final db = await database;
    await db.transaction((txn) async {
      await _validateCustomWallet(txn, from.id);
      await _validateCustomWallet(txn, to.id);
      await txn.insert('transactions', _stored(debit));
      await txn.insert('transactions', _stored(credit));
      await _recalculate(txn);
    });
  }

  Future<void> clearReconciliation(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      await _unlink(txn, id);
      await _recalculate(txn);
    });
  }

  /// Fee and pending affect reporting only; receipt amount/direction is unchanged.
  Future<void> classifyTransaction(String id, TransactionKind kind, {String? originalId}) async {
    if (kind == TransactionKind.transfer) throw StateError('Link two transfer records');
    final db = await database;
    await db.transaction((txn) async {
      final entry = await _byId(txn, id);
      if (entry == null) throw StateError('Transaction no longer exists');
      if (await _hasLinks(txn, entry)) {
        throw StateError('Unlink this transaction before reclassifying it');
      }
      final changes = <String,dynamic>{
        ..._cleared, 'kind': kind.index,
      };
      if (kind == TransactionKind.fee && (!entry.isDebit || entry.feeAmount != 0)) {
        throw StateError('A fee record must be an expense without a separate fee amount');
      }
      if (kind == TransactionKind.refund || kind == TransactionKind.reversal) {
        final original = originalId == null ? null : await _byId(txn, originalId);
        if (original == null || original.id == entry.id ||
            (original.kind != TransactionKind.ordinary && original.kind != TransactionKind.fee) ||
            !TransferCandidate.isMoney(entry.amount) || !TransferCandidate.isMoney(original.amount) ||
            original.linkedTransactionId != null || original.type == entry.type ||
            (kind == TransactionKind.refund && !entry.isCredit) ||
            original.date.isAfter(entry.date) ||
            WalletKey.forTransaction(original) != WalletKey.forTransaction(entry)) {
          throw StateError('Choose an earlier opposite transaction in the same wallet');
        }
        final existing = await txn.query('transactions', columns: ['amount'],
          where: 'linkedTransactionId = ? AND kind IN (?, ?)',
          whereArgs: [original.id, TransactionKind.refund.index, TransactionKind.reversal.index]);
        final total = existing.fold<int>((entry.amount * 100).round(),
          (sum, row) => sum + ((row['amount'] as num) * 100).round());
        if (total > (original.amount * 100).round()) throw StateError('Adjustment exceeds the original amount');
        changes.addAll({
          'linkedTransactionId': original.id,
          'impactCategoryId': original.reportCategoryId,
          'impactMerchant': original.merchant,
        });
      }
      await txn.update('transactions', changes, where: 'id = ?', whereArgs: [id]);
      await _recalculate(txn);
    });
  }

  Future<int> getTransactionCount() async {
    final db = await database;
    final result = await db.rawQuery('SELECT COUNT(*) as count FROM transactions');
    return Sqflite.firstIntValue(result) ?? 0;
  }

  // These SQL expressions mirror Transaction.incomeImpact / expenseImpact.
  static const _adjustments = 'kind IN (3, 4)';
  static const _incomeImpact = 'CASE WHEN $_adjustments AND type = 1 THEN -amount WHEN kind = 0 AND type = 0 THEN amount ELSE 0 END';
  static const _principalExpenseImpact = 'CASE WHEN $_adjustments AND type = 0 THEN -amount WHEN kind IN (0, 2) AND type = 1 THEN amount ELSE 0 END';
  static const _feeImpact = 'CASE WHEN kind <> 5 AND type = 1 THEN feeAmount ELSE 0 END';
  static const _expenseImpact = '($_principalExpenseImpact) + ($_feeImpact)';
  static const _reportCategory = "CASE WHEN kind = 2 THEN '${Transaction.feeCategoryId}' ELSE COALESCE(impactCategoryId, categoryId) END";

  Future<double> getTotalSpending({DateTime? startDate, DateTime? endDate}) async {
    final db = await database;
    String where = '($_expenseImpact) <> 0';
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
      'SELECT COALESCE(ROUND(SUM($_expenseImpact), 2), 0) as total FROM transactions WHERE $where',
      args,
    );
    return (result.first['total'] as num).toDouble();
  }

  Future<double> getTotalIncome({DateTime? startDate, DateTime? endDate}) async {
    final db = await database;
    String where = '($_incomeImpact) <> 0';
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
      'SELECT COALESCE(ROUND(SUM($_incomeImpact), 2), 0) as total FROM transactions WHERE $where',
      args,
    );
    return (result.first['total'] as num).toDouble();
  }

  Future<Map<String, double>> getSpendingByCategory({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final db = await database;
    String where = '($_expenseImpact) <> 0';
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
      '''WITH selected AS (
           SELECT $_reportCategory AS cat, $_principalExpenseImpact AS principal, $_feeImpact AS fee
             FROM transactions WHERE $where
         ), split AS (
           SELECT cat AS categoryId, principal AS amount FROM selected WHERE principal <> 0
           UNION ALL
           SELECT '${Transaction.feeCategoryId}' AS categoryId, fee AS amount FROM selected WHERE fee <> 0
         )
         SELECT categoryId, ROUND(SUM(amount), 2) AS total FROM split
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
      '''SELECT DATE(date) as day, ROUND(SUM($_expenseImpact), 2) as total
         FROM transactions
         WHERE ($_expenseImpact) <> 0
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
    String where = '($_expenseImpact) <> 0';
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
      '''SELECT COALESCE(impactMerchant, merchant) AS merchant, ROUND(SUM($_expenseImpact), 2) as total, SUM(CASE WHEN ($_expenseImpact) > 0 THEN 1 ELSE 0 END) as count
         FROM transactions WHERE $where
         GROUP BY COALESCE(impactMerchant, merchant) HAVING SUM($_expenseImpact) > 0 ORDER BY total DESC LIMIT ?''',
      [...args, limit],
    );
    return result;
  }

  Future<double?> getLastKnownBalance() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT balance FROM transactions WHERE balance IS NOT NULL AND kind <> 5 ORDER BY date DESC LIMIT 1',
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
        SELECT ROUND(SUM(
          (CASE WHEN ($_reportCategory) = budgets.categoryId THEN $_principalExpenseImpact ELSE 0 END) +
          (CASE WHEN budgets.categoryId = '${Transaction.feeCategoryId}' THEN $_feeImpact ELSE 0 END)
        ), 2)
        FROM transactions
        WHERE transactions.date >= budgets.startDate
          AND transactions.date <= budgets.endDate
      ), 0)
      """);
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
    final db = _database ?? await _opening;
    if (db == null) return;
    await db.close();
    _database = null;
  }
}
