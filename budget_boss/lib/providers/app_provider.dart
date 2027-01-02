import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/transaction.dart';
import '../models/wallet.dart';
import '../models/custom_account.dart';
import '../models/reconciliation.dart';
import '../models/budget.dart';
import '../models/savings_goal.dart';
import '../models/category.dart';
import '../services/database_service.dart';
import '../services/sms_parser_service.dart';
import '../services/sms_source_service.dart';
import '../services/categorization_service.dart';
import '../services/notification_service.dart';
import '../core/constants/app_constants.dart';


enum NotificationChange { success, permissionDenied, schedulingFailed, busy }

class AppProvider extends ChangeNotifier {
  final DatabaseService _db = DatabaseService();
  final SmsParserService _parser = SmsParserService.instance;
  final CategorizationService _categorizer = CategorizationService.instance;

  List<Transaction> _transactions = [];
  List<SmsSimOption> _activeWalletSims = [];
  List<WalletBalanceSnapshot> _balanceSnapshots = [];
  List<CustomAccount> _customAccounts = [];
  WalletKey? _selectedWallet;
  List<Transaction> _recentTransactions = [];
  List<Budget> _budgets = [];
  List<SavingsGoal> _goals = [];
  List<Category> _categories = [];
  double? _currentBalance;
  double _totalSpendingThisMonth = 0;
  double _totalIncomeThisMonth = 0;
  Map<String, double> _spendingByCategory = {};
  bool _isLoading = true;
  String? _loadError;
  Future<void> _refreshQueue = Future.value();
  bool _isDarkMode = false;
  bool _notificationsEnabled = true;
  bool _dailySummaryEnabled = false;
  bool _notificationPermissionGranted = false;
  bool _dailySummaryScheduled = false;
  bool _notificationChangeInProgress = false;
  bool _biometricEnabled = false;
  bool _pinEnabled = false;


  List<Transaction> get transactions => _transactions;
  List<Transaction> get recentTransactions => _recentTransactions;
  List<CustomAccount> get customAccounts => List.unmodifiable(_customAccounts);
  WalletOverview get walletOverview => WalletOverview(transactions, activeSims: _activeWalletSims,
    balanceSnapshots: _balanceSnapshots, customAccounts: _customAccounts);
  List<TransferCandidate> get transferSuggestions {
    final overview = walletOverview;
    final referenced = transactions.map((t) => t.linkedTransactionId).whereType<String>().toSet();
    return TransferCandidate.suggest(transactions.where((t) => !referenced.contains(t.id)))
      .where((pair) => overview.keyForTransaction(pair.debit) != overview.keyForTransaction(pair.credit)).toList();
  }
  WalletKey? get selectedWallet {
    final selected = _selectedWallet;
    if (selected == null) return null;
    final overview = walletOverview;
    final resolved = overview.canonicalKey(selected);
    return overview.keys.contains(resolved) ? resolved : null;
  }
  List<Transaction> get walletTransactions => walletOverview.recordsFor(selectedWallet);
  void selectWallet(WalletKey? key) {
    if (key == null) {
      _selectedWallet = null;
    } else {
      final overview = walletOverview;
      final resolved = overview.canonicalKey(key);
      if (!overview.keys.contains(resolved)) return;
      _selectedWallet = resolved;
    }
    notifyListeners();
  }
  Future<void> refreshWalletSims() async {
    try {
      _activeWalletSims = await SmsSourceService.instance.activeSubscriptions();
    } catch (_) {
      // No prompt and no additional permission merely to view wallet records.
      _activeWalletSims = [];
    }
    notifyListeners();
  }
  List<Budget> get budgets => _budgets;
  List<SavingsGoal> get goals => _goals;
  List<Category> get categories => _categories;
  double? get currentBalance => _currentBalance;
  double get totalSpendingThisMonth => _totalSpendingThisMonth;
  double get totalIncomeThisMonth => _totalIncomeThisMonth;
  Map<String, double> get spendingByCategory => _spendingByCategory;
  bool get isLoading => _isLoading;
  String? get loadError => _loadError;
  bool get isDarkMode => _isDarkMode;
  bool get notificationsEnabled => _notificationsEnabled && _notificationPermissionGranted;
  bool get dailySummaryEnabled => _dailySummaryEnabled && _notificationPermissionGranted && _dailySummaryScheduled;
  bool get notificationChangeInProgress => _notificationChangeInProgress;
  bool get biometricEnabled => _biometricEnabled;
  bool get pinEnabled => _pinEnabled;
  double get netThisMonth => _totalIncomeThisMonth - _totalSpendingThisMonth;


