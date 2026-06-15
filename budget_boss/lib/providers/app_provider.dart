import 'package:flutter/material.dart';
import '../models/transaction.dart';
import '../models/budget.dart';
import '../models/savings_goal.dart';
import '../models/category.dart';
import '../services/database_service.dart';
import '../services/sms_parser_service.dart';
import '../services/categorization_service.dart';

/// Main application state provider
class AppProvider extends ChangeNotifier {
  final DatabaseService _db = DatabaseService();
  final SmsParserService _parser = SmsParserService.instance;
  final CategorizationService _categorizer = CategorizationService.instance;

  // State
  List<Transaction> _transactions = [];
  List<Transaction> _recentTransactions = [];
  List<Budget> _budgets = [];
  List<SavingsGoal> _goals = [];
  List<Category> _categories = [];
  double? _currentBalance;
  double _totalSpendingThisMonth = 0;
  double _totalIncomeThisMonth = 0;
  Map<String, double> _spendingByCategory = {};
  bool _isLoading = true;
  bool _isDarkMode = false;

  // Getters
  List<Transaction> get transactions => _transactions;
  List<Transaction> get recentTransactions => _recentTransactions;
  List<Budget> get budgets => _budgets;
  List<SavingsGoal> get goals => _goals;
  List<Category> get categories => _categories;
  double? get currentBalance => _currentBalance;
  double get totalSpendingThisMonth => _totalSpendingThisMonth;
  double get totalIncomeThisMonth => _totalIncomeThisMonth;
  Map<String, double> get spendingByCategory => _spendingByCategory;
  bool get isLoading => _isLoading;
  bool get isDarkMode => _isDarkMode;
  double get netThisMonth => _totalIncomeThisMonth - _totalSpendingThisMonth;

  /// Initialize app state
  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    _categories = await _db.getCategories();
    _categorizer.updateCategories(_categories);
    await refreshDashboard();

