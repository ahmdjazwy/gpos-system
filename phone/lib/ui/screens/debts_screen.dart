/// الديون وأعمارها: من عليه كم، ومنذ متى، وتذكير على واتساب بضغطة.
library;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/whatsapp.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import 'customers_screen.dart';

class DebtsScreen extends StatefulWidget {
  const DebtsScreen({super.key});

  @override
  State<DebtsScreen> createState() => _DebtsScreenState();
}

class _DebtsScreenState extends State<DebtsScreen> {
  late Future<List<DebtAging>> _future;
  String _bucket = 'all';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = context.read<AppState>().customers.aging();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(
        title: Text(L.tr('الديون وأعمارها')),
        actions: [
          IconButton(
            tooltip: L.tr('تحديث'),
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(_reload),
          ),
        ],
      ),
      body: FutureBuilder<List<DebtAging>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final all = snapshot.data!;
          final list = _bucket == 'all'
              ? all
              : all.where((item) => item.bucket == _bucket).toList();
          final total = all.fold<int>(0, (sum, item) => sum + item.balance);
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('${L.tr('إجمالي الديون')}: ',
                                    style: const TextStyle(
                                        fontSize: 12, color: AppColors.muted)),
                                Text(Money.fmtCurrency(total),
                                    style: const TextStyle(
                                        fontSize: 14, fontWeight: FontWeight.w900)),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('${all.length} ${L.tr('زبون')}',
                            style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final option in const [
                            ('all', 'الكل'),
                            ('0', 'أقل من 30 يوم'),
                            ('30', '30+ يوم'),
                            ('60', '60+ يوم'),
                            ('90', '90+ يوم'),
                          ])
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: ChoiceChip(
                                label: Text(option.$2, style: const TextStyle(fontSize: 11)),
                                selected: _bucket == option.$1,
                                onSelected: (_) => setState(() => _bucket = option.$1),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: list.isEmpty
                    ? Center(
                        child: Text(L.tr('ما فيه ديون في هذه الشريحة'),
                            style: const TextStyle(color: AppColors.muted)),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final item = list[index];
                          final late = item.oldestDays >= 30;
                          return Card(
                            child: ListTile(
                              title: Text(item.name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700, fontSize: 13)),
                              subtitle: Text(
                                '${L.tr('أقدم دين')}: ${item.oldestDays} ${L.tr('يوم')}'
                                '${item.phone == null || item.phone!.isEmpty ? ' · ${L.tr('بدون رقم')}' : ''}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: late ? AppColors.danger : AppColors.muted,
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(Money.fmtCurrency(item.balance),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w900, fontSize: 13)),
                                  IconButton(
                                    tooltip: L.tr('تذكير على واتساب'),
                                    icon: const Icon(Icons.chat, size: 20),
                                    onPressed: () async {
                                      final state = context.read<AppState>();
                                      final ok = await WhatsApp.open(
                                        phone: item.phone,
                                        message: WhatsApp.debtReminderText(
                                          shopName: state.settings['store_name'] ?? 'GPOS',
                                          customerName: item.name,
                                          balance: item.balance,
                                          days: item.oldestDays,
                                          shopPhone: state.settings['shop_phone'],
                                        ),
                                      );
                                      if (!ok && context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                              content: Text(
                                                  L.tr('ما قدرنا نفتح واتساب على هذا الجهاز'))),
                                        );
                                      }
                                    },
                                  ),
                                ],
                              ),
                              onTap: () async {
                                final state = context.read<AppState>();
                                final customers = await state.customers.all();
                                final match =
                                    customers.where((customer) => customer.id == item.customerId);
                                if (match.isEmpty || !context.mounted) return;
                                Navigator.of(context).push(MaterialPageRoute<void>(
                                  builder: (_) => CustomerDetailScreen(customer: match.first),
                                ));
                              },
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
