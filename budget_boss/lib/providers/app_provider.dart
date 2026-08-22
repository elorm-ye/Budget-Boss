import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/transaction.dart';
import '../models/budget.dart';
import '../models/savings_goal.dart';
import '../models/category.dart';
import '../services/database_service.dart';
import '../services/sms_parser_service.dart';
import '../services/categorization_service.dart';
import '../services/notification_service.dart';
import '../core/constants/app_constants.dart';


class AppProvider extends ChangeNotifier {
  final DatabaseService _db = DatabaseService();
  final SmsParserService _parser = SmsParserService.instance;
  final CategorizationService _categorizer = CategorizationService.instance;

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
  bool _notificationsEnabled = true;
  bool _dailySummaryEnabled = false;
  bool _biometricEnabled = false;
  bool _pinEnabled = false;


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
  bool get notificationsEnabled => _notificationsEnabled;
  bool get dailySummaryEnabled => _dailySummaryEnabled;
  bool get biometricEnabled => _biometricEnabled;
  bool get pinEnabled => _pinEnabled;
  double get netThisMonth => _totalIncomeThisMonth - _totalSpendingThisMonth;


  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    _isDarkMode = prefs.getBool(AppConstants.keyDarkMode) ?? false;
    _notificationsEnabled = prefs.getBool(AppConstants.keyNotificationsEnabled) ?? true;
    _dailySummaryEnabled = prefs.getBool(AppConstants.keyDailySummaryEnabled) ?? false;
    _biometricEnabled = prefs.getBool(AppConstants.keyBiometricEnabled) ?? false;
    _pinEnabled = prefs.getBool(AppConstants.keyPinEnabled) ?? false;

    _categories = await _db.getCategories();
    _categorizer.updateCategories(_categories);
    await refreshDashboard();

    _isLoading = false;
    notifyListeners();
  }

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
    if (transaction.type == TransactionType.debit) {
      await _db.updateBudgetSpending(transaction.categoryId, transaction.amount);
    }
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



  void toggleDarkMode() async {
    _isDarkMode = !_isDarkMode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.keyDarkMode, _isDarkMode);
  }

  void setDarkMode(bool value) async {
    _isDarkMode = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.keyDarkMode, _isDarkMode);
  }

  void toggleNotifications() async {
    _notificationsEnabled = !_notificationsEnabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.keyNotificationsEnabled, _notificationsEnabled);
    if (_notificationsEnabled) {
      await NotificationService.instance.requestPermission();
      if (_dailySummaryEnabled) {
        await NotificationService.instance.scheduleDailySummary();
      }
    } else {
      await NotificationService.instance.cancelDailySummary();
    }
  }

  void toggleDailySummary() async {
    _dailySummaryEnabled = !_dailySummaryEnabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.keyDailySummaryEnabled, _dailySummaryEnabled);
    if (_dailySummaryEnabled && _notificationsEnabled) {
      await NotificationService.instance.scheduleDailySummary();
    } else {
      await NotificationService.instance.cancelDailySummary();
    }
  }

  void setPinEnabled(bool enabled) async {
    _pinEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.keyPinEnabled, enabled);
  }

  void setBiometricEnabled(bool enabled) async {
    _biometricEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.keyBiometricEnabled, enabled);
  }
}
