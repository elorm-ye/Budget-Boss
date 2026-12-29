import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Only report fields cross the isolate boundary. No database, SMS bodies,
/// receipt paths, plugin handles or credentials are passed to the worker.
class StatementPdfInput {
  final String generatedDate;
  final String walletLabel;
  final List<List<String>> transactions;
  final ByteData regularFont;
  final ByteData boldFont;

  const StatementPdfInput({
    required this.generatedDate,
    required this.walletLabel,
    required this.transactions,
    required this.regularFont,
    required this.boldFont,
  });
}

const statementRowsPerPage = 28;
const _headers = ['Date', 'Merchant', 'Amount', 'Type', 'Category', 'Wallet'];
// A4 portrait minus two 32-point margins is 531.27 points.
const _widths = <double>[100, 113, 76, 41, 85, 115];
const _chunkSizes = [24, 24, 18, 9, 18, 25];
const _rowHeight = 22.0;

/// Noto Sans Statement-Regular contains these Unicode ranges. Escape missing
/// glyphs (e.g. emoji) and invisible formatting characters explicitly rather
/// than losing them or provoking unsupported-glyph work in the renderer.
String statementText(String value) {
  final result = StringBuffer();
  for (final rune in value.runes) {
    if (rune == 0x0a || rune == 0x0d || rune == 0x09) {
      result.write(' ');
    } else if (rune >= 0x20 && rune <= 0x7e ||
        rune >= 0xa0 && rune <= 0x36f && rune != 0xad ||
        rune >= 0x1e00 && rune <= 0x1eff ||
        rune >= 0x2000 && rune <= 0x2027 && rune != 0x200b &&
            rune != 0x200c && rune != 0x200d && rune != 0x200e && rune != 0x200f ||
        rune >= 0x2030 && rune <= 0x205e ||
        rune >= 0x20a0 && rune <= 0x20bf) {
      result.writeCharCode(rune);
    } else {
      result.write('[U+${rune.toRadixString(16).toUpperCase()}]');
    }
  }
  return result.toString();
}

List<String> _chunks(String value, int width) {
  final runes = statementText(value).runes.toList();
  if (runes.isEmpty) return [''];
  return [
    for (var start = 0; start < runes.length; start += width)
      String.fromCharCodes(runes.skip(start).take(width)),
  ];
}

/// Every logical record yields one or more bounded-height physical rows. Long
/// descriptions remain in continuation rows (no truncation or duplicated sums).
Iterable<List<String>> statementRows(Iterable<List<String>> records) sync* {
  for (final record in records) {
    if (record.length != _widths.length) throw ArgumentError('Invalid statement row');
    final columns = [
      for (var i = 0; i < record.length; i++) _chunks(record[i], _chunkSizes[i]),
    ];
    final lines = columns.fold<int>(1, (n, c) => c.length > n ? c.length : n);
    for (var line = 0; line < lines; line++) {
      yield [for (final column in columns) line < column.length ? column[line] : ''];
    }
  }
}

/// A finite page list avoids MultiPage repeatedly attempting an oversized
/// table row, and the fixed cells prevent intrinsic-width remeasurement of a
/// whole transaction history on every page. Runs in a worker isolate.
Future<Uint8List> buildStatementPdf(StatementPdfInput input) async {
  final regular = pw.Font.ttf(input.regularFont);
  final bold = pw.Font.ttf(input.boldFont);
  final document = pw.Document(theme: pw.ThemeData.withFont(base: regular, bold: bold));
  final rows = statementRows(input.transactions).toList(growable: false);
  final pageCount = rows.isEmpty ? 1 : (rows.length + statementRowsPerPage - 1) ~/ statementRowsPerPage;
  for (var pageIndex = 0; pageIndex < pageCount; pageIndex++) {
    final page = pageIndex + 1;
    final pageRows = rows.skip(pageIndex * statementRowsPerPage).take(statementRowsPerPage).toList(growable: false);
    document.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('Budget Boss Financial Statement', style: pw.TextStyle(font: bold, fontSize: 19)),
          pw.SizedBox(height: 6),
          pw.Text('Generated: ${statementText(input.generatedDate)}', style: const pw.TextStyle(fontSize: 10)),
          pw.SizedBox(height: 3),
          pw.SizedBox(height: 15, width: 530, child: pw.FittedBox(
            alignment: pw.Alignment.centerLeft, fit: pw.BoxFit.scaleDown,
            child: pw.Text('Wallet: ${statementText(input.walletLabel)}', style: const pw.TextStyle(fontSize: 11), softWrap: false),
          )),
          pw.Text('Total Transactions: ${input.transactions.length}', style: const pw.TextStyle(fontSize: 10)),
          pw.SizedBox(height: 9),
          _row(_headers, regular, bold, isHeader: true),
          for (var i = 0; i < pageRows.length; i++)
            _row(pageRows[i], regular, bold, shade: i.isOdd),
          if (pageRows.isEmpty) pw.Padding(
            padding: const pw.EdgeInsets.all(10),
            child: pw.Text('No transactions in this selection.', style: const pw.TextStyle(fontSize: 11)),
          ),
          pw.Spacer(),
          pw.Align(alignment: pw.Alignment.centerRight,
            child: pw.Text('Page $page of $pageCount', style: const pw.TextStyle(fontSize: 9))),
        ],
      ),
    ));
  }
  return document.save();
}

pw.Widget _row(List<String> values, pw.Font regular, pw.Font bold, {bool isHeader = false, bool shade = false}) {
  return pw.Container(
    height: _rowHeight,
    decoration: pw.BoxDecoration(color: isHeader ? PdfColors.grey300 : shade ? PdfColors.grey100 : PdfColors.white,
      border: const pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300, width: .3))),
    child: pw.Row(children: [
      for (var i = 0; i < values.length; i++)
        pw.Container(width: _widths[i], height: _rowHeight,
          padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
          alignment: pw.Alignment.centerLeft,
          child: values[i].trim().isEmpty
            ? pw.SizedBox()
            : pw.FittedBox(fit: pw.BoxFit.scaleDown, alignment: pw.Alignment.centerLeft,
            child: pw.Text(values[i], softWrap: false, maxLines: 1,
              style: pw.TextStyle(font: isHeader ? bold : regular, fontSize: 9))),
        ),
    ]),
  );
}
