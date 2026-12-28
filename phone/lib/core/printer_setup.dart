// اختيار الطابعة: نحفظ آخر طابعة استخدمها الكاشير، ونطبع عليها مباشرة،
// ولو ما فيه طابعة محفوظة نفتح نافذة الطباعة العادية.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import 'i18n.dart';

/// مفتاح الإعداد اللي يحفظ اسم الطابعة (فاضي = نافذة النظام).
const String kPrinterSetting = 'printer_name';

/// أسماء الطابعات المتاحة على الجهاز (فاضية لو ما فيه ولا وحدة أو صار خطأ).
Future<List<Printer>> listPrinters() async {
  try {
    return await Printing.listPrinters();
  } catch (_) {
    return const <Printer>[];
  }
}

/// يطبع على الطابعة المحفوظة لو موجودة، وإلا يفتح نافذة النظام.
/// يرجّع true لو طبع مباشرة على الطابعة المحفوظة.
Future<bool> printOnSavedPrinter({
  required String printerName,
  required String jobName,
  required Future<Uint8List> Function() build,
}) async {
  final wanted = printerName.trim();
  if (wanted.isNotEmpty) {
    final printers = await listPrinters();
    for (final printer in printers) {
      if (printer.name == wanted) {
        await Printing.directPrintPdf(
          printer: printer,
          name: jobName,
          onLayout: (_) => build(),
        );
        return true;
      }
    }
  }
  await Printing.layoutPdf(name: jobName, onLayout: (_) => build());
  return false;
}

/// حوار اختيار الطابعة. يرجّع الاسم المختار (فاضي = نافذة النظام)، أو null لو ألغى.
Future<String?> pickPrinter(BuildContext context, {required String current}) async {
  final printers = await listPrinters();
  if (!context.mounted) return null;
  return showDialog<String>(
    context: context,
    builder: (dialogContext) {
      String selected = current;
      return StatefulBuilder(
        builder: (dialogContext, setLocal) => AlertDialog(
          title: Text(L.tr('اختر الطابعة')),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (printers.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      L.tr('ما لقينا طابعة متصلة. تقدر تطبع من نافذة النظام.'),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                RadioListTile<String>(
                  value: '',
                  groupValue: selected,
                  onChanged: (value) => setLocal(() => selected = value ?? ''),
                  dense: true,
                  title: Text(L.tr('نافذة طباعة النظام'), style: const TextStyle(fontSize: 13)),
                ),
                for (final printer in printers)
                  RadioListTile<String>(
                    value: printer.name,
                    groupValue: selected,
                    onChanged: (value) => setLocal(() => selected = value ?? ''),
                    dense: true,
                    title: Text(printer.name, style: const TextStyle(fontSize: 13)),
                    subtitle: Text(
                      [
                        if (printer.isDefault) L.tr('الافتراضية'),
                        if (printer.isAvailable) L.tr('متصلة') else L.tr('مو متصلة'),
                      ].join(' · '),
                      style: const TextStyle(fontSize: 10.5),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(L.tr('إلغاء')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(selected),
              child: Text(L.tr('حفظ')),
            ),
          ],
        ),
      );
    },
  );
}
