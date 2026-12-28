/// ورقة تفاصيل الصنف: صورة الصنف وبياناته، وزر إضافة سريع للسلة.
library;

import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../theme/app_theme.dart';

/// تفتح ورقة سفلية فيها صورة الصنف وسعره ومخزونه وباقي بياناته.
Future<void> showProductSheet(
  BuildContext context,
  Product product, {
  bool isAdmin = false,
  VoidCallback? onAdd,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      final colors = sheetContext.gc;
      final image = product.imagePath;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 96,
                      height: 96,
                      child: image != null && File(image).existsSync()
                          ? Image.file(File(image), fit: BoxFit.cover)
                          : Container(
                              color: colors.background,
                              child: const Icon(Icons.inventory_2_outlined,
                                  size: 34, color: AppColors.muted),
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(product.name,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        Text(
                          Money.fmtCurrency(product.price),
                          style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: colors.accent),
                        ),
                        const SizedBox(height: 4),
                        Text(product.category,
                            style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _row(L.tr('الكمية في المخزن:'),
                  product.trackStock
                      ? (product.stock <= 0
                          ? L.tr('خلص من المخزون')
                          : product.stock.toStringAsFixed(product.stock % 1 == 0 ? 0 : 1))
                      : L.tr('بدون تتبع')),
              _row(L.tr('الوحدة'), L.tr(product.unit)),
              if (product.byWeight) _row(L.tr('يُباع بالوزن (كجم)'), L.tr('نعم')),
              if (product.barcode != null && product.barcode!.isNotEmpty)
                _row(L.tr('الباركود'), product.barcode!),
              if (isAdmin) _row(L.tr('الكلفة'), Money.fmtCurrency(product.cost)),
              const SizedBox(height: 16),
              if (onAdd != null)
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    onAdd();
                  },
                  icon: const Icon(Icons.add_shopping_cart),
                  label: Text(L.tr('أضف للسلة')),
                ),
            ],
          ),
        ),
      );
    },
  );
}

Widget _row(String label, String value) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ),
        Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
      ],
    ),
  );
}
