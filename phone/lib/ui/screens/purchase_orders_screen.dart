/// أوامر الشراء: طلب من المورد واستلام كامل أو جزئي.
library;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// أوامر الشراء: إنشاء أمر، استلام كامل أو جزئي، وفاتورة شراء تلقائية عند الاستلام.
class PurchaseOrdersScreen extends StatefulWidget {
  const PurchaseOrdersScreen({super.key});

  @override
  State<PurchaseOrdersScreen> createState() => _PurchaseOrdersScreenState();
}

class _PurchaseOrdersScreenState extends State<PurchaseOrdersScreen> {
  late Future<List<Map<String, Object?>>> _future;
  List<Supplier> _suppliers = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final state = context.read<AppState>();
    _future = state.purchaseOrders.open();
    state.suppliers.all().then((list) {
      if (mounted) setState(() => _suppliers = list);
    });
  }

  String _supplierName(String? id) {
    if (id == null) return L.tr('بدون مورد');
    final match = _suppliers.where((s) => s.id == id).toList();
    return match.isEmpty ? L.tr('مورد محذوف') : match.first.name;
  }

  Future<void> _create() async {
    final made = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const PurchaseOrderEditor()),
    );
    if (made == true && mounted) setState(_load);
  }

  Future<void> _receive(Map<String, Object?> order) async {
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReceiveSheet(
        orderId: order['id'] as String,
        orderNo: (order['no'] as int?) ?? 0,
      ),
    );
    if (done == true && mounted) setState(_load);
  }

  @override
  Widget build(BuildContext context) {
    final format = DateFormat('d MMM · HH:mm', 'ar');
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('أوامر الشراء'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        backgroundColor: context.gc.accent,
        icon: const Icon(Icons.add, color: Colors.white),
        label: Text(L.tr('أمر جديد'), style: const TextStyle(color: Colors.white)),
      ),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final orders = snapshot.data!;
          if (orders.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  L.tr('ما فيه أوامر شراء مفتوحة.\nاعمل أمر من الأصناف الناقصة، واستلمه كامل أو جزء منه.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.muted),
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
            itemCount: orders.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final order = orders[index];
              final status = (order['status'] as String?) ?? 'ordered';
              final partial = status == 'partial';
              final ts = order['ts'] as int?;
              return Card(
                child: ListTile(
                  onTap: () => _receive(order),
                  leading: Icon(Icons.receipt_long_outlined,
                      color: partial ? context.gc.gold : context.gc.bar),
                  title: Text('${L.tr('أمر رقم')} ${order['no']}',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  subtitle: Text(
                    '${_supplierName(order['supplier_id'] as String?)}'
                    '${ts == null ? '' : ' · ${format.format(DateTime.fromMillisecondsSinceEpoch(ts))}'}'
                    '\n${partial ? L.tr('مستلم جزئياً، اضغط للاستلام الباقي') : L.tr('مطلوب من المورد، اضغط للاستلام')}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_left, color: AppColors.muted),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// شاشة إنشاء أمر شراء: يدوي أو مسودة تلقائية من الأصناف الناقصة.
class PurchaseOrderEditor extends StatefulWidget {
  const PurchaseOrderEditor({super.key});

  @override
  State<PurchaseOrderEditor> createState() => _PurchaseOrderEditorState();
}

class _PurchaseOrderEditorState extends State<PurchaseOrderEditor> {
  final List<PurchaseOrderLine> _lines = [];
  String? _supplierId;
  bool _busy = false;

  Future<void> _fillLowStock() async {
    final state = context.read<AppState>();
    final draft = await state.purchaseOrders.draftFromLowStock();
    if (!mounted) return;
    setState(() {
      for (final line in draft) {
        if (_lines.any((l) => l.productId == line.productId)) continue;
        _lines.add(line);
      }
    });
    if (draft.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.tr('كل الأصناف فوق الحد الأدنى'))),
      );
    }
  }

  Future<void> _addProduct() async {
    final state = context.read<AppState>();
    final products = state.productList
        .where((p) => !_lines.any((l) => l.productId == p.id))
        .toList();
    if (products.isEmpty) return;
    Product? chosen = products.first;
    final qtyController = TextEditingController(text: '1');
    final costController = TextEditingController(text: Money.fmt(products.first.cost));
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(L.tr('أضف صنف للأمر')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<Product>(
                value: chosen,
                decoration: InputDecoration(labelText: L.tr('الصنف')),
                isExpanded: true,
                items: [
                  for (final product in products)
                    DropdownMenuItem(value: product, child: Text(product.name)),
                ],
                onChanged: (value) => setDialogState(() {
                  chosen = value;
                  if (value != null) costController.text = Money.fmt(value.cost);
                }),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: qtyController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: L.tr('الكمية المطلوبة')),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: costController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: InputDecoration(labelText: L.tr('سعر الشراء للوحدة')),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L.tr('إلغاء'))),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(L.tr('أضف'))),
          ],
        ),
      ),
    );
    if (ok != true || chosen == null) return;
    setState(() {
      _lines.add(PurchaseOrderLine(
        productId: chosen!.id,
        name: chosen!.name,
        qty: double.tryParse(qtyController.text.trim()) ?? 1,
        cost: Money.parse(costController.text.trim()) ?? 0,
      ));
    });
  }

  Future<void> _save() async {
    final state = context.read<AppState>();
    final user = state.currentUser;
    if (user == null) return;
    if (_lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.tr('أضف صنفاً واحداً على الأقل'))),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await state.purchaseOrders.create(
        supplierId: _supplierId,
        lines: _lines,
        user: user,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final suppliers = context.watch<AppState>();
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('أمر شراء جديد'))),
      body: FutureBuilder<List<Supplier>>(
        future: suppliers.suppliers.all(),
        builder: (context, snapshot) {
          final list = snapshot.data ?? const <Supplier>[];
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 120),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      DropdownButtonFormField<String>(
                        value: _supplierId,
                        isExpanded: true,
                        decoration: InputDecoration(labelText: L.tr('المورد (اختياري)')),
                        items: [
                          for (final supplier in list)
                            DropdownMenuItem(value: supplier.id, child: Text(supplier.name)),
                        ],
                        onChanged: (value) => setState(() => _supplierId = value),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _fillLowStock,
                              icon: const Icon(Icons.auto_fix_high, size: 18),
                              label: Text(L.tr('تعبئة من الناقص')),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _addProduct,
                              icon: const Icon(Icons.add, size: 18),
                              label: Text(L.tr('أضف صنف')),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (_lines.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    L.tr('اضغط "تعبئة من الناقص" ويجيب لك كل صنف وصل الحد الأدنى بكمية تكفي، أو أضف الأصناف يدوي.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ),
              for (final line in _lines)
                Card(
                  child: ListTile(
                    title: Text(line.name, style: const TextStyle(fontSize: 13.5)),
                    subtitle: Text('${L.tr('كمية')} ${line.qty} · شراء ${Money.fmt(line.cost)}'),
                    trailing: IconButton(
                      icon: Icon(Icons.close, color: context.gc.accent),
                      onPressed: () => setState(() => _lines.remove(line)),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton(
            onPressed: _busy ? null : _save,
            style: FilledButton.styleFrom(
              backgroundColor: context.gc.bar,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: Text(_busy ? L.tr('جاري الحفظ...') : '${L.tr('حفظ الأمر (')}${_lines.length} صنف)'),
          ),
        ),
      ),
    );
  }
}

/// استلام أمر شراء: كامل أو جزء، مع صلاحية اختيارية.
class _ReceiveSheet extends StatefulWidget {
  const _ReceiveSheet({required this.orderId, required this.orderNo});

  final String orderId;
  final int orderNo;

  @override
  State<_ReceiveSheet> createState() => _ReceiveSheetState();
}

class _ReceiveSheetState extends State<_ReceiveSheet> {
  List<PurchaseOrderLine>? _lines;
  final Map<String, TextEditingController> _qty = {};
  final TextEditingController _paid = TextEditingController(text: '0');
  DateTime? _expiry;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    state.purchaseOrders.lines(widget.orderId).then((lines) {
      if (!mounted) return;
      setState(() {
        _lines = lines;
        for (final line in lines) {
          _qty[line.productId] = TextEditingController(text: '${line.remaining}');
        }
      });
    });
  }

  @override
  void dispose() {
    for (final controller in _qty.values) {
      controller.dispose();
    }
    _paid.dispose();
    super.dispose();
  }

  Future<void> _pickExpiry() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 90)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 3650)),
    );
    if (picked != null) setState(() => _expiry = picked);
  }

  Future<void> _submit() async {
    final state = context.read<AppState>();
    final user = state.currentUser;
    if (user == null || _lines == null) return;
    final received = <String, double>{};
    for (final line in _lines!) {
      final value = double.tryParse(_qty[line.productId]?.text.trim() ?? '') ?? 0;
      if (value > 0) received[line.productId] = value;
    }
    setState(() => _busy = true);
    try {
      await state.purchaseOrders.receive(
        orderId: widget.orderId,
        receivedQty: received,
        user: user,
        paid: Money.parse(_paid.text.trim()) ?? 0,
        expiryTs: _expiry?.millisecondsSinceEpoch,
      );
      await state.refreshProducts();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    return Padding(
      padding: EdgeInsets.only(
        left: 12,
        right: 12,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 12,
      ),
      child: lines == null
          ? const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()))
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${L.tr('استلام أمر رقم')} ${widget.orderNo}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 4),
                Text(L.tr('عدّل الكمية المستلمة الآن، والباقي يبقى في الأمر.'),
                    style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final line in lines)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(line.name, style: const TextStyle(fontSize: 13)),
                                    Text('${L.tr('مطلوب')} ${line.qty} · مستلم ${line.receivedQty}',
                                        style: const TextStyle(
                                            fontSize: 11, color: AppColors.muted)),
                                  ],
                                ),
                              ),
                              SizedBox(
                                width: 84,
                                child: TextField(
                                  controller: _qty[line.productId],
                                  keyboardType:
                                      const TextInputType.numberWithOptions(decimal: true),
                                  decoration: InputDecoration(labelText: L.tr('الآن')),
                                ),
                              ),
                            ],
                          ),
                        ),
                      TextField(
                        controller: _paid,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                        decoration: InputDecoration(labelText: L.tr('المدفوع للمورد الآن')),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _pickExpiry,
                        icon: const Icon(Icons.event_outlined, size: 18),
                        label: Text(_expiry == null
                            ? L.tr('إضافة تاريخ صلاحية للدفعة (اختياري)')
                            : '${L.tr('الصلاحية:')} ${DateFormat('d MMM yyyy', 'ar').format(_expiry!)}'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: context.gc.bar,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(_busy ? L.tr('جاري الاستلام...') : L.tr('تأكيد الاستلام')),
                ),
              ],
            ),
    );
  }
}
