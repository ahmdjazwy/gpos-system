/// ملصقات الباركود: تجهيز وطباعة ملصقات الأصناف.
library;
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../../core/barcodes.dart';
import '../../core/pdf_documents.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// ملصقات باركود للأصناف: اختيار الأصناف وعدد النسخ ثم طباعة أو مشاركة PDF.
class LabelsScreen extends StatefulWidget {
  const LabelsScreen({super.key});

  @override
  State<LabelsScreen> createState() => _LabelsScreenState();
}

class _LabelsScreenState extends State<LabelsScreen> {
  final Set<String> _selected = {};
  final Map<String, int> _copies = {};

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final products = state.productList;
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('ملصقات باركود'))),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
        itemCount: products.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final product = products[index];
          final hasBarcode = (product.barcode ?? '').isNotEmpty &&
              Barcodes.isValidEan13(product.barcode!);
          return CheckboxListTile(
            value: _selected.contains(product.id),
            onChanged: hasBarcode
                ? (value) => setState(() {
                      if (value == true) {
                        _selected.add(product.id);
                        _copies.putIfAbsent(product.id, () => 4);
                      } else {
                        _selected.remove(product.id);
                      }
                    })
                : null,
            title: Text(product.name, style: const TextStyle(fontSize: 13)),
            subtitle: Text(
              hasBarcode ? product.barcode! : L.tr('لا باركود صحيح — أضفه من تعديل الصنف'),
              style: TextStyle(
                fontSize: 10.5,
                color: hasBarcode ? AppColors.muted : AppColors.danger,
              ),
            ),
            secondary: hasBarcode
                ? SizedBox(
                    width: 56,
                    child: TextField(
                      controller: TextEditingController(
                          text: '${_copies[product.id] ?? 4}'),
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(isDense: true, labelText: L.tr('نسخ')),
                      onChanged: (value) =>
                          _copies[product.id] = int.tryParse(value) ?? 1,
                    ),
                  )
                : null,
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _selected.isEmpty ? null : () => _print(context),
        backgroundColor: context.gc.accent,
        icon: const Icon(Icons.print, color: Colors.white),
        label: Text('${L.tr('طباعة (')}${_selected.length})',
            style: const TextStyle(color: Colors.white)),
      ),
    );
  }

  Future<void> _print(BuildContext context) async {
    final state = context.read<AppState>();
    final products = state.productList
        .where((product) => _selected.contains(product.id))
        .toList();
    final doc = await PdfDocuments.labels(
      products: products,
      copies: _copies,
      storeName: state.storeName,
    );
    await Printing.layoutPdf(
      name: 'GPOS-labels',
      onLayout: (format) => doc.save(),
    );
  }
}

/// فتح شاشة الملصقات.
Future<void> openLabels(BuildContext context) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const LabelsScreen()),
  );
}

/// حاصل جمع نسخ صنف (يُستخدم في الاختبارات).
int copiesOf(Product product, Map<String, int> copies) => copies[product.id] ?? 1;
