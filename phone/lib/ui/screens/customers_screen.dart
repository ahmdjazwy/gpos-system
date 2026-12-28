/// الزبائن: بيانات، هاتف متحقق، حد الدين، الولاء، وكشف حساب.
library;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../core/phones.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// العملاء وأرصدة الديون.
class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  late Future<List<_CustomerRow>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = _load();
  }

  Future<List<_CustomerRow>> _load() async {
    final repo = context.read<AppState>().customers;
    final customers = await repo.all();
    final rows = <_CustomerRow>[];
    for (final customer in customers) {
      rows.add(_CustomerRow(customer, await repo.balance(customer.id)));
    }
    return rows;
  }

  Future<void> _edit([Customer? customer]) async {
    final nameController = TextEditingController(text: customer?.name ?? '');
    final phoneController = TextEditingController(text: customer?.phone ?? '');
    final waController = TextEditingController(text: customer?.waUser ?? '');
    final limitController = TextEditingController(
      text: customer == null || customer.creditLimit == 0 ? '' : Money.fmt(customer.creditLimit),
    );
    final tierController = TextEditingController(text: customer?.tier ?? '');
    String? phoneError;
    final result = await showDialog<Customer>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
        title: Text(customer == null ? L.tr('زبون جديد') : L.tr('تعديل زبون')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameController, decoration: InputDecoration(labelText: L.tr('الاسم'))),
            const SizedBox(height: 10),
            TextField(
              controller: phoneController,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: L.tr('الهاتف'),
                helperText: L.tr('بمقدمة الدولة، مثال +218911234567'),
                errorText: phoneError,
              ),
              onChanged: (_) => setDialogState(() => phoneError = null),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: waController,
              decoration: InputDecoration(
                labelText: L.tr('حساب واتساب (اختياري)'),
                helperText: L.tr('يوزر أو اسم الحساب — الرقم مش شرط'),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: limitController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: L.tr('حد الدين (اتركه فاضي = بدون حد)'),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: tierController,
              decoration: InputDecoration(
                labelText: L.tr('نوع الزبون / قائمة السعر (فاضي = تجزئة)'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext), child: Text(L.tr('إلغاء'))),
          FilledButton(
            onPressed: () {
              final name = nameController.text.trim();
              if (name.isEmpty) return;
              final error = Phones.validate(phoneController.text);
              if (error != null) {
                setDialogState(() => phoneError = error);
                return;
              }
              Navigator.pop(
                dialogContext,
                Customer(
                  id: customer?.id ?? newId('c'),
                  name: name,
                  phone: phoneController.text.trim().isEmpty
                      ? null
                      : Phones.normalize(phoneController.text),
                  waUser: waController.text.trim().isEmpty ? null : waController.text.trim(),
                  creditLimit: Money.parse(limitController.text) ?? 0,
                  tier: tierController.text.trim(),
                  loyaltyPoints: customer?.loyaltyPoints ?? 0,
                ),
              );
            },
            child: Text(L.tr('حفظ')),
          ),
        ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    await context.read<AppState>().customers.save(
          result,
          userName: context.read<AppState>().currentUser?.name ?? L.tr('النظام'),
        );
    if (!mounted) return;
    setState(_reload);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(
        title: Text(L.tr('العملاء')),
        actions: [
          IconButton(onPressed: () => _edit(), icon: const Icon(Icons.person_add_alt)),
        ],
      ),
      body: FutureBuilder<List<_CustomerRow>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snapshot.data!;
          if (rows.isEmpty) {
            return Center(
              child: Text(L.tr('لا يوجد عملاء بعد'), style: const TextStyle(color: AppColors.muted)),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: rows.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final row = rows[index];
              return Card(
                child: ListTile(
                  onTap: () async {
                    await Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => CustomerDetailScreen(customer: row.customer),
                    ));
                    if (mounted) setState(_reload);
                  },
                  leading: CircleAvatar(
                    backgroundColor: context.gc.bar,
                    child: Text(
                      row.customer.name.characters.first,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                  title: Text(row.customer.name,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  subtitle: Text(
                      '${row.customer.phone ?? L.tr('بدون هاتف')}'
                      '${(row.customer.waUser ?? '').isEmpty ? '' : ' · ${L.tr('واتساب')} ${row.customer.waUser}'}'
                      '${row.customer.tier.isEmpty ? '' : ' · ${row.customer.tier}'}'
                      '${row.customer.loyaltyPoints > 0 ? '${L.tr(' · نقاط')} ${row.customer.loyaltyPoints.toStringAsFixed(2)}' : ''}',
                      style: const TextStyle(fontSize: 11)),
                  trailing: Text(
                    Money.fmtCurrency(row.balance),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                      color: row.balance > 0 ? AppColors.danger : AppColors.muted,
                    ),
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

class _CustomerRow {
  const _CustomerRow(this.customer, this.balance);

  final Customer customer;
  final int balance;
}

/// كشف حساب الزبون وسداد الدين.
class CustomerDetailScreen extends StatefulWidget {
  const CustomerDetailScreen({super.key, required this.customer});

  final Customer customer;

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen> {
  int _balance = 0;
  List<Sale> _sales = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = context.read<AppState>().customers;
    final balance = await repo.balance(widget.customer.id);
    final sales = await repo.salesOf(widget.customer.id);
    if (!mounted) return;
    setState(() {
      _balance = balance;
      _sales = sales;
      _loading = false;
    });
  }

  Future<void> _pay() async {
    final state = context.read<AppState>();
    final controller = TextEditingController(text: Money.fmt(_balance));
    final amount = await showDialog<int>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(L.tr('سداد دين')),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: '${L.tr('المبلغ (الدين الحالي')} ${Money.fmt(_balance)})'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(L.tr('إلغاء'))),
          FilledButton(
            onPressed: () => Navigator.pop(context, Money.parse(controller.text)),
            child: Text(L.tr('سداد')),
          ),
        ],
      ),
    );
    if (amount == null) return;
    final user = state.currentUser;
    if (user == null) return;
    try {
      await state.customers.payDebt(
        customerId: widget.customer.id,
        amount: amount,
        user: user,
        method: 'كاش',
      );
      await _load();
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
      appBar: AppBar(title: Text(widget.customer.name)),
      body: _loading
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
                        if ((widget.customer.phone ?? '').isNotEmpty ||
                            (widget.customer.waUser ?? '').isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              [
                                if ((widget.customer.phone ?? '').isNotEmpty)
                                  '${L.tr('الهاتف')}: ${widget.customer.phone}',
                                if ((widget.customer.waUser ?? '').isNotEmpty)
                                  '${L.tr('واتساب')}: ${widget.customer.waUser}',
                              ].join(' · '),
                              style: const TextStyle(fontSize: 11, color: AppColors.muted),
                            ),
                          ),
                        Text(L.tr('الدين الحالي'), style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                        Text(
                          Money.fmtCurrency(_balance),
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: _balance > 0 ? AppColors.danger : AppColors.success,
                          ),
                        ),
                        const SizedBox(height: 10),
                        FilledButton(
                          onPressed: _balance > 0 ? _pay : null,
                          child: Text(L.tr('تسجيل سداد')),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(L.tr('الفواتير'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                const SizedBox(height: 8),
                if (_sales.isEmpty)
                  Text(L.tr('لا فواتير'), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                for (final sale in _sales)
                  Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      title: Text('${L.tr('فاتورة')} ${sale.number} · ${L.tr(sale.payMethod)}',
                          style: const TextStyle(fontSize: 12.5)),
                      subtitle: Text(format.format(sale.dateTime),
                          style: const TextStyle(fontSize: 10.5)),
                      trailing: Text(
                        Money.fmtCurrency(sale.total),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
