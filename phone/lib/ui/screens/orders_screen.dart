/// الطلبات: استلام لاحق وتوصيل، وتغيير حالة التسليم.
library;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../core/whatsapp.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// الطلبات: فواتير الاستلام اللاحق والتوصيل، وتغيير حالتها معلق/جاهز/تم.
class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  late Future<List<Sale>> _future;
  Map<String, Customer> _customers = {};

  @override
  void initState() {
    super.initState();
    _reload();
    _loadCustomers();
  }

  Future<void> _loadCustomers() async {
    final list = await context.read<AppState>().customers.all();
    if (!mounted) return;
    setState(() => _customers = {for (final customer in list) customer.id: customer});
  }

  /// يبعت تفاصيل الطلب للمندوب على واتساب (المستخدم يضغط إرسال بنفسه).
  Future<void> _sendToDriver(Sale order) async {
    final state = context.read<AppState>();
    final customer = order.customerId == null ? null : _customers[order.customerId];
    final ok = await WhatsApp.open(
      phone: state.settings['driver_phone'],
      message: WhatsApp.driverOrderText(
        shopName: state.settings['store_name'] ?? 'GPOS',
        number: order.number,
        status: order.fulfillmentStatusLabel,
        total: order.total,
        deliveryFee: order.deliveryFee,
        customerName: customer?.name,
        customerPhone: customer?.phone,
        address: order.deliveryAddress,
        note: order.note,
      ),
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.tr('ما قدرنا نفتح واتساب على هذا الجهاز'))),
      );
    }
  }

  void _reload() {
    _future = context.read<AppState>().sales.openFulfillment();
  }

  Future<void> _setStatus(Sale sale, String status) async {
    final state = context.read<AppState>();
    final user = state.currentUser;
    if (user == null) return;
    try {
      await state.sales.setFulfillmentStatus(saleId: sale.id, status: status, user: user);
      if (!mounted) return;
      setState(_reload);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final format = DateFormat('d MMM · HH:mm', 'ar');
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('الطلبات'))),
      body: FutureBuilder<List<Sale>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final orders = snapshot.data!;
          if (orders.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  L.tr('ما فيه طلبات معلقة.\nلما تبيع باختيار "استلام لاحق" أو "توصيل" يظهر الطلب هنا لحد ما تسلّمه.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.muted),
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            itemCount: orders.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final order = orders[index];
              final ready = order.fulfillmentStatus == 'ready';
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            order.fulfillment == 'delivery'
                                ? Icons.delivery_dining
                                : Icons.shopping_bag_outlined,
                            color: ready ? context.gc.gold : context.gc.bar,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${L.tr('فاتورة')} ${order.number} · ${order.fulfillmentLabel}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 14),
                            ),
                          ),
                          Text(Money.fmtCurrency(order.total),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 13)),
                          if (order.fulfillment == 'delivery')
                            IconButton(
                              tooltip: L.tr('إرسال للمندوب على واتساب'),
                              icon: const Icon(Icons.chat, size: 20),
                              onPressed: () => _sendToDriver(order),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${format.format(order.dateTime)} · ${L.tr('الحالة:')} ${order.fulfillmentStatusLabel}'
                        '${order.deliveryFee > 0 ? '${L.tr(' · توصيل')} ${Money.fmtCurrency(order.deliveryFee)}' : ''}',
                        style: const TextStyle(fontSize: 11, color: AppColors.muted),
                      ),
                      if (order.deliveryAddress != null && order.deliveryAddress!.isNotEmpty)
                        Text(
                          '${L.tr('العنوان:')} ${order.deliveryAddress}',
                          style: TextStyle(fontSize: 11, color: context.gc.accent),
                        ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: order.fulfillmentStatus == 'pending'
                                  ? null
                                  : () => _setStatus(order, 'pending'),
                              child: Text(L.tr('معلق')),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => _setStatus(order, 'ready'),
                              child: Text(L.tr('جاهز')),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: FilledButton(
                              onPressed: () => _setStatus(order, 'done'),
                              style: FilledButton.styleFrom(backgroundColor: context.gc.bar),
                              child: Text(L.tr('تم')),
                            ),
                          ),
                        ],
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
