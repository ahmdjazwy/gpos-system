import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/models.dart';
import 'barcodes.dart';
import 'money.dart';

/// ملفات PDF: إيصال بيع وملصقات باركود.
class PdfDocuments {
  const PdfDocuments._();

  /// إيصال بيع بمقاس رول 80 ملم.
  static Future<pw.Document> receipt({
    required Sale sale,
    required String storeName,
    required String footer,
    String? phone,
    String? address,
    String? customerName,
    String? customerPhone,
    String? deliveryAddress,
  }) async {
    final doc = pw.Document();
    final time = DateFormat('yyyy/MM/dd HH:mm').format(sale.dateTime);
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80,
        margin: const pw.EdgeInsets.all(8),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Text(storeName,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            if (phone != null && phone.isNotEmpty)
              pw.Text(phone, textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 9)),
            if (address != null && address.isNotEmpty)
              pw.Text(address, textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 9)),
            pw.Divider(),
            pw.Text('فاتورة رقم ${sale.number}',
                style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
            pw.Text(time, style: const pw.TextStyle(fontSize: 9)),
            pw.Text('الكاشير: ${sale.userName}', style: const pw.TextStyle(fontSize: 9)),
            if (customerName != null && customerName.isNotEmpty)
              pw.Text('الزبون: $customerName', style: const pw.TextStyle(fontSize: 9)),
            if (customerPhone != null && customerPhone.isNotEmpty)
              pw.Text('تلفون الزبون: $customerPhone', style: const pw.TextStyle(fontSize: 9)),
            if (deliveryAddress != null && deliveryAddress.isNotEmpty)
              pw.Text('العنوان: $deliveryAddress', style: const pw.TextStyle(fontSize: 9)),
            if (sale.hasFulfillment)
              pw.Text('${sale.fulfillmentLabel} · ${sale.fulfillmentStatusLabel}',
                  style: const pw.TextStyle(fontSize: 9)),
            pw.Divider(),
            for (final item in sale.items)
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                    child: pw.Text(
                      '${item.name} × ${item.qty.toStringAsFixed(item.qty % 1 == 0 ? 0 : 1)}',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ),
                  pw.Text(Money.fmt(item.net), style: const pw.TextStyle(fontSize: 9)),
                ],
              ),
            pw.Divider(),
            if (sale.discount > 0)
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('الخصم', style: const pw.TextStyle(fontSize: 9)),
                  pw.Text(Money.fmt(sale.discount), style: const pw.TextStyle(fontSize: 9)),
                ],
              ),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('الإجمالي',
                    style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                pw.Text(Money.fmtCurrency(sale.total),
                    style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
              ],
            ),
            pw.Text('الدفع: ${sale.payMethod}', style: const pw.TextStyle(fontSize: 9)),
            if (sale.change > 0)
              pw.Text('الباقي: ${Money.fmtCurrency(sale.change)}',
                  style: const pw.TextStyle(fontSize: 9)),
            pw.Divider(),
            pw.Text(footer,
                textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 9)),
          ],
        ),
      ),
    );
    return doc;
  }

  /// ورقة ملصقات باركود A4: كل صنف بعدد نسخ.
  static Future<pw.Document> labels({
    required List<Product> products,
    required Map<String, int> copies,
    required String storeName,
  }) async {
    final doc = pw.Document();
    final entries = <Product>[];
    for (final product in products) {
      final count = copies[product.id] ?? 1;
      for (var i = 0; i < count; i++) {
        entries.add(product);
      }
    }

    const perRow = 4;
    final rows = <List<Product>>[];
    for (var i = 0; i < entries.length; i += perRow) {
      rows.add(entries.sublist(i, i + perRow > entries.length ? entries.length : i + perRow));
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(18),
        build: (context) => [
          pw.Text(storeName,
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 8),
          pw.Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final product in entries)
                pw.Container(
                  width: 120,
                  padding: const pw.EdgeInsets.all(4),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey400, width: 0.5),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Text(product.name,
                          maxLines: 1,
                          style: const pw.TextStyle(fontSize: 7)),
                      pw.Text(Money.fmt(product.price),
                          style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                      if ((product.barcode ?? '').isNotEmpty &&
                          Barcodes.isValidEan13(product.barcode!))
                        pw.BarcodeWidget(
                          barcode: pw.Barcode.ean13(),
                          data: product.barcode!,
                          width: 108,
                          height: 30,
                          drawText: true,
                          textStyle: const pw.TextStyle(fontSize: 6),
                        )
                      else
                        pw.Text('بدون باركود صحيح', style: const pw.TextStyle(fontSize: 6)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
    return doc;
  }
}
