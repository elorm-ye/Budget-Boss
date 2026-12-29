import 'dart:async';
import 'dart:convert';
import 'package:uuid/uuid.dart';
import 'package:csv/csv.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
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
      await Share.shareXFiles([XFile(file.path)], text: 'Budget Boss export');
    } finally {
      // Android share_plus copies into cache/share_plus before starting the chooser.
      // The receiver may still need that copy when the chooser returns.
      Timer(lifetime, cleanCache);
      if (Platform.isAndroid && await file.exists()) await file.delete();
    }
  }

  Future<void> exportToCsv({
    WalletKey? wallet,
    Iterable<SmsSimOption> activeSims = const [],
  }) async {
    final records = await _db.getTransactions();
    final overview = WalletOverview(records, activeSims: activeSims);
    final List<Transaction> transactions = overview.recordsFor(wallet);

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
        WalletKey.forTransaction(t).label(const []),
        t.isManual ? 'Yes' : 'No',
        t.notes ?? '',
      ]);
    }

    final csvContent = const ListToCsvConverter().convert(
      rows
          .map(
            (row) => row
                .map((cell) => cell is String ? safeCell(cell) : cell)
                .toList(),
          )
          .toList(),
    );

    await _share(utf8.encode(csvContent), 'csv');
  }

  Future<void> exportToPdf({
    WalletKey? wallet,
    Iterable<SmsSimOption> activeSims = const [],
  }) async {
    final records = await _db.getTransactions();
    final overview = WalletOverview(records, activeSims: activeSims);
    final List<Transaction> transactions = overview.recordsFor(wallet);
    final categories = await _db.getCategories();
    final categoryMap = {for (final c in categories) c.id: c.name};

    final pdf = pw.Document();

    final dateFormat = DateFormat('dd MMM yyyy, hh:mm a');

    // Add transaction list pages
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => [
          pw.Header(
            level: 0,
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Budget Boss Financial Statement',
                  style: pw.TextStyle(
                    fontSize: 20,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  DateFormat('dd/MM/yyyy').format(DateTime.now()),
                  style: const pw.TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            'Wallet: ${wallet == null ? 'All Wallets' : overview.label(wallet).replaceAll('•', '-')}',
          ),
          pw.Text(
            'Total Transactions: ${transactions.length}',
            style: const pw.TextStyle(fontSize: 12),
          ),
          pw.SizedBox(height: 16),
          pw.TableHelper.fromTextArray(
            headers: [
              'Date',
              'Merchant',
              'Amount',
              'Type',
              'Category',
              'Wallet',
            ],
            data: transactions
                .map(
                  (t) => [
                    dateFormat.format(t.date),
                    t.merchant,
                    'GHS ${t.amount.toStringAsFixed(2)}',
                    t.type.name.toUpperCase(),
                    categoryMap[t.categoryId] ?? t.categoryId,
                    WalletKey.forTransaction(
                      t,
                    ).label(const []).replaceAll('•', '-'),
                  ],
                )
                .toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            cellAlignment: pw.Alignment.centerLeft,
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellHeight: 24,
          ),
        ],
      ),
    );

    await _share(await pdf.save(), 'pdf');
  }
}
