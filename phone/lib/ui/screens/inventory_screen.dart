/// المخزون: إضافة وتعديل الأصناف، الأسعار، الحد الأدنى، الباركود، والوزن.
library;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../core/invoice_photos.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/app_state.dart';
import 'package:file_picker/file_picker.dart';

import '../../core/barcodes.dart';
import '../../core/csv_import.dart';
import '../theme/app_theme.dart';
import 'labels_screen.dart';
import '../../core/i18n.dart';

/// المخزون: قائمة الأصناف، إضافة وتعديل، وترتيب حسب الصلاحية أو تاريخ الإضافة.
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  /// أبجدي · قرب الانتهاء · الأحدث إضافة.
  String _sort = 'name';

  List<Product> _sorted(List<Product> products) {
    final list = [...products];
    switch (_sort) {
      case 'expiry':
        // الأقرب انتهاءً أولاً (والمنتهي قبل الكل)، وبدون تاريخ آخر القائمة.
        list.sort((a, b) {
          if (a.expiryDate == null && b.expiryDate == null) return a.name.compareTo(b.name);
          if (a.expiryDate == null) return 1;
          if (b.expiryDate == null) return -1;
          final byDate = a.expiryDate!.compareTo(b.expiryDate!);
          return byDate != 0 ? byDate : a.name.compareTo(b.name);
        });
      case 'added':
        list.sort((a, b) {
          final byDate = b.createdAt.compareTo(a.createdAt);
          return byDate != 0 ? byDate : a.name.compareTo(b.name);
        });
      default:
        list.sort((a, b) => a.name.compareTo(b.name));
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final all = state.productList;
    final products = _sorted(all);
    final expired = all.where((product) => product.isExpired).length;
    final soon = all.where((product) => product.isExpiringSoon).length;
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(
        title: Text(L.tr('المخزون')),
        actions: [
          IconButton(
            tooltip: L.tr('ملصقات باركود'),
            icon: const Icon(Icons.qr_code_2),
            onPressed: () => openLabels(context),
          ),
          if (state.isAdmin)
            IconButton(
              tooltip: L.tr('استيراد من ملف'),
              icon: const Icon(Icons.upload_file),
              onPressed: () => _importCsv(context, state),
            ),
          if (state.isAdmin)
            IconButton(
              tooltip: L.tr('صنف جديد'),
              icon: const Icon(Icons.add),
              onPressed: () => _openEditor(context, null),
            ),
        ],
      ),
      body: products.isEmpty
          ? Center(child: Text(L.tr('لا توجد أصناف'), style: const TextStyle(color: AppColors.muted)))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final option in const [
                              ('name', 'أبجدي', Icons.sort_by_alpha),
                              ('expiry', 'قرب الانتهاء', Icons.event_busy),
                              ('added', 'الأحدث إضافة', Icons.fiber_new),
                            ])
                              Padding(
                                padding: const EdgeInsetsDirectional.only(end: 6),
                                child: ChoiceChip(
                                  avatar: Icon(option.$3, size: 15),
                                  label: Text(option.$2, style: const TextStyle(fontSize: 11)),
                                  selected: _sort == option.$1,
                                  onSelected: (_) => setState(() => _sort = option.$1),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (expired > 0 || soon > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '${L.tr('منتهي')}: $expired · ${L.tr('قرب ينتهي')}: $soon',
                            style: const TextStyle(fontSize: 11, color: AppColors.danger),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: products.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final product = products[index];
                return Card(
                  child: ListTile(
                    onTap: state.isAdmin ? () => _openEditor(context, product) : null,
                    title: Text(product.isFavorite ? '⭐ ${product.name}' : product.name,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${product.category} · ${Money.fmtCurrency(product.price)}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        if (product.expiryDate != null)
                          Text(
                            '${L.tr('تاريخ الانتهاء')}: ${_dateLabel(product.expiryDate!)}'
                            '${product.isExpired ? ' · ${L.tr('منتهي')}' : (product.isExpiringSoon ? ' · ${L.tr('قرب ينتهي')}' : '')}',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: product.isExpired
                                  ? AppColors.danger
                                  : (product.isExpiringSoon ? AppColors.gold : AppColors.muted),
                            ),
                          ),
                      ],
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          product.trackStock
                              ? product.stock.toStringAsFixed(product.stock % 1 == 0 ? 0 : 1)
                              : '—',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: product.lowStock ? AppColors.danger : AppColors.ink,
                          ),
                        ),
                        Text(L.tr('الكمية'),
                            style: const TextStyle(fontSize: 9, color: AppColors.muted)),
                      ],
                    ),
                  ),
                );
              },
            ),
                ),
              ],
            ),
    );
  }

  /// استيراد أصناف من ملف CSV مع معاينة قبل الحفظ.
  Future<void> _importCsv(BuildContext context, AppState state) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['csv', 'txt'],
    );
    final path = picked?.files.single.path;
    if (path == null || !context.mounted) return;
    final preview = await CsvImport.readFile(path);
    if (!context.mounted) return;
    if (!preview.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(preview.errors.isEmpty ? L.tr('ما لقينا أصناف في الملف') : preview.errors.first)),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(L.tr('استيراد أصناف من ملف')),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${L.tr('أصناف جاهزة')}: ${preview.products.length}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              if (preview.skipped > 0)
                Text('${L.tr('أسطر اتجاهلت')}: ${preview.skipped}',
                    style: const TextStyle(fontSize: 11, color: AppColors.danger)),
              const SizedBox(height: 8),
              for (final product in preview.products.take(5))
                Text('• ${product.name} · ${Money.fmtCurrency(product.price)} · ${product.stock}',
                    style: const TextStyle(fontSize: 11.5)),
              if (preview.products.length > 5)
                Text('… ${L.tr('وغيرها')}', style: const TextStyle(fontSize: 11)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(L.tr('إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(L.tr('استيراد')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      final count = await state.importProducts(preview.products);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${L.tr('تم استيراد')} $count ${L.tr('صنف')}')),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${L.tr('تعذر الاستيراد:')} $error')),
      );
    }
  }

  Future<void> _openEditor(BuildContext context, Product? product) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ProductEditor(product: product),
    );
  }
}