    _isLoading = false;
    notifyListeners();
  }

  /// Refresh dashboard data
  Future<void> refreshDashboard() async {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    final monthEnd = DateTime(now.year, now.month + 1, 0, 23, 59, 59);

    _recentTransactions = await _db.getTransactions(limit: 10);
    _budgets = await _db.getBudgets(activeOnly: true);
    _goals = await _db.getSavingsGoals();
    _currentBalance = await _db.getLastKnownBalance();
    _totalSpendingThisMonth = await _db.getTotalSpending(startDate: monthStart, endDate: monthEnd);
    _totalIncomeThisMonth = await _db.getTotalIncome(startDate: monthStart, endDate: monthEnd);
    _spendingByCategory = await _db.getSpendingByCategory(startDate: monthStart, endDate: monthEnd);

    notifyListeners();
  }

  // ════════ TRANSACTIONS ════════

  Future<List<Transaction>> loadTransactions({
    int? limit, int? offset, String? categoryId,
    TransactionType? type, DateTime? startDate, DateTime? endDate,
    String? searchQuery,
  }) async {
    _transactions = await _db.getTransactions(
      limit: limit, offset: offset, categoryId: categoryId,
      type: type, startDate: startDate, endDate: endDate,
      searchQuery: searchQuery,
    );
    notifyListeners();
    return _transactions;
  }

  Future<void> addTransaction(Transaction transaction) async {
    await _db.insertTransaction(transaction);
    await _db.updateBudgetSpending(transaction.categoryId, transaction.amount);
    await refreshDashboard();
  }

  Future<void> addManualTransaction({
    required double amount, required TransactionType type,
    required String categoryId, required String merchant,
    String? notes,
  }) async {
    final t = Transaction(
      id: _db.generateId(), amount: amount, type: type,
      categoryId: categoryId, merchant: merchant,
      date: DateTime.now(), isManual: true, notes: notes,
    );
    await addTransaction(t);
  }

  Future<void> updateTransaction(Transaction transaction) async {
    await _db.updateTransaction(transaction);
    await _db.recalculateBudgetSpending();
    await refreshDashboard();
  }

  Future<void> deleteTransaction(String id) async {
    await _db.deleteTransaction(id);
    await _db.recalculateBudgetSpending();
    await refreshDashboard();
  }

  /// Process a raw SMS and create a transaction
  Future<Transaction?> processSms(String body, String sender, {DateTime? timestamp}) async {
    if (!_parser.isMomoSms(sender)) return null;

    final isDup = await _db.isDuplicate(body);
    if (isDup) return null;

    final parsed = _parser.parseSms(body, sender, timestamp: timestamp);
    if (parsed == null) return null;

    final (catId, confidence) = _categorizer.categorize(parsed.merchant, parsed.amount);

    final transaction = Transaction(
      id: _db.generateId(),
      amount: parsed.amount,
      type: parsed.type,
      categoryId: catId,
      merchant: parsed.merchant,
      date: parsed.timestamp,
      balance: parsed.balance,
      provider: parsed.provider,
      rawSms: parsed.rawSms,
      categoryConfidence: confidence,
    );

    await addTransaction(transaction);
    return transaction;
  }

  // ════════ BUDGETS ════════

  Future<void> addBudget(Budget budget) async {
    await _db.insertBudget(budget);
    await _db.recalculateBudgetSpending();
    _budgets = await _db.getBudgets(activeOnly: true);
    notifyListeners();
  }

  Future<void> updateBudget(Budget budget) async {
    await _db.updateBudget(budget);
    _budgets = await _db.getBudgets(activeOnly: true);
    notifyListeners();
  }

  Future<void> deleteBudget(String id) async {
    await _db.deleteBudget(id);
    _budgets = await _db.getBudgets(activeOnly: true);
    notifyListeners();
  }

  // ════════ SAVINGS GOALS ════════

  Future<void> addGoal(SavingsGoal goal) async {
    await _db.insertSavingsGoal(goal);
    _goals = await _db.getSavingsGoals();
    notifyListeners();
  }

  Future<void> updateGoal(SavingsGoal goal) async {
    await _db.updateSavingsGoal(goal);
    _goals = await _db.getSavingsGoals();
    notifyListeners();
  }

  Future<void> deleteGoal(String id) async {
    await _db.deleteSavingsGoal(id);
    _goals = await _db.getSavingsGoals();
    notifyListeners();
  }

  Future<void> contributeToGoal(String goalId, double amount) async {
    await _db.addToSavingsGoal(goalId, amount);
    _goals = await _db.getSavingsGoals();
    notifyListeners();
  }

  // ════════ CATEGORIES ════════

  Future<void> addCategory(Category category) async {
    await _db.insertCategory(category);
    _categories = await _db.getCategories();
    _categorizer.updateCategories(_categories);
    notifyListeners();
  }

  Category? getCategoryById(String id) {
    try { return _categories.firstWhere((c) => c.id == id); }
    catch (_) { return null; }
  }

  // ════════ ANALYTICS ════════

  Future<Map<String, double>> getSpendingByCategory({DateTime? start, DateTime? end}) async {
    return _db.getSpendingByCategory(startDate: start, endDate: end);
  }

  Future<List<Map<String, dynamic>>> getDailySpending(DateTime start, DateTime end) async {
    return _db.getDailySpending(startDate: start, endDate: end);
  }

  Future<List<Map<String, dynamic>>> getTopMerchants({int limit = 5}) async {
    final now = DateTime.now();
    return _db.getTopMerchants(
      limit: limit,
      startDate: DateTime(now.year, now.month, 1),
      endDate: DateTime(now.year, now.month + 1, 0),
    );
  }

  // ════════ THEME ════════

  void toggleDarkMode() {
    _isDarkMode = !_isDarkMode;
    notifyListeners();
  }

  void setDarkMode(bool value) {
    _isDarkMode = value;
    notifyListeners();
  }
}
