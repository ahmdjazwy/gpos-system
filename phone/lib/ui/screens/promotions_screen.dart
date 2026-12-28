/// العروض: خصم نسبة عند كمية دنيا لصنف أو قسم.
library;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// العروض التلقائية: خصم % عند كمية دنيا لصنف أو قسم.
class PromotionsScreen extends StatefulWidget {
  const PromotionsScreen({super.key});

  @override
  State<PromotionsScreen> createState() => _PromotionsScreenState();
}

class _PromotionsScreenState extends State<PromotionsScreen> {
  late Future<List<Promotion>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = context.read<AppState>().promotions.all();
  }

  void _refresh() => setState(_reload);

  String _window(Promotion promo) {
    final format = DateFormat('d/M/y');
    final from = promo.startsTs == null
        ? L.tr('الآن')
        : format.format(DateTime.fromMillisecondsSinceEpoch(promo.startsTs!));
    final to = promo.endsTs == null
        ? L.tr('مفتوح')
        : format.format(DateTime.fromMillisecondsSinceEpoch(promo.endsTs!));
    return '${L.tr('من')} $from ${L.tr('إلى')} $to';
  }

  String get _user => context.read<AppState>().currentUser?.name ?? L.tr('مدير');

  Future<void> _add() async {
    final state = context.read<AppState>();
    final nameController = TextEditingController();
    final minQtyController = TextEditingController(text: '1');
    final percentController = TextEditingController();
    String? productId;
    String? category;
    DateTime? starts;
    DateTime? ends;
    final categories = state.productList.map((p) => p.category).toSet().toList()..sort();

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(L.tr('عرض جديد')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(labelText: L.tr('اسم العرض')),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: category,
                  decoration: InputDecoration(labelText: L.tr('قسم (اختياري)')),
                  items: [
                    for (final cat in categories)
                      DropdownMenuItem(value: cat, child: Text(cat)),
                  ],
                  onChanged: (value) => setDialogState(() {
                    category = value;
                    productId = null;
                  }),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: productId,
                  decoration: InputDecoration(labelText: L.tr('صنف (اختياري)')),
                  items: [
                    for (final product in state.productList)
                      DropdownMenuItem(value: product.id, child: Text(product.name)),
                  ],
                  onChanged: (value) => setDialogState(() {
                    productId = value;
                    category = null;
                  }),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: minQtyController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: L.tr('الكمية الدنيا')),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: percentController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: InputDecoration(labelText: L.tr('نسبة الخصم %')),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: starts ?? DateTime.now(),
                            firstDate: DateTime.now().subtract(const Duration(days: 365)),
                            lastDate: DateTime.now().add(const Duration(days: 1825)),
                          );
                          if (picked != null) setDialogState(() => starts = picked);
                        },
                        child: Text(starts == null
                            ? L.tr('يبدأ من')
                            : '${L.tr('يبدأ')} ${DateFormat('d/M/y').format(starts!)}'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: ends ?? DateTime.now().add(const Duration(days: 30)),
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(const Duration(days: 1825)),
                          );
                          if (picked != null) setDialogState(() => ends = picked);
                        },
                        child: Text(ends == null
                            ? L.tr('ينتهي في')
                            : '${L.tr('ينتهي')} ${DateFormat('d/M/y').format(ends!)}'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(L.tr('اتركهم فاضيين لو العرض مفتوح بدون مدة.'),
                    style: const TextStyle(fontSize: 11, color: AppColors.muted)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L.tr('إلغاء'))),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(L.tr('حفظ'))),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await state.promotions.add(
        name: nameController.text,
        productId: productId,
        category: category,
        minQty: double.tryParse(minQtyController.text.trim()) ?? 1,
        percentOff: double.tryParse(percentController.text.trim()) ?? 0,
        user: _user,
        startsTs: starts?.millisecondsSinceEpoch,
        endsTs: ends == null
            ? null
            : DateTime(ends!.year, ends!.month, ends!.day, 23, 59, 59).millisecondsSinceEpoch,
      );
      await state.reloadPricing();
      if (!mounted) return;
      _refresh();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _toggle(Promotion promo) async {
    final state = context.read<AppState>();
    await state.promotions.setActive(id: promo.id, active: !promo.active, user: _user);
    await state.reloadPricing();
    if (!mounted) return;
    _refresh();
  }

  Future<void> _delete(Promotion promo) async {
    final state = context.read<AppState>();
    await state.promotions.remove(id: promo.id, user: _user);
    await state.reloadPricing();
    if (!mounted) return;
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final products = context.watch<AppState>().productList;
    String targetName(Promotion promo) {
      if (promo.productId != null) {
        final match = products.where((p) => p.id == promo.productId).toList();
        return match.isEmpty ? L.tr('صنف محذوف') : match.first.name;
      }
      return promo.category ?? L.tr('كل الأصناف');
    }

    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('العروض التلقائية'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        backgroundColor: context.gc.bar,
        foregroundColor: const Color(0xFFF3EAD7),
        icon: const Icon(Icons.local_offer_outlined),
        label: Text(L.tr('عرض جديد')),
      ),
      body: FutureBuilder<List<Promotion>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final promos = snapshot.data!;
          if (promos.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(L.tr('ما فيه عروض. أضف عرضاً: خصم % عند كمية دنيا لصنف أو قسم.'),
                    textAlign: TextAlign.center),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
            itemCount: promos.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final promo = promos[index];
              return Card(
                child: ListTile(
                  leading: Icon(Icons.local_offer,
                      color: promo.active ? context.gc.bar : AppColors.muted),
                  title: Text(promo.name,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  subtitle: Text(
                    '${targetName(promo)} · ${L.tr('كمية')} ${promo.minQty} · ${L.tr('خصم')} ${promo.percentOff}%'
                    '${promo.startsTs == null && promo.endsTs == null ? '' : '\n${_window(promo)}'}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Switch(value: promo.active, onChanged: (_) => _toggle(promo)),
                      IconButton(
                        onPressed: () => _delete(promo),
                        icon: Icon(Icons.delete_outline, color: context.gc.accent),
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
