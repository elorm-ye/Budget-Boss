import 'dart:io';

import 'package:budget_boss/services/statement_pdf.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

Future<StatementPdfInput> inputFor(List<List<String>> records, {String wallet = 'All Wallets'}) async {
  return StatementPdfInput(
    generatedDate: '29/12/2026', walletLabel: wallet, transactions: records,
    regularFont: ByteData.sublistView(await File('assets/fonts/Statement-Regular.ttf').readAsBytes()),
    boldFont: ByteData.sublistView(await File('assets/fonts/Outfit-Bold.ttf').readAsBytes()),
  );
}

Future<String> extract(Uint8List data) async {
  final directory = await Directory.systemTemp.createTemp('statement-test-');
  try {
    final file = await File('${directory.path}/report.pdf').writeAsBytes(data);
    // Poppler parses the actual generated file; a PDF signature alone does
    // not prove that page contents, fonts, and every transaction survived.
    final result = await Process.run('pdftotext', ['-layout', file.path, '-']);
    expect(result.exitCode, 0, reason: 'PDF could not be parsed');
    return result.stdout as String;
  } finally {
    await directory.delete(recursive: true);
  }
}

void main() {
  test('empty wallet generates a readable one-page statement', () async {
    final data = await compute(buildStatementPdf, await inputFor([], wallet: 'Telecel Cash'));
    final text = await extract(data);
    expect(text, contains('Wallet: Telecel Cash'));
    expect(text, contains('Total Transactions: 0'));
    expect(text, contains('No transactions in this selection.'));
    expect(text, contains('Page 1 of 1'));
  });

  test('large transaction history produces finite readable pages without dropping records', () async {
    final records = [for (var i = 0; i < 2000; i++) [
      '29 Dec 2026, 10:20 PM', 'Fixture${i.toString().padLeft(4, '0')}',
      'GHS 123.45', 'DEBIT', 'Food & Groceries', 'MTN MoMo - SIM 1',
    ]];
    final data = await compute(buildStatementPdf, await inputFor(records)).timeout(const Duration(seconds: 90));
    final text = await extract(data);
    expect(text, contains('Total Transactions: 2000'));
    final pages = (2000 / statementRowsPerPage).ceil();
    expect(text, contains('Page $pages of $pages'));
    expect(RegExp(r'Fixture\d{4}').allMatches(text).length, 2000);
    for (var i = 0; i < records.length; i++) {
      expect(text, contains('Fixture${i.toString().padLeft(4, '0')}'));
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('blank cells and whitespace-only continuation segments render safely', () async {
    final text = await extract(await compute(buildStatementPdf, await inputFor([
      ['', 'Blank fields fixture', 'GHS 1.00', 'DEBIT', '   ', '']
    ])));
    expect(text, contains('Blank fields fixture'));
    expect(text, contains('GHS 1.00'));
    expect(text, contains('Total Transactions: 1'));
  }));

  test('very long names continue across bounded rows; non-Latin glyphs are explicit', () async {
    final longName = '${List.filled(1008, 'a').join()} EndOfMerchant Ɛ ɔ ₵ 😀';
    final records = [['29 Dec 2026, 10:20 PM', longName, 'GHS 14.35', 'DEBIT', 'Category', 'Telecel']];
    final rows = statementRows(records).toList();
    expect(rows.length, greaterThan(statementRowsPerPage));
    expect(rows.map((r) => r[1]).join(), statementText(longName));
    expect(rows.where((r) => r[2].isNotEmpty).length, 1);
    expect(statementText('Ɛ ɔ ₵ 😀'), 'Ɛ ɔ ₵ [U+1F600]');
    final text = await extract(await compute(buildStatementPdf, await inputFor(records)));
    expect(text, contains('EndOfMerchant'));
    expect(text, contains('GHS 14.35'));
    expect(text, contains('Page 2 of 2'));
  });
}
