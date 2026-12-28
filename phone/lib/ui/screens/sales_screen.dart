/// الفواتير: عرض الفواتير، الاسترجاع، والإلغاء.
library;
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../core/pdf_documents.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';


/// قائمة الفواتير الأخيرة.
class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key});

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  late Future<List<Sale>> _future;

  @override
  void initState() {
    super.initState();
    _future = context.read<AppState>().sales.recent(limit: 80);
  }

  Future<void> _open(Sale sale) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => SaleDetailScreen(saleId: sale.id)),
    );
    if (mounted) setState(() {});
  }

  Future<void> _undoLast() async {
    final state = context.read<AppState>();
    if (!state.isAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.tr('إلغاء الفاتورة للمدير فقط'))),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(L.tr('إلغاء آخر فاتورة')),
        content: Text(L.tr('الفاتورة تُعلَّم ملغاة والمخزون يرجع. تكمل؟')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L.tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(L.tr('الغي'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await state.undoLastSale();
      if (!mounted) return;
      setState(() {
        _future = context.read<AppState>().sales.recent(limit: 80);
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(
        title: Text(L.tr('الفواتير')),
        actions: [
          IconButton(
            tooltip: L.tr('إلغاء آخر فاتورة'),
            icon: const Icon(Icons.undo),
            onPressed: () => _undoLast(),
          ),
        ],
      ),
      body: FutureBuilder<List<Sale>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final sales = snapshot.data!;
          if (sales.isEmpty) {
            return Center(
              child: Text(L.tr('لا توجد فواتير بعد'), style: const TextStyle(color: AppColors.muted)),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: sales.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final sale = sales[index];
              final time = DateFormat('d MMM · HH:mm', 'ar').format(sale.dateTime);
              return Card(
                child: ListTile(
                  onTap: () => _open(sale),
                  leading: CircleAvatar(
                    backgroundColor: context.gc.bar,
                    child: Text(
                      '${sale.number}',
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                  title: Text(
                    Money.fmtCurrency(sale.total),
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                  subtitle: Text('$time · ${L.tr(sale.payMethod)} · ${sale.userName}',
                      style: const TextStyle(fontSize: 11)),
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


/// تفاصيل فاتورة: الأصناف، الحالة، والاسترجاع الكامل (للمدير).
class SaleDetailScreen extends StatefulWidget {
  const SaleDetailScreen({super.key, required this.saleId});

  final String saleId;

  @override
  State<SaleDetailScreen> createState() => _SaleDetailScreenState();
}

class _SaleDetailScreenState extends State<SaleDetailScreen> {
  Sale? _sale;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sale = await context.read<AppState>().sales.byId(widget.saleId);
    if (!mounted) return;
    setState(() => _sale = sale);
  }

  Future<void> _refund() async {
    final state = context.read<AppState>();
    final sale = _sale;
    if (sale == null) return;

    final already = await state.sales.refundedByLine(sale.id);
    if (!mounted) return;
    final quantities = <int, double>{};
    final reasonController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final selectedTotal = <int>[];
          var amount = 0;
          for (final entry in quantities.entries) {
            final item = sale.items[entry.key - 1];
            amount += item.qty == 0 ? 0 : (item.net * entry.value / item.qty).round();
            selectedTotal.add(entry.key);
          }
          return AlertDialog(
            title: Text(L.tr('استرجاع')),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (var i = 0; i < sale.items.length; i++)
                    Builder(builder: (context) {
                      final lineNo = i + 1;
                      final item = sale.items[i];
                      final remaining = item.qty - (already[lineNo] ?? 0);
                      final selected = quantities[lineNo] ?? 0;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.name, style: const TextStyle(fontSize: 12.5)),
                                  Text(
                                    remaining <= 0
                                        ? L.tr('مسترجَع بالكامل')
                                        : '${L.tr('المتبقي:')} ${remaining.toStringAsFixed(remaining % 1 == 0 ? 0 : 1)}',
                                    style: const TextStyle(fontSize: 10, color: AppColors.muted),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.remove_circle_outline, size: 20),
                              onPressed: remaining <= 0
                                  ? null
                                  : () => setDialogState(() {
                                        final next = selected - 1;
                                        if (next <= 0) {
                                          quantities.remove(lineNo);
                                        } else {
                                          quantities[lineNo] = next;
                                        }
                                      }),
                            ),
                            Text(selected.toStringAsFixed(selected % 1 == 0 ? 0 : 1),
                                style: const TextStyle(fontWeight: FontWeight.w800)),
                            IconButton(
                              icon: const Icon(Icons.add_circle_outline, size: 20),
                              onPressed: remaining <= 0 || selected >= remaining
                                  ? null
                                  : () => setDialogState(() {
                                        quantities[lineNo] = selected + 1;
                                      }),
                            ),
                          ],
                        ),
                      );
                    }),
                  const SizedBox(height: 8),
                  TextField(
                    controller: reasonController,
                    decoration: InputDecoration(labelText: L.tr('السبب (اختياري)')),
                  ),
                  const SizedBox(height: 8),
                  Text('${L.tr('المبلغ المسترجع:')} ${Money.fmtCurrency(amount)}',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: Text(L.tr('إلغاء'))),
              FilledButton(
                onPressed: quantities.isEmpty
                    ? null
                    : () => Navigator.pop(dialogContext, true),
                child: Text(L.tr('استرجاع')),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await state.sales.refundLines(
        sale: sale,
        quantities: quantities,
        user: state.currentUser!,
        reason: reasonController.text.trim(),
      );
      await state.refreshProducts();
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.tr('تم الاسترجاع ورجع المخزون'))),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// إيصال PDF: طباعة أو مشاركة.
  Future<void> _print() async {
    final sale = _sale;
    if (sale == null) return;
    final state = context.read<AppState>();
    // اسم الزبون وتلفونه على الإيصال (لو الفاتورة مربوطة بزبون).
    Customer? customer;
    if (sale.customerId != null) {
      final all = await state.customers.all();
      final match = all.where((item) => item.id == sale.customerId);
      if (match.isNotEmpty) customer = match.first;
    }
    final doc = await PdfDocuments.receipt(
      sale: sale,
      storeName: state.storeName,
      footer: state.receiptFooter,
      phone: state.settings['shop_phone'],
      address: state.settings['shop_address'],
      customerName: customer?.name,
      customerPhone: customer?.phone,
      deliveryAddress: sale.deliveryAddress,
    );
    await Printing.layoutPdf(
      name: 'GPOS-receipt-${sale.number}',
      onLayout: (format) => doc.save(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sale = _sale;
    final state = context.watch<AppState>();
    final canRefund = sale != null && sale.status != 'refunded' && state.isAdmin;
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(
        title: Text(sale == null ? L.tr('فاتورة') : '${L.tr('فاتورة')} ${sale.number}'),
        actions: [
          IconButton(
            tooltip: L.tr('طباعة الإيصال'),
            icon: const Icon(Icons.print),
            onPressed: sale == null ? null : _print,
          ),
        ],
      ),
      body: sale == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Text(
                              sale.status == 'refunded'
                                  ? L.tr('مسترجعة')
                                  : sale.status == 'partial'
                                      ? L.tr('مسترجعة جزئياً')
                                      : L.tr('مكتملة'),
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: sale.status == 'refunded'
                                    ? AppColors.danger
                                    : AppColors.success,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              DateFormat('d MMM yyyy · HH:mm', 'ar').format(sale.dateTime),
                              style: const TextStyle(fontSize: 11, color: AppColors.muted),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text('${L.tr('الكاشير:')} ${sale.userName} · ${L.tr('الدفع:')} ${L.tr(sale.payMethod)}',
                            style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                        const Divider(height: 20),
                        for (final item in sale.items)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${item.name} × ${item.qty.toStringAsFixed(item.qty % 1 == 0 ? 0 : 1)}',
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
                                Text(Money.fmt(item.net), style: const TextStyle(fontSize: 12.5)),
                              ],
                            ),
                          ),
                        const Divider(height: 20),
                        Row(
                          children: [
                            Text(L.tr('الإجمالي'), style: const TextStyle(fontWeight: FontWeight.w700)),
                            const Spacer(),
                            Text(Money.fmtCurrency(sale.total),
                                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                          ],
                        ),
                        if (sale.discount > 0)
                          Text('${L.tr('منها خصم')} ${Money.fmtCurrency(sale.discount)}',
                              style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (canRefund)
                  FilledButton(
                    onPressed: _busy ? null : _refund,
                    style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                    child: Text(_busy ? L.tr('جارٍ الاسترجاع...') : L.tr('استرجاع كامل')),
                  ),
              ],
            ),
    );
  }
}
