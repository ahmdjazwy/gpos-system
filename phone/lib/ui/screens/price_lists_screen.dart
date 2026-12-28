/// قوائم الأسعار: سعر خاص لكل نوع زبون.
library;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// قوائم الأسعار: سعر خاص لكل صنف حسب نوع الزبون (جملة، نصف جملة...).
class PriceListsScreen extends StatefulWidget {
  const PriceListsScreen({super.key});

  @override
  State<PriceListsScreen> createState() => _PriceListsScreenState();
}

class _PriceListsScreenState extends State<PriceListsScreen> {
  String _tier = '';
  late Future<List<String>> _tiersFuture;
  Future<Map<String, int>>? _pricesFuture;

  @override
  void initState() {
    super.initState();
    _tiersFuture = context.read<AppState>().priceLists.tiers();
  }

  void _loadPrices(String tier) {
    setState(() {
      _tier = tier;
      _pricesFuture = tier.isEmpty ? null : context.read<AppState>().priceLists.pricesForTier(tier);
    });
  }

  String get _user => context.read<AppState>().currentUser?.name ?? L.tr('مدير');

  Future<void> _newTier() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(L.tr('نوع زبون جديد')),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(labelText: L.tr('الاسم (مثال: جملة)')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(L.tr('إلغاء'))),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: Text(L.tr('متابعة')),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    _loadPrices(name);
    setState(() {
      _tiersFuture = context.read<AppState>().priceLists.tiers();
    });
  }

  Future<void> _setPrice(Product product, int? current) async {
    final controller = TextEditingController(
      text: current == null ? '' : Money.fmt(current),
    );
    final value = await showDialog<int>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('${L.tr('سعر')} ${product.name} — $_tier'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          decoration: InputDecoration(labelText: '${L.tr('السعر (سعر التجزئة')} ${Money.fmt(product.price)})'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, -1), child: Text(L.tr('حذف السعر'))),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(L.tr('إلغاء'))),
          FilledButton(
            onPressed: () => Navigator.pop(context, Money.parse(controller.text) ?? 0),
            child: Text(L.tr('حفظ')),
          ),
        ],
      ),
    );
    if (value == null || !mounted) return;
    final state = context.read<AppState>();
    final repo = state.priceLists;
    if (value < 0) {
      await repo.remove(productId: product.id, tier: _tier, user: _user);
    } else {
      await repo.setPrice(productId: product.id, tier: _tier, price: value, user: _user);
    }
    await state.reloadPricing();
    if (!mounted) return;
    _loadPrices(_tier);
  }

  @override
  Widget build(BuildContext context) {
    final products = context.watch<AppState>().productList;
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('قوائم الأسعار'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: FutureBuilder<List<String>>(
              future: _tiersFuture,
              builder: (context, snapshot) {
                final tiers = snapshot.data ?? const <String>[];
                return Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _tier.isEmpty ? null : _tier,
                        decoration: InputDecoration(labelText: L.tr('نوع الزبون')),
                        items: [
                          for (final tier in tiers)
                            DropdownMenuItem(value: tier, child: Text(tier)),
                        ],
                        onChanged: (value) => _loadPrices(value ?? ''),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: _newTier,
                      icon: Icon(Icons.add, color: context.gc.bar),
                    ),
                  ],
                );
              },
            ),
          ),
          if (_tier.isEmpty)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(L.tr('اختر نوع زبون أو أضف نوعاً جديداً، بعدها حدد أسعار الأصناف له.'),
                      textAlign: TextAlign.center),
                ),
              ),
            )
          else
            Expanded(
              child: FutureBuilder<Map<String, int>>(
                future: _pricesFuture,
                builder: (context, snapshot) {
                  final prices = snapshot.data ?? const <String, int>{};
                  return ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: products.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final product = products[index];
                      final price = prices[product.id];
                      return Card(
                        child: ListTile(
                          onTap: () => _setPrice(product, price),
                          title: Text(product.name, style: const TextStyle(fontSize: 13.5)),
                          subtitle: Text('${L.tr('تجزئة')} ${Money.fmt(product.price)}',
                              style: const TextStyle(fontSize: 11)),
                          trailing: Text(
                            price == null ? L.tr('بدون سعر خاص') : Money.fmtCurrency(price),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: price == null ? AppColors.muted : context.gc.bar,
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