  Future<void> initialize() async {
    _isLoading = true;
    _loadError = null;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      _isDarkMode = prefs.getBool(AppConstants.keyDarkMode) ?? false;
      _notificationsEnabled = prefs.getBool(AppConstants.keyNotificationsEnabled) ?? true;
      _dailySummaryEnabled = prefs.getBool(AppConstants.keyDailySummaryEnabled) ?? false;
      await refreshNotificationStatus(restore: true);
      _biometricEnabled = prefs.getBool(AppConstants.keyBiometricEnabled) ?? false;
      _pinEnabled = prefs.getBool(AppConstants.keyPinEnabled) ?? false;
      _categories = await _db.getCategories();
      _categorizer.updateCategories(_categories);
      await _db.recalculateBudgetSpending();
      await refreshDashboard();
    } catch (error) {
      _loadError = 'Could not load your local records. Please retry.';
      debugPrint('Budget Boss initialization failed: ${error.runtimeType}');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> refreshDashboard() {
    final next = _refreshQueue.catchError((Object _) {}).then((_) => _refresh());
    _refreshQueue = next;
    return next;
  }

  Future<void> _refresh() async {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    final monthEnd = DateTime(now.year, now.month + 1, 1).subtract(const Duration(microseconds: 1));

    _transactions = await _db.getTransactions();
    _balanceSnapshots = await _db.getBalanceSnapshots(includeHistory: true);
    _customAccounts = await _db.getCustomAccounts();
    try { _activeWalletSims = await SmsSourceService.instance.activeSubscriptions(); } catch (_) { _activeWalletSims = []; }
    _selectedWallet = selectedWallet;
    _recentTransactions = _transactions.take(10).toList();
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

  Future<bool> addTransaction(Transaction transaction, {bool refresh = true}) async {
    final inserted = await _db.insertTransaction(transaction);
    if (inserted && refresh) await refreshDashboard();
    return inserted;
  }

  Future<void> addManualTransaction({
    required double amount, required TransactionType type,
    required String categoryId, required String merchant,
    String? notes,
    WalletKey? wallet,
    DateTime? date,
    double feeAmount = 0.0,
    TransactionKind kind = TransactionKind.ordinary,
  }) async {
    if (wallet != null && wallet != WalletKey.unassigned && !walletOverview.assignableKeys.contains(walletOverview.canonicalKey(wallet))) {
      throw ArgumentError("Choose an existing wallet");
    }
    final t = Transaction(
      id: _db.generateId(), amount: amount, type: type,
      categoryId: categoryId, merchant: merchant,
      date: date ?? DateTime.now(), isManual: true, notes: notes, assignedWalletId: wallet?.id,
      feeAmount: feeAmount, kind: kind,
    );
    await addTransaction(t);
  }

  Future<void> saveCustomAccount({
    CustomAccount? existing, required String name, required CustomAccountType type,
    required int openingPesewas,
  }) async {
    await _db.saveCustomAccount(CustomAccount(
      id: existing?.id ?? _db.generateId(), name: name.trim(), type: type,
      openingPesewas: openingPesewas, archived: existing?.archived ?? false,
    ));
    await refreshDashboard();
  }

  Future<void> archiveCustomAccount(CustomAccount account, bool archived) async {
    await _db.saveCustomAccount(account.copyWith(archived: archived));
    await refreshDashboard();
  }

  Future<void> assignManualWallet(Transaction record, WalletKey key) async {
    if (!record.isManual || (key != WalletKey.unassigned &&
      !walletOverview.assignableKeys.contains(walletOverview.canonicalKey(key)))) {
      throw StateError('Choose an active account for a manual entry');
    }
    await updateTransaction(record.copyWith(assignedWalletId: key.id));
  }

  Future<void> linkTransfer(String first, String second) async {
    await _db.linkTransfer(first, second);
    await refreshDashboard();
  }

  Future<void> createTransfer(WalletKey from, WalletKey to, double amount, double fee, DateTime date) async {
    final wallets = walletOverview.assignableKeys;
    if (!wallets.contains(from) || !wallets.contains(to)) throw StateError('Choose active accounts');
    final category = categories.where((c) => c.id == 'cat_9').firstOrNull ?? categories.first;
    await _db.createTransfer(from: from, to: to, amount: amount, fee: fee, date: date,
      categoryId: category.id);
    await refreshDashboard();
  }

  Future<void> clearReconciliation(String id) async {
    await _db.clearReconciliation(id);
    await refreshDashboard();
  }

  Future<void> classifyTransaction(String id, TransactionKind kind, {String? originalId}) async {
    await _db.classifyTransaction(id, kind, originalId: originalId);
    await refreshDashboard();
  }

  Future<void> updateTransaction(Transaction transaction) async {
    await _db.updateTransaction(transaction);
    await refreshDashboard();
  }

  Future<void> deleteTransaction(String id) async {
    await _db.deleteTransaction(id);
    await refreshDashboard();
  }

  Future<Transaction?> processSms(String body, String sender, {DateTime? timestamp, int? subscriptionId, bool refresh = true}) async {
    if (!_parser.isMomoSms(sender)) return null;
    final source = await SmsSourceService.instance.readSelection();
    if (!source.accepts(subscriptionId)) return null;

    final parsed = _parser.parseSms(body, sender, timestamp: timestamp);
    if (parsed == null) {
      await recordBalanceNotice(body, sender, timestamp: timestamp, subscriptionId: subscriptionId, refresh: refresh);
      return null;
    }

    // Categories may still be initializing when the first live SMS arrives.
    final categories = await _db.getCategories();
    _categorizer.updateCategories(categories);
    final (catId, confidence) = _categorizer.categorize(
      parsed.merchant, parsed.amount, isCredit: parsed.type == TransactionType.credit,
    );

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
      smsSubscriptionId: normalizeSmsSubscriptionId(subscriptionId),
      categoryConfidence: confidence,
      feeAmount: parsed.feeAmount,
    );

    return await addTransaction(transaction, refresh: refresh) ? transaction : null;
  }


  Future<bool> recordBalanceNotice(String body, String sender, {
    DateTime? timestamp, int? subscriptionId, bool refresh = true,
  }) async {
    if (timestamp == null) return false; // Never promote an undated SMS to latest.
    final source = await SmsSourceService.instance.readSelection();
    if (!source.accepts(subscriptionId)) return false;
    final balance = _parser.parseBalanceOnlyNotice(body, sender);
    if (balance == null) return false;
    final key = WalletKey(_parser.detectProvider(sender), normalizeSmsSubscriptionId(subscriptionId));
    final changed = await _db.saveBalanceSnapshot(WalletBalanceSnapshot(key, balance, timestamp));
    if (changed && refresh) await refreshDashboard();
    return changed;
  }

  Future<void> addBudget(Budget budget) async {
    await _db.insertBudget(budget);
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
      endDate: DateTime(now.year, now.month + 1, 1).subtract(const Duration(microseconds: 1)),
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

  Future<void> refreshNotificationStatus({bool restore = false}) async {
    if (_notificationChangeInProgress) return;
    _notificationChangeInProgress = true;
    try {
      final notifications = NotificationService.instance;
      _notificationPermissionGranted = await notifications.permissionGranted();
      _dailySummaryScheduled = false;
      if (_notificationPermissionGranted && _dailySummaryEnabled) {
        if (restore || !await notifications.hasDailySummary()) {
          await notifications.scheduleDailySummary();
        }
        _dailySummaryScheduled = true;
      }
    } catch (_) {
      _dailySummaryScheduled = false;
      debugPrint('Daily reminder status unavailable');
    } finally {
      _notificationChangeInProgress = false;
      notifyListeners();
    }
  }

  Future<NotificationChange> toggleNotifications() async {
    if (_notificationChangeInProgress) return NotificationChange.busy;
    _notificationChangeInProgress = true;
    notifyListeners();
    final enabled = !notificationsEnabled;
    try {
      if (enabled) {
        _notificationPermissionGranted = await NotificationService.instance.requestPermission();
        if (!_notificationPermissionGranted) return NotificationChange.permissionDenied;
      }
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setBool(AppConstants.keyNotificationsEnabled, enabled)) {
        return NotificationChange.schedulingFailed;
      }
      _notificationsEnabled = enabled;
      return NotificationChange.success;
    } catch (_) {
      debugPrint('Transaction notification setting unavailable');
      return NotificationChange.schedulingFailed;
    } finally {
      _notificationChangeInProgress = false;
      notifyListeners();
    }
  }

  Future<NotificationChange> toggleDailySummary() async {
    if (_notificationChangeInProgress) return NotificationChange.busy;
    _notificationChangeInProgress = true;
    notifyListeners();
    final enabled = !dailySummaryEnabled;
    final notifications = NotificationService.instance;
    try {
      if (enabled) {
        _notificationPermissionGranted = await notifications.requestPermission();
        if (!_notificationPermissionGranted) return NotificationChange.permissionDenied;
        await notifications.scheduleDailySummary();
      } else {
        await notifications.cancelDailySummary();
      }
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setBool(AppConstants.keyDailySummaryEnabled, enabled)) {
        if (enabled) await notifications.cancelDailySummary();
        return NotificationChange.schedulingFailed;
      }
      _dailySummaryEnabled = enabled;
      _dailySummaryScheduled = enabled;
      return NotificationChange.success;
    } catch (_) {
      debugPrint('Daily reminder scheduling unavailable');
      if (enabled) {
        _dailySummaryScheduled = false;
        try { await notifications.cancelDailySummary(); } catch (_) {}
      }
      return NotificationChange.schedulingFailed;
    } finally {
      _notificationChangeInProgress = false;
      notifyListeners();
    }
  }

  Future<void> setPinEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.keyPinEnabled, enabled);
    _pinEnabled = enabled;
    notifyListeners();
  }

  Future<void> setBiometricEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.keyBiometricEnabled, enabled);
    _biometricEnabled = enabled;
    notifyListeners();
  }
}