/// صيغة تاريخ قصيرة للعرض (يوم/شهر/سنة).
String _dateLabel(int millis) {
  final date = DateTime.fromMillisecondsSinceEpoch(millis);
  return '${date.day}/${date.month}/${date.year}';
}

/// نموذج إضافة/تعديل صنف.
class ProductEditor extends StatefulWidget {
  const ProductEditor({super.key, this.product});

  final Product? product;

  @override
  State<ProductEditor> createState() => _ProductEditorState();
}

class _ProductEditorState extends State<ProductEditor> {
  late final TextEditingController _name;
  late final TextEditingController _price;
  late final TextEditingController _cost;
  late final TextEditingController _stock;
  late final TextEditingController _category;
  late final TextEditingController _barcode;
  late bool _trackStock;
  late bool _byWeight;
  late bool _allowOversell;
  late bool _isFavorite;
  String? _imagePath;
  late int _createdAt;
  int? _expiryDate;
  String? _error;

  @override
  void initState() {
    super.initState();
    final product = widget.product;
    _name = TextEditingController(text: product?.name ?? '');
    _price = TextEditingController(text: product == null ? '' : Money.fmt(product.price));
    _cost = TextEditingController(text: product == null ? '' : Money.fmt(product.cost));
    _stock = TextEditingController(text: product == null ? '' : '${product.stock}');
    _category = TextEditingController(text: product?.category ?? 'عام');
    _barcode = TextEditingController(text: product?.barcode ?? '');
    _trackStock = product?.trackStock ?? true;
    _byWeight = product?.byWeight ?? false;
    _allowOversell = product?.allowOversell ?? false;
    _isFavorite = product?.isFavorite ?? false;
    _imagePath = product?.imagePath;
    _createdAt = (product?.createdAt ?? 0) > 0
        ? product!.createdAt
        : DateTime.now().millisecondsSinceEpoch;
    _expiryDate = product?.expiryDate;
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _cost.dispose();
    _stock.dispose();
    _category.dispose();
    _barcode.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final state = context.read<AppState>();
    final name = _name.text.trim();
    final price = Money.parse(_price.text);
    if (name.isEmpty) {
      setState(() => _error = L.tr('اسم الصنف مطلوب'));
      return;
    }
    if (price == null || price <= 0) {
      setState(() => _error = L.tr('أدخل سعراً صحيحاً'));
      return;
    }
    final stock = double.tryParse(_stock.text.trim()) ?? widget.product?.stock ?? 0;
    final product = Product(
      id: widget.product?.id ?? newId('p'),
      name: name,
      price: price,
      cost: Money.parse(_cost.text) ?? 0,
      stock: stock,
      minStock: widget.product?.minStock ?? 0,
      category: _category.text.trim().isEmpty ? 'عام' : _category.text.trim(),
      trackStock: _trackStock,
      barcode: _barcode.text.trim().isEmpty ? null : _barcode.text.trim(),
      imagePath: _imagePath,
      unavailable: widget.product?.unavailable ?? false,
      unit: _byWeight ? L.tr('كجم') : (widget.product?.unit ?? 'قطعة'),
      byWeight: _byWeight,
      allowOversell: _allowOversell,
      isFavorite: _isFavorite,
      createdAt: _createdAt,
      expiryDate: _expiryDate,
    );
    await state.saveProduct(product);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: context.gc.background,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.product == null ? L.tr('صنف جديد') : L.tr('تعديل صنف'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            TextField(controller: _name, decoration: InputDecoration(labelText: L.tr('اسم الصنف'))),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _price,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: L.tr('سعر البيع')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _cost,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: L.tr('سعر التكلفة')),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _category,
                    decoration: InputDecoration(labelText: L.tr('القسم')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _stock,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: L.tr('الكمية')),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _barcode,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: L.tr('الباركود (EAN-13)'),
                helperText: L.tr('اتركه فاضي وولّد واحد تلقائياً'),
                suffixIcon: IconButton(
                  tooltip: L.tr('توليد باركود'),
                  icon: const Icon(Icons.autorenew),
                  onPressed: () {
                    final existing = context
                        .read<AppState>()
                        .productList
                        .map((p) => p.barcode ?? '')
                        .where((code) => code.isNotEmpty)
                        .toList();
                    _barcode.text = Barcodes.nextInternal(existing);
                  },
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: DateTime.fromMillisecondsSinceEpoch(_createdAt),
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked == null) return;
                      setState(() => _createdAt = picked.millisecondsSinceEpoch);
                    },
                    icon: const Icon(Icons.event_available, size: 16),
                    label: Text(
                      '${L.tr('تاريخ الإضافة')}: ${_dateLabel(_createdAt)}',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _expiryDate == null
                            ? DateTime.now().add(const Duration(days: 30))
                            : DateTime.fromMillisecondsSinceEpoch(_expiryDate!),
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked == null) return;
                      setState(() => _expiryDate = picked.millisecondsSinceEpoch);
                    },
                    icon: const Icon(Icons.event_busy, size: 16),
                    label: Text(
                      _expiryDate == null
                          ? L.tr('تاريخ الانتهاء (اختياري)')
                          : '${L.tr('تاريخ الانتهاء')}: ${_dateLabel(_expiryDate!)}',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ),
              ],
            ),
            if (_expiryDate != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => setState(() => _expiryDate = null),
                  icon: const Icon(Icons.clear, size: 14),
                  label: Text(L.tr('بدون تاريخ انتهاء'), style: const TextStyle(fontSize: 11)),
                ),
              ),
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 54,
                    height: 54,
                    child: _imagePath != null && File(_imagePath!).existsSync()
                        ? Image.file(File(_imagePath!), fit: BoxFit.cover)
                        : Container(
                            color: context.gc.background,
                            child: const Icon(Icons.image_outlined,
                                size: 20, color: AppColors.muted),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    children: [
                      TextButton.icon(
                        onPressed: () async {
                          final path = await InvoicePhotos.pick();
                          if (path != null) setState(() => _imagePath = path);
                        },
                        icon: const Icon(Icons.photo_camera_outlined, size: 16),
                        label: Text(L.tr('صورة الصنف'), style: const TextStyle(fontSize: 11)),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final path = await InvoicePhotos.pick(camera: false);
                          if (path != null) setState(() => _imagePath = path);
                        },
                        icon: const Icon(Icons.photo_library_outlined, size: 16),
                        label: Text(L.tr('من المعرض'), style: const TextStyle(fontSize: 11)),
                      ),
                      if (_imagePath != null)
                        TextButton.icon(
                          onPressed: () => setState(() => _imagePath = null),
                          icon: const Icon(Icons.clear, size: 15),
                          label: Text(L.tr('حذف الصورة'), style: const TextStyle(fontSize: 11)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(L.tr('متابعة المخزون'), style: const TextStyle(fontSize: 13)),
              value: _trackStock,
              onChanged: (value) => setState(() => _trackStock = value),
              activeColor: context.gc.bar,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(L.tr('يُباع بالوزن (كجم)'), style: const TextStyle(fontSize: 13)),
              value: _byWeight,
              onChanged: (value) => setState(() => _byWeight = value),
              activeColor: context.gc.bar,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(L.tr('السماح ببيعه لو خلص'), style: const TextStyle(fontSize: 13)),
              subtitle: Text(L.tr('يفيد للمحلات اللي ما تحسب كل قطعة'),
                  style: const TextStyle(fontSize: 10.5)),
              value: _allowOversell,
              onChanged: (value) => setState(() => _allowOversell = value),
              activeColor: context.gc.bar,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(L.tr('مفضل (يطلع أول شاشة البيع)'),
                  style: const TextStyle(fontSize: 13)),
              subtitle: Text(L.tr('يفيد للأصناف اللي تبيعها كل يوم'),
                  style: const TextStyle(fontSize: 10.5)),
              value: _isFavorite,
              onChanged: (value) => setState(() => _isFavorite = value),
              activeColor: context.gc.bar,
            ),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
            const SizedBox(height: 8),
            FilledButton(onPressed: _save, child: Text(L.tr('حفظ'))),
          ],
        ),
      ),
    );
  }
}
