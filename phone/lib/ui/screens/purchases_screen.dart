/// المشتريات: تسجيل فاتورة شراء وزيادة المخزون.
library;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/invoice_photos.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// قائمة فواتير الشراء.
class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key});

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  late Future<List<Purchase>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = context.read<AppState>().purchases.recent();
  }

  @override
  Widget build(BuildContext context) {
    final format = DateFormat('d MMM · HH:mm', 'ar');
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('المشتريات'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PurchaseEditor()),
          );
          if (mounted) setState(_reload);
        },
        backgroundColor: context.gc.accent,
        icon: const Icon(Icons.add, color: Colors.white),
        label: Text(L.tr('شراء جديد'), style: const TextStyle(color: Colors.white)),
      ),
      body: FutureBuilder<List<Purchase>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final purchases = snapshot.data!;
          if (purchases.isEmpty) {
            return Center(
              child: Text(L.tr('لا فواتير شراء بعد'), style: const TextStyle(color: AppColors.muted)),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 80),
            itemCount: purchases.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final purchase = purchases[index];
              return Card(
                child: ListTile(
                  title: Text('${L.tr('فاتورة شراء')} ${purchase.number ?? ''}',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  subtitle: Text(
                    '${format.format(DateTime.fromMillisecondsSinceEpoch(purchase.ts))}'
                    '${purchase.paid < purchase.total ? L.tr(' · غير مسددة بالكامل') : ''}',
                    style: const TextStyle(fontSize: 10.5),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (purchase.invoicePhoto != null)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: InkWell(
                            onTap: () => _showPhoto(context, purchase.invoicePhoto!),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Image.file(
                                File(purchase.invoicePhoto!),
                                width: 38,
                                height: 38,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const Icon(Icons.image_not_supported_outlined, size: 18),
                              ),
                            ),
                          ),
                        ),
                      Text(
                        Money.fmtCurrency(purchase.total),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// تسجيل فاتورة شراء: مورد + أصناف بكمية وتكلفة + المدفوع.
class PurchaseEditor extends StatefulWidget {
  const PurchaseEditor({super.key});

  @override
  State<PurchaseEditor> createState() => _PurchaseEditorState();
}

class _PurchaseEditorState extends State<PurchaseEditor> {
  final List<PurchaseItem> _lines = [];
  String? _supplierId;
  List<Supplier> _suppliers = const [];
  final _paidController = TextEditingController();
  String? _photoPath;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadSuppliers();
  }

  @override
  void dispose() {
    _paidController.dispose();
    super.dispose();
  }

  Future<void> _loadSuppliers() async {
    final suppliers = await context.read<AppState>().suppliers.all();
    if (!mounted) return;
    setState(() => _suppliers = suppliers);
  }

  int get _total => _lines.fold(0, (sum, line) => sum + line.lineTotal);

  Future<void> _addLine() async {
    final state = context.read<AppState>();
    final picked = await showModalBottomSheet<Product>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ProductPicker(products: state.productList),
    );
    if (picked == null || !mounted) return;

    final qtyController = TextEditingController(text: '1');
    final costController = TextEditingController(
      text: Money.fmt(picked.cost == 0 ? picked.price : picked.cost),
    );
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(picked.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: qtyController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: L.tr('الكمية')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: costController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: L.tr('سعر التكلفة للوحدة')),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L.tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(L.tr('إضافة'))),
        ],
      ),
    );
    if (added != true || !mounted) return;
    final qty = double.tryParse(qtyController.text.trim()) ?? 0;
    final cost = Money.parse(costController.text);
    if (qty <= 0 || cost == null || cost <= 0) return;
    setState(() {
      _lines.add(PurchaseItem(productId: picked.id, name: picked.name, qty: qty, cost: cost));
    });
  }

  Future<void> _save() async {
    final state = context.read<AppState>();
    final user = state.currentUser;
    if (user == null || _lines.isEmpty) return;
    setState(() => _saving = true);
    try {
      await state.purchases.record(
        supplierId: _supplierId,
        items: _lines,
        paid: Money.parse(_paidController.text) ?? 0,
        user: user,
        invoicePhoto: _photoPath,
      );
      await state.refreshProducts();
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('شراء جديد'))),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    value: _supplierId,
                    decoration: InputDecoration(labelText: L.tr('المورد (اختياري)')),
                    items: [
                      for (final supplier in _suppliers)
                        DropdownMenuItem(value: supplier.id, child: Text(supplier.name)),
                    ],
                    onChanged: (value) => setState(() => _supplierId = value),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _addLine,
                    icon: const Icon(Icons.add),
                    label: Text(L.tr('إضافة صنف')),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final path = await InvoicePhotos.pick();
                            if (path == null || !mounted) return;
                            setState(() => _photoPath = path);
                          },
                          icon: const Icon(Icons.photo_camera_outlined, size: 18),
                          label: Text(L.tr('صورة فاتورة المورد'),
                              style: const TextStyle(fontSize: 12)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: L.tr('من المعرض'),
                        onPressed: () async {
                          final path = await InvoicePhotos.pick(camera: false);
                          if (path == null || !mounted) return;
                          setState(() => _photoPath = path);
                        },
                        icon: const Icon(Icons.photo_library_outlined, size: 20),
                      ),
                    ],
                  ),
                  if (_photoPath != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.file(File(_photoPath!),
                                width: 56, height: 56, fit: BoxFit.cover),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(L.tr('الصورة مرفقة بالفاتورة'),
                                style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                          ),
                          IconButton(
                            tooltip: L.tr('احذف'),
                            icon: const Icon(Icons.delete_outline, size: 20),
                            onPressed: () => setState(() => _photoPath = null),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < _lines.length; i++)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                title: Text(_lines[i].name, style: const TextStyle(fontSize: 13)),
                subtitle: Text(
                  '${_lines[i].qty} × ${Money.fmt(_lines[i].cost)}',
                  style: const TextStyle(fontSize: 11),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(Money.fmt(_lines[i].lineTotal),
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => _lines.removeAt(i)),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(L.tr('الإجمالي'), style: const TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Text(Money.fmtCurrency(_total),
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _paidController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: L.tr('المدفوع للمورد (د.ل)')),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _lines.isEmpty || _saving ? null : _save,
                    child: Text(_saving ? L.tr('جارٍ الحفظ...') : L.tr('حفظ الفاتورة')),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// اختيار صنف من المخزون.
class _ProductPicker extends StatefulWidget {
  const _ProductPicker({required this.products});

  final List<Product> products;

  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.products
        .where((product) => _query.isEmpty || product.name.contains(_query))
        .toList();
    return Container(
      height: MediaQuery.of(context).size.height * 0.8,
      decoration: BoxDecoration(
        color: context.gc.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              onChanged: (value) => setState(() => _query = value.trim()),
              decoration: InputDecoration(
                hintText: L.tr('ابحث عن الصنف'),
                prefixIcon: const Icon(Icons.search, color: AppColors.muted),
                isDense: true,
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              itemCount: filtered.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final product = filtered[index];
                return ListTile(
                  title: Text(product.name, style: const TextStyle(fontSize: 13)),
                  subtitle: Text(Money.fmtCurrency(product.price),
                      style: const TextStyle(fontSize: 11)),
                  onTap: () => Navigator.pop(context, product),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}


/// يعرض صورة فاتورة المورد بالحجم الكامل.
Future<void> _showPhoto(BuildContext context, String path) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppBar(
            title: Text(L.tr('صورة فاتورة المورد'), style: const TextStyle(fontSize: 14)),
            leading: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(dialogContext).pop(),
            ),
          ),
          Flexible(
            child: InteractiveViewer(
              child: Image.file(File(path)),
            ),
          ),
        ],
      ),
    ),
  );
}
