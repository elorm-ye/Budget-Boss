import 'dart:async';
import 'dart:convert';
import 'package:uuid/uuid.dart';
import 'package:csv/csv.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'statement_pdf.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart';
import 'dart:io';
import '../models/transaction.dart';
import '../models/wallet.dart';
import 'database_service.dart';
import 'sms_source_service.dart';

class ExportService {
  ExportService._();
  static final ExportService instance = ExportService._();

  final DatabaseService _db = DatabaseService();
  bool _pdfInProgress = false;

  static final _dangerous = RegExp(
    r'^[\s\x00-\x1f\u200b-\u200f\ufeff]*[=+@\-＝＋＠－]|^[\t\r\n]',
  );
  static String safeCell(String value) {
    return _dangerous.hasMatch(value) ? "'$value" : value;
  }

  static const lifetime = Duration(minutes: 15);
  static final _exportName = RegExp(
    r'^budget_boss_(?:[a-f0-9-]{36}\.(?:csv|pdf)|transactions\.csv|statement\.pdf)$',
  );

  static Future<void> clean(Directory root) async {
    for (final dir in [root, Directory('${root.path}/share_plus')]) {
      if (await FileSystemEntity.type(dir.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        continue;
      }
      await for (final file in dir.list(followLinks: false)) {
        if (file is File &&
            _exportName.hasMatch(file.uri.pathSegments.last) &&
            DateTime.now().difference(await file.lastModified()) >= lifetime) {
          await file.delete();
        }
      }
    }
  }

  static Future<void> cleanCache() async {
    try {
      await clean(await getTemporaryDirectory());
    } catch (_) {
      // A concurrent share or Android may have already evicted the file.
    }
  }

  Future<void> _share(List<int> data, String extension) async {
    await cleanCache();
    final root = await getTemporaryDirectory();
    final file = File(
      '${root.path}/budget_boss_${const Uuid().v4()}.$extension',
    );
    try {
      await file.writeAsBytes(data, flush: true);
      await Share.shareXFiles([XFile(file.path, mimeType: extension == 'pdf' ? 'application/pdf' : 'text/csv')], text: 'Budget Boss export');
    } finally {
      // Android share_plus copies into cache/share_plus before starting the chooser.
      // The receiver may still need that copy when the chooser returns.
      Timer(lifetime, cleanCache);
      if (Platform.isAndroid && await file.exists()) await file.delete();
    }
  }

  static String _recordWalletLabel(Transaction transaction, WalletOverview overview) {
    final key = WalletKey.forTransaction(transaction);
    return key.isCustom ? overview.label(key) : key.label(overview.sims);
  }

  /// Preserve original direction and principal. Added columns distinguish true
  /// income/expenses from internal movement, adjustments and pending records.
  static String statementCsv(Iterable<Transaction> transactions, WalletOverview overview) {
    final List<List<dynamic>> rows = [
      [
        'Date',
        'Merchant',
        'Amount (GHS)',
        'Type',
        'Category ID',
        'Provider',
        'Wallet',
        'Manual Entry',
        'Notes',
        'Reconciliation type',
        'Itemised fee (GHS)',
        'Income impact (GHS)',
        'Expense impact (GHS)',
        'Reporting category ID',
      ],
    ];

    final dateFormat = DateFormat('yyyy-MM-dd HH:mm:ss');
    for (final t in transactions) {
      rows.add([
        dateFormat.format(t.date),
        t.merchant,
        t.amount,
        t.type.name,
        t.categoryId,
        t.provider.name,
        _recordWalletLabel(t, overview),
        t.isManual ? 'Yes' : 'No',
        t.notes ?? '',
        t.kindLabel,
        t.feeAmount,
        t.incomeImpact,
        t.expenseImpact,
        t.reportCategoryId,
      ]);
    }

    return const ListToCsvConverter().convert(
      rows
          .map(
            (row) => row
                .map((cell) => cell is String ? safeCell(cell) : cell)
                .toList(),
          )
          .toList(),
    );

  }

  static String statementType(Transaction t) => t.kind == TransactionKind.ordinary
      ? t.type.name.toUpperCase()
      : '${t.type.name.toUpperCase()} / ${t.kindLabel}';

  static String statementAmount(Transaction t) => 'GHS ${t.amount.toStringAsFixed(2)}'
      + (t.feeAmount > 0 ? ' + fee GHS ${t.feeAmount.toStringAsFixed(2)}' : '');

  Future<void> exportToCsv({
    WalletKey? wallet,
    Iterable<SmsSimOption> activeSims = const [],
  }) async {
    final records = await _db.getTransactions();
    final overview = WalletOverview(records, activeSims: activeSims,
        customAccounts: await _db.getCustomAccounts());
    final List<Transaction> transactions = overview.recordsFor(wallet);

    final csvContent = statementCsv(transactions, overview);

    await _share(utf8.encode(csvContent), 'csv');
  }

  Future<void> exportToPdf({
    WalletKey? wallet,
    Iterable<SmsSimOption> activeSims = const [],
  }) async {
    if (_pdfInProgress) throw StateError('PDF export already in progress');
    _pdfInProgress = true;
    try {
      final records = await _db.getTransactions();
      final overview = WalletOverview(records, activeSims: activeSims,
        customAccounts: await _db.getCustomAccounts());
      final transactions = overview.recordsFor(wallet);
      final categories = await _db.getCategories();
      final categoryMap = {for (final c in categories) c.id: c.name};
      final dateFormat = DateFormat('dd MMM yyyy, hh:mm a');
      final input = StatementPdfInput(
        generatedDate: DateFormat('dd/MM/yyyy').format(DateTime.now()),
        walletLabel: wallet == null ? 'All Wallets' : overview.label(wallet),
        transactions: [for (final t in transactions) [
          dateFormat.format(t.date), t.merchant, statementAmount(t),
          statementType(t), categoryMap[t.reportCategoryId] ?? t.reportCategoryId,
          _recordWalletLabel(t, overview),
        ]],
        regularFont: await rootBundle.load('assets/fonts/Statement-Regular.ttf'),
        boldFont: await rootBundle.load('assets/fonts/Outfit-Bold.ttf'),
      );
      // PDF layout and encoding are CPU-heavy; Android's UI isolate must
      // stay responsive. The worker uses only snapshots and bundled fonts.
      final data = await compute(buildStatementPdf, input);
      await _share(data, 'pdf');
    } finally {
      _pdfInProgress = false;
    }
  }
}
