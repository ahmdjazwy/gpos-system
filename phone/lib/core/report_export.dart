import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/repositories.dart';
import 'money.dart';

/// تصدير تقرير اليوم: ملف CSV يفتح في Excel، وملف PDF للطباعة أو الإرسال.
class ReportExport {
  const ReportExport._();

  static Future<pw.Font> _kufi() async {
    final data = await rootBundle.load('assets/fonts/NotoKufiArabic-Regular.ttf');
    return pw.Font.ttf(data);
  }

  static String _csvCell(Object? value) {
    final text = '${value ?? ''}'.replaceAll('"', '""');
    return '"$text"';
  }

  /// CSV بثلاثة أقسام: الملخص، طرق الدفع، وهامش الأصناف.
  static String csv({
    required SalesSummary summary,
    required List<Map<String, Object?>> margin,
    required DateTime day,
  }) {
    final buffer = StringBuffer();
    buffer.writeln(_csvCell('تقرير يوم ${DateFormat('yyyy/MM/dd').format(day)}'));
    buffer.writeln();
    buffer.writeln([_csvCell('البند'), _csvCell('القيمة')].join(','));
    buffer.writeln([_csvCell('عدد الفواتير'), _csvCell(summary.count)].join(','));
    buffer.writeln([_csvCell('المبيعات'), _csvCell(Money.fmt(summary.revenue))].join(','));
    buffer.writeln([_csvCell('المرتجعات'), _csvCell(Money.fmt(summary.refunds))].join(','));
    buffer.writeln([_csvCell('الصافي'), _csvCell(Money.fmt(summary.netRevenue))].join(','));
    buffer.writeln([_csvCell('الخصومات'), _csvCell(Money.fmt(summary.discount))].join(','));
    buffer.writeln([_csvCell('الضريبة'), _csvCell(Money.fmt(summary.tax))].join(','));
    buffer.writeln([_csvCell('الكلفة'), _csvCell(Money.fmt(summary.cost))].join(','));
    buffer.writeln([_csvCell('الربح'), _csvCell(Money.fmt(summary.profit))].join(','));
    buffer
        .writeln([_csvCell('هامش الربح %'), _csvCell(summary.marginPercent.toStringAsFixed(1))].join(','));
    buffer.writeln();
    buffer.writeln([_csvCell('طريقة الدفع'), _csvCell('المبلغ')].join(','));
    for (final entry in summary.byPayMethod.entries) {
      buffer.writeln([_csvCell(entry.key), _csvCell(Money.fmt(entry.value))].join(','));
    }
    buffer.writeln();
    buffer
        .writeln([_csvCell('الصنف'), _csvCell('كمية'), _csvCell('صافي'), _csvCell('كلفة'), _csvCell('ربح')]
            .join(','));
    for (final row in margin) {
      final net = (row['net'] as num?)?.toInt() ?? 0;
      final cost = (row['cost'] as num?)?.toInt() ?? 0;
      buffer.writeln([
        _csvCell(row['name']),
        _csvCell(row['qty']),
        _csvCell(Money.fmt(net)),
        _csvCell(Money.fmt(cost)),
        _csvCell(Money.fmt(net - cost)),
      ].join(','));
    }
    return buffer.toString();
  }

  static Future<File> writeCsv(String content, DateTime day) async {
    final dir = await getTemporaryDirectory();
    final name = 'gpos-report-${DateFormat('yyyyMMdd').format(day)}.csv';
    final file = File('${dir.path}/$name');
    await file.writeAsString(content, flush: true);
    return file;
  }

  static Future<File> writePdf({
    required SalesSummary summary,
    required List<Map<String, Object?>> margin,
    required DateTime day,
    required String storeName,
  }) async {
    final font = await _kufi();
    final doc = pw.Document();
    final style = pw.TextStyle(font: font, fontSize: 10);
    final bold = pw.TextStyle(font: font, fontSize: 12, fontWeight: pw.FontWeight.bold);
    String line(String label, String value) => '$label: $value';

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Text(storeName, style: pw.TextStyle(font: font, fontSize: 16)),
          pw.Text('تقرير يوم ${DateFormat('yyyy/MM/dd').format(day)}', style: bold),
          pw.Divider(),
          pw.Text(line('عدد الفواتير', '${summary.count}'), style: style),
          pw.Text(line('المبيعات', Money.fmt(summary.revenue)), style: style),
          pw.Text(line('المرتجعات', Money.fmt(summary.refunds)), style: style),
          pw.Text(line('الصافي', Money.fmt(summary.netRevenue)), style: style),
          pw.Text(line('الخصومات', Money.fmt(summary.discount)), style: style),
          pw.Text(line('الضريبة', Money.fmt(summary.tax)), style: style),
          pw.Text(line('الكلفة', Money.fmt(summary.cost)), style: style),
          pw.Text(line('الربح', Money.fmt(summary.profit)), style: style),
          pw.Text(line('هامش الربح', '${summary.marginPercent.toStringAsFixed(1)}%'), style: style),
          pw.SizedBox(height: 12),
          pw.Text('طرق الدفع', style: bold),
          for (final entry in summary.byPayMethod.entries)
            pw.Text(line(entry.key, Money.fmt(entry.value)), style: style),
          pw.SizedBox(height: 12),
          pw.Text('هامش ربح الأصناف', style: bold),
          pw.TableHelper.fromTextArray(
            headerStyle: bold,
            cellStyle: style,
            headers: ['الصنف', 'كمية', 'صافي', 'كلفة', 'ربح'],
            data: [
              for (final row in margin)
                [
                  '${row['name'] ?? ''}',
                  '${row['qty'] ?? 0}',
                  Money.fmt((row['net'] as num?)?.toInt() ?? 0),
                  Money.fmt((row['cost'] as num?)?.toInt() ?? 0),
                  Money.fmt(((row['net'] as num?)?.toInt() ?? 0) -
                      ((row['cost'] as num?)?.toInt() ?? 0)),
                ],
            ],
          ),
        ],
      ),
    );
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/gpos-report-${DateFormat('yyyyMMdd').format(day)}.pdf');
    await file.writeAsBytes(await doc.save(), flush: true);
    return file;
  }
}
