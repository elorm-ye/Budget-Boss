import 'dart:io';
import 'package:budget_boss/models/budget.dart';
import 'package:budget_boss/models/custom_account.dart';
import 'package:budget_boss/models/reconciliation.dart';
import 'package:budget_boss/models/transaction.dart';
import 'package:budget_boss/models/wallet.dart';
import 'package:budget_boss/services/database_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

final day = DateTime(2026, 12, 20, 12);
const mtn = WalletKey(MomoProvider.mtn, 17);
const telecel = WalletKey(MomoProvider.vodafone, 42);
const cash = WalletKey.custom('cash');
const bank = WalletKey.custom('bank');

Transaction move(String id, WalletKey wallet, double amount, {bool credit = false,
    double fee = 0, DateTime? date, String category = 'cat_1'}) => Transaction(
  id: id, amount: amount, type: credit ? TransactionType.credit : TransactionType.debit,
  categoryId: category, merchant: id, date: date ?? day, provider: wallet.provider,
  smsSubscriptionId: wallet.subscriptionId, isManual: wallet.isCustom,
  assignedWalletId: wallet.isCustom ? wallet.id : null, feeAmount: fee,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('suggestions are one-to-one, amount-matched and within narrow time window', () {
    final debit = move('from', mtn, 100);
    final credit = move('to', telecel, 100, credit: true);
    expect(TransferCandidate.suggest([debit, credit]).single.credit.id, 'to');
    expect(TransferCandidate.suggest([debit, credit, move('duplicate', telecel, 100, credit: true)]), isEmpty);
    expect(TransferCandidate.suggest([debit, credit.copyWith(date: day.add(const Duration(minutes: 11)))]), isEmpty);
    expect(TransferCandidate.suggest([debit, move('same', mtn, 100, credit: true)]), isEmpty);
    expect(TransferCandidate.suggest([debit, move('unknown', const WalletKey(MomoProvider.vodafone, null), 100, credit: true)]), isEmpty);
    expect(TransferCandidate.suggest([debit.copyWith(kind: TransactionKind.pending), credit]), isEmpty);
    expect(TransferCandidate.suggest([debit.copyWith(amount: 0.005), credit.copyWith(amount: 0.005)]), isEmpty);
  });

  test('kind impacts preserve actual movement but remove transfer principal and pending', () {
    final debit = move('from', mtn, 100, fee: 2).copyWith(kind: TransactionKind.transfer);
    expect(debit.balanceImpact, -102);
    expect(debit.expenseImpact, 2);
    expect(debit.incomeImpact, 0);
    expect(debit.feeImpact, 2);
    expect(debit.copyWith(kind: TransactionKind.pending).balanceImpact, 0);
    expect(debit.copyWith(kind: TransactionKind.pending).expenseImpact, 0);
    final adjustment = move('return', mtn, 20, credit: true)
      .copyWith(kind: TransactionKind.refund, impactCategoryId: 'cat_4', impactMerchant: 'Original');
    expect(adjustment.expenseImpact, -20);
    expect(adjustment.incomeImpact, 0);
    expect(adjustment.reportCategoryId, 'cat_4');
    expect(adjustment.merchant, 'return');
    expect(adjustment.reportMerchant, 'Original');
    expect(Transaction.fromMap(debit.toMap()).feeAmount, 2);
  });

  group('encrypted wallet schema and local ledger', () {
    late Directory tmp;
    final service = DatabaseService();
    setUp(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await service.close();
      tmp = await Directory.systemTemp.createTemp('finance_reconcile_');
      await databaseFactory.setDatabasesPath(tmp.path);
    });
    tearDown(() async {
      await service.close();
      await tmp.delete(recursive: true);
    });

    test('link/unlink/delete transfer atomically; fees stay in their own budget', () async {
      await service.insertBudget(Budget(id: 'food', categoryId: 'cat_1', amount: 1000,
        period: BudgetPeriod.monthly, startDate: day.subtract(const Duration(days: 1)),
        endDate: day.add(const Duration(days: 1))));
      await service.insertBudget(Budget(id: 'fees', categoryId: Transaction.feeCategoryId, amount: 10,
        period: BudgetPeriod.monthly, startDate: day.subtract(const Duration(days: 1)),
        endDate: day.add(const Duration(days: 1))));
      await service.insertTransaction(move('debit', mtn, 100, fee: 2));
      await service.insertTransaction(move('credit', telecel, 100, credit: true));
      expect(await service.getTotalSpending(), 102);
      expect(await service.getTotalIncome(), 100);
      await service.linkTransfer('debit','credit');
      expect(await service.getTotalSpending(), 2);
      expect(await service.getTotalIncome(), 0);
      expect((await service.getBudgets()).singleWhere((b) => b.id == 'food').spent, 0);
      expect((await service.getBudgets()).singleWhere((b) => b.id == 'fees').spent, 2);
      expect(await service.getSpendingByCategory(), {Transaction.feeCategoryId: 2.0});
      expect((await service.getTransactionById('debit'))!.linkedTransactionId, 'credit');
      expect((await service.getTransactionById('credit'))!.linkedTransactionId, 'debit');
      await expectLater(service.updateTransaction((await service.getTransactionById('credit'))!.copyWith(amount: 99)), throwsStateError);
      await expectLater(service.linkTransfer('debit','credit'), throwsStateError);
      await service.clearReconciliation('debit');
      expect((await service.getTransactionById('credit'))!.kind, TransactionKind.ordinary);
      expect(await service.getTotalSpending(), 102);
      await service.linkTransfer('debit','credit');
      await service.deleteTransaction('credit');
      expect((await service.getTransactionById('debit'))!.kind, TransactionKind.ordinary);
      expect(await service.getTotalSpending(), 102);
      expect(await service.getTotalIncome(), 0);
    });

    test('refund adjusts original category without mutating receipt and enforces cap and wallet', () async {
      await service.insertTransaction(move('original', mtn, 60, fee: 1));
      await service.insertTransaction(move('refund', mtn, 25, credit: true,
        date: day.add(const Duration(minutes: 1)), category: 'cat_11'));
      await service.classifyTransaction('refund', TransactionKind.refund, originalId: 'original');
      final refund = (await service.getTransactionById('refund'))!;
      expect(refund.categoryId, 'cat_11');
      expect(refund.reportCategoryId, 'cat_1');
      expect(refund.reportMerchant, 'original');
      expect(await service.getTotalIncome(), 0);
      expect(await service.getTotalSpending(), 36);
      expect(await service.getSpendingByCategory(), {'cat_1': 35.0, Transaction.feeCategoryId: 1.0});
      await service.insertTransaction(move('oversize', mtn, 36, credit: true, date: day.add(const Duration(minutes: 2))));
      await expectLater(service.classifyTransaction('oversize', TransactionKind.refund, originalId: 'original'), throwsStateError);
      await service.insertTransaction(move('otherWallet', telecel, 15, credit: true, date: day.add(const Duration(minutes: 3))));
      await expectLater(service.classifyTransaction('otherWallet', TransactionKind.refund, originalId: 'original'), throwsStateError);
      await expectLater(service.classifyTransaction('original', TransactionKind.pending), throwsStateError);
      await service.deleteTransaction('original');
      expect((await service.getTransactionById('refund'))!.kind, TransactionKind.ordinary);
      expect((await service.getTransactionById('refund'))!.linkedTransactionId, isNull);
    });

    test('income reversal, fee classification and pending never misrepresent income', () async {
      await service.insertTransaction(move('income', mtn, 50, credit: true));
      await service.insertTransaction(move('reversal', mtn, 50, date: day.add(const Duration(minutes: 2))));
      await service.classifyTransaction('reversal', TransactionKind.reversal, originalId: 'income');
      expect(await service.getTotalIncome(), 0);
      expect(await service.getTotalSpending(), 0);
      await service.insertTransaction(move('fee', telecel, 3));
      await service.classifyTransaction('fee', TransactionKind.fee);
      expect(await service.getSpendingByCategory(), {Transaction.feeCategoryId: 3.0});
      await service.insertTransaction(move('pending', telecel, 25, fee: 2));
      await service.classifyTransaction('pending', TransactionKind.pending);
      expect(await service.getTotalSpending(), 3);
      await service.clearReconciliation('pending');
      expect(await service.getTotalSpending(), 30);
    });

    test('custom wallets maintain ledger balances and atomic manual transfers; archive keeps history', () async {
      await service.saveCustomAccount(const CustomAccount(id: 'cash', name: 'Cash', type: CustomAccountType.cash, openingPesewas: 20000));
      await service.saveCustomAccount(const CustomAccount(id: 'bank', name: 'Bank', type: CustomAccountType.bank, openingPesewas: 50000));
      await service.saveCustomAccount(const CustomAccount(id: 'debt', name: 'Debt', type: CustomAccountType.debt, openingPesewas: -10000));
      await service.insertTransaction(move('salary', cash, 20, credit: true));
      await service.createTransfer(from: cash, to: bank, amount: 100, fee: 2,
        categoryId: 'cat_9', date: day);
      final snapshot = WalletOverview(await service.getTransactions(), customAccounts: await service.getCustomAccounts());
      expect(snapshot.accountBalance(cash), 118);
      expect(snapshot.accountBalance(bank), 600);
      expect(snapshot.customAccountTotal, 618);
      expect(snapshot.combinedReportedBalance, isNull);
      expect(await service.getTotalIncome(), 20);
      expect(await service.getTotalSpending(), 2);
      final pair = (await service.getTransactions()).where((t) => t.kind == TransactionKind.transfer).toList();
      expect(pair.length, 2);
      expect(pair[0].linkedTransactionId, pair[1].id);
      expect(WalletKey.fromId(cash.id), cash);
      final account = (await service.getCustomAccounts()).singleWhere((a) => a.id == 'cash');
      await service.saveCustomAccount(account.copyWith(archived: true));
      final archived = WalletOverview(await service.getTransactions(), customAccounts: await service.getCustomAccounts());
      expect(archived.keys, contains(cash));
      expect(archived.assignableKeys, isNot(contains(cash)));
      expect(archived.accountBalance(cash), 118);
      expect(archived.customAccountTotal, 500);
      await expectLater(service.insertTransaction(move('archived', cash, 1)), throwsStateError);
      await expectLater(service.createTransfer(from: cash, to: bank, amount: 1, categoryId: 'cat_9', date: day), throwsStateError);
      expect(await service.getTransactionCount(), 3);
    });
  });
}
