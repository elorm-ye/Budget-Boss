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

  Future<void> exportToCsv({WalletKey? wallet, Iterable<SmsSimOption> activeSims = const []}) async {
    final records = await _db.getTransactions();
    final overview = WalletOverview(records, activeSims: activeSims);
    final List<Transaction> transactions = overview.recordsFor(wallet);
    
    final List<List<dynamic>> rows = [
      ['Date', 'Merchant', 'Amount (GHS)', 'Type', 'Category ID', 'Provider', 'Wallet', 'Manual Entry', 'Notes']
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
        t.notes ?? ''
      ]);
    }

    final csvContent = const ListToCsvConverter().convert(rows);
    
    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/budget_boss_transactions.csv');
    await file.writeAsString(csvContent);

    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'Exported Transactions CSV from Budget Boss',
    );
  }

  Future<void> exportToPdf({WalletKey? wallet, Iterable<SmsSimOption> activeSims = const []}) async {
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
                pw.Text('Budget Boss Financial Statement', 
                  style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
                pw.Text(DateFormat('dd/MM/yyyy').format(DateTime.now()),
                  style: const pw.TextStyle(fontSize: 12)),
              ],
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Text('Wallet: ${wallet == null ? 'All Wallets' : overview.label(wallet).replaceAll('•', '-')}'),
          pw.Text('Total Transactions: ${transactions.length}',
            style: const pw.TextStyle(fontSize: 12)),
          pw.SizedBox(height: 16),
          pw.TableHelper.fromTextArray(
            headers: ['Date', 'Merchant', 'Amount', 'Type', 'Category', 'Wallet'],
            data: transactions.map((t) => [
              dateFormat.format(t.date),
              t.merchant,
              'GHS ${t.amount.toStringAsFixed(2)}',
              t.type.name.toUpperCase(),
              categoryMap[t.categoryId] ?? t.categoryId,
              WalletKey.forTransaction(t).label(const []).replaceAll('•', '-')
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            cellAlignment: pw.Alignment.centerLeft,
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellHeight: 24,
          ),
        ],
      ),
    );

    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/budget_boss_statement.pdf');
    await file.writeAsBytes(await pdf.save());

    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'Exported Transactions PDF Statement from Budget Boss',
    );
  }
}
