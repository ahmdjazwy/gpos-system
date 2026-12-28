/// استيراد الأصناف من ملف CSV (إكسل) — لمحل عنده مئات الأصناف.
///
/// الملف يقبل رؤوس عربية أو إنجليزية، والفاصلة أو الفاصلة المنقوطة أو التاب.
/// الأعمدة المطلوبة: الاسم والسعر. الباقي اختياري.
library;

import 'dart:convert';
import 'dart:io';

import '../data/models.dart';

/// نتيجة قراءة ملف الاستيراد.
class ImportPreview {
  const ImportPreview({
    required this.products,
    required this.skipped,
    required this.errors,
  });

  final List<Product> products;

  /// أسطر اتجاهلت (بدون اسم أو بسعر غير صالح).
  final int skipped;

  /// رسائل مختصرة للأخطاء (أول 5).
  final List<String> errors;

  bool get ok => products.isNotEmpty;
}

class CsvImport {
  const CsvImport._();

  /// أسماء الأعمدة المقبولة (عربي وإنجليزي).
  static const Map<String, List<String>> _aliases = {
    'name': ['name', 'item', 'product', 'الاسم', 'اسم', 'الصنف', 'اسم الصنف'],
    'price': ['price', 'sell', 'selling', 'السعر', 'سعر', 'سعر البيع', 'سعر بيع'],
    'cost': ['cost', 'buy', 'التكلفة', 'سعر التكلفة', 'كلفة', 'الشراء'],
    'stock': ['stock', 'qty', 'quantity', 'الكمية', 'كمية', 'المخزون'],
    'category': ['category', 'cat', 'group', 'القسم', 'قسم', 'التصنيف'],
    'barcode': ['barcode', 'code', 'bar', 'الباركود', 'كود', 'الرمز'],
    'unit': ['unit', 'الوحدة', 'وحدة'],
    'min': ['min', 'min_stock', 'الحد الأدنى', 'حد أدنى'],
  };

  /// يقرأ الملف ويرجّع الأصناف الجاهزة (بدون لمس قاعدة البيانات).
  static Future<ImportPreview> readFile(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      return const ImportPreview(products: [], skipped: 0, errors: ['الملف غير موجود']);
    }
    var text = await file.readAsString(encoding: utf8);
    // إكسل العربي أحياناً يحفظ UTF-16 أو مع BOM.
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    return parse(text);
  }

  /// يقرأ نص CSV ويرجّع الأصناف.
  static ImportPreview parse(String text) {
    final lines = const LineSplitter()
        .convert(text)
        .where((line) => line.trim().isNotEmpty)
        .toList();
    if (lines.length < 2) {
      return const ImportPreview(products: [], skipped: 0, errors: ['الملف فاضي']);
    }
    final delimiter = _detectDelimiter(lines.first);
    final header = _split(lines.first, delimiter).map(_normalizeHeader).toList();
    final index = <String, int>{};
    for (final entry in _aliases.entries) {
      for (var i = 0; i < header.length; i++) {
        if (entry.value.contains(header[i])) {
          index.putIfAbsent(entry.key, () => i);
          break;
        }
      }
    }
    if (!index.containsKey('name') || !index.containsKey('price')) {
      return const ImportPreview(
        products: [],
        skipped: 0,
        errors: ['الملف لازم يكون فيه عمود للاسم وعمود للسعر'],
      );
    }

    final products = <Product>[];
    final errors = <String>[];
    var skipped = 0;
    for (var i = 1; i < lines.length; i++) {
      final cells = _split(lines[i], delimiter);
      String cell(String key) {
        final at = index[key];
        if (at == null || at >= cells.length) return '';
        return cells[at].trim();
      }

      final name = cell('name');
      final price = _parseMoney(cell('price'));
      if (name.isEmpty || price == null || price <= 0) {
        skipped++;
        if (errors.length < 5) errors.add('سطر ${i + 1}: اسم أو سعر غير صالح');
        continue;
      }
      final cost = _parseMoney(cell('cost')) ?? 0;
      final stock = _parseNumber(cell('stock')) ?? 0;
      final minStock = _parseNumber(cell('min')) ?? 0;
      final barcode = cell('barcode');
      products.add(Product(
        id: 'p-imp-${DateTime.now().microsecondsSinceEpoch}-$i',
        name: name,
        price: price,
        cost: cost,
        stock: stock,
        minStock: minStock,
        category: cell('category').isEmpty ? 'عام' : cell('category'),
        trackStock: true,
        barcode: barcode.isEmpty ? null : barcode,
        unit: cell('unit').isEmpty ? 'قطعة' : cell('unit'),
      ));
    }
    return ImportPreview(products: products, skipped: skipped, errors: errors);
  }

  /// نموذج ملف جاهز للمستخدم.
  static String template() {
    return 'الاسم,السعر,التكلفة,الكمية,القسم,الباركود,الوحدة\n'
        'عصير برتقال,3.500,2.000,24,مشروبات,6251234567890,قطعة\n'
        'جبن مثلثات,7.000,5.250,12,ألبان,,قطعة\n';
  }

  static String _detectDelimiter(String headerLine) {
    if (headerLine.contains(';')) return ';';
    if (headerLine.contains('\t')) return '\t';
    return ',';
  }

  static List<String> _split(String line, String delimiter) {
    // دعم علامات التنصيص البسيطة "نص, فيه فاصلة".
    final cells = <String>[];
    final buffer = StringBuffer();
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final char = line[i];
      if (char == '"') {
        quoted = !quoted;
        continue;
      }
      if (char == delimiter && !quoted) {
        cells.add(buffer.toString());
        buffer.clear();
        continue;
      }
      buffer.write(char);
    }
    cells.add(buffer.toString());
    return cells;
  }

  static String _normalizeHeader(String value) =>
      value.trim().toLowerCase().replaceAll('_', ' ').replaceAll('  ', ' ');

  /// يقبل "3.500" و"3,500" و"3500" (بدون كسور يعني دينار كامل).
  static int? _parseMoney(String raw) {
    final text = raw.replaceAll(' ', '').replaceAll('د.ل', '').trim();
    if (text.isEmpty) return null;
    var cleaned = text;
    if (cleaned.contains(',') && cleaned.contains('.')) {
      cleaned = cleaned.replaceAll(',', '');
    } else if (cleaned.contains(',')) {
      final parts = cleaned.split(',');
      // "3,500" يعني ثلاثة ونص، و"3,500,000" فاصلات آلاف.
      cleaned = parts.length == 2 && parts[1].length <= 3
          ? '${parts[0]}.${parts[1]}'
          : cleaned.replaceAll(',', '');
    }
    final value = double.tryParse(cleaned);
    if (value == null) return null;
    return (value * 1000).round();
  }

  static double? _parseNumber(String raw) {
    final text = raw.replaceAll(' ', '').trim();
    if (text.isEmpty) return null;
    return double.tryParse(text.replaceAll(',', '.'));
  }
}
