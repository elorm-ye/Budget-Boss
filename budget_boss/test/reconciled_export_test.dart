import 'package:budget_boss/models/custom_account.dart';
import 'package:budget_boss/models/transaction.dart';
import 'package:budget_boss/models/wallet.dart';
import 'package:budget_boss/services/export_service.dart';
import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CSV retains principal and direction while exposing reporting impacts and account name', () {
    final account = CustomAccount(
      id: 'cash-id', name: '=Example Cash', type: CustomAccountType.cash,
      openingPesewas: 10000,
    );
    final debit = Transaction(
      id: 'd', amount: 100, feeAmount: 1, type: TransactionType.debit,
      categoryId: 'cat_1', merchant: 'Transfer to my bank', date: DateTime(2026, 1, 1),
      isManual: true, assignedWalletId: WalletKey.custom(account.id).id,
      kind: TransactionKind.transfer, linkedTransactionId: 'c',
    );
    final credit = Transaction(
      id: 'c', amount: 100, type: TransactionType.credit,
      categoryId: 'cat_1', merchant: 'From my cash', date: DateTime(2026, 1, 1),
      isManual: true, kind: TransactionKind.transfer, linkedTransactionId: 'd',
    );
    final overview = WalletOverview([debit, credit], customAccounts: [account]);
    final records = overview.recordsFor(WalletKey.custom(account.id));
    expect(records.map((t) => t.id), ['d']);
    final rows = const CsvToListConverter().convert(ExportService.statementCsv(records, overview));
    expect(rows.length, 2);
    expect(rows[0], contains('Reconciliation type'));
    expect(rows[1][2], 100);
    expect(rows[1][3], 'debit');
    expect(rows[1][6], "'=Example Cash");
    expect(rows[1][9], 'Transfer');
    expect(rows[1][10], 1);
    expect(rows[1][11], 0);
    expect(rows[1][12], 1);
    expect(ExportService.statementType(debit), 'DEBIT / Transfer');
    expect(ExportService.statementAmount(debit), 'GHS 100.00 + fee GHS 1.00');
  });
}
