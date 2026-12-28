/// الموردين: بيانات، رصيد مستحق، وسداد.
library;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../core/phones.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// الموردون وأرصدة المستحق.
class SuppliersScreen extends StatefulWidget {
  const SuppliersScreen({super.key});

  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  late Future<List<_SupplierRow>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = _load();
  }

  Future<List<_SupplierRow>> _load() async {
    final repo = context.read<AppState>().suppliers;
    final suppliers = await repo.all();
    final rows = <_SupplierRow>[];
    for (final supplier in suppliers) {
      rows.add(_SupplierRow(supplier, await repo.balance(supplier.id)));
    }
    return rows;
  }

  Future<void> _edit([Supplier? supplier]) async {
    final nameController = TextEditingController(text: supplier?.name ?? '');
    final phoneController = TextEditingController(text: supplier?.phone ?? '');
    String? phoneError;
    final result = await showDialog<Supplier>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
        title: Text(supplier == null ? L.tr('مورد جديد') : L.tr('تعديل مورد')),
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
                Supplier(
                  id: supplier?.id ?? newId('s'),
                  name: name,
                  phone: phoneController.text.trim().isEmpty
                      ? null
                      : Phones.normalize(phoneController.text),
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
    final state = context.read<AppState>();
    await state.suppliers.save(result, userName: state.currentUser?.name ?? L.tr('النظام'));
    if (!mounted) return;
    setState(_reload);
  }

  Future<void> _pay(_SupplierRow row) async {
    final state = context.read<AppState>();
    final controller = TextEditingController(text: Money.fmt(row.balance));
    final amount = await showDialog<int>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('${L.tr('سداد للمورد')} ${row.supplier.name}'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: '${L.tr('المبلغ (المستحق')} ${Money.fmt(row.balance)})',
          ),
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
    if (amount == null || !mounted) return;
    final user = state.currentUser;
    if (user == null) return;
    try {
      await state.suppliers.pay(
        supplierId: row.supplier.id,
        amount: amount,
        user: user,
      );
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${L.tr('تم السداد')} ${Money.fmtCurrency(amount)}')),
      );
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
        title: Text(L.tr('الموردون')),
        actions: [
          IconButton(onPressed: () => _edit(), icon: const Icon(Icons.add_business)),
        ],
      ),
      body: FutureBuilder<List<_SupplierRow>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snapshot.data!;
          if (rows.isEmpty) {
            return Center(
              child: Text(L.tr('لا يوجد موردون بعد'), style: const TextStyle(color: AppColors.muted)),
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
                  onTap: () => _edit(row.supplier),
                  title: Text(row.supplier.name,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  subtitle: Text(row.supplier.phone ?? L.tr('بدون هاتف'),
                      style: const TextStyle(fontSize: 11)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: L.tr('سداد للمورد'),
                        icon: const Icon(Icons.payments_outlined, size: 20),
                        onPressed: () => _pay(row),
                      ),
                      Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        Money.fmtCurrency(row.balance),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                          color: row.balance > 0 ? AppColors.danger : AppColors.muted,
                        ),
                      ),
                      Text(L.tr('مستحق'), style: const TextStyle(fontSize: 9, color: AppColors.muted)),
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

class _SupplierRow {
  const _SupplierRow(this.supplier, this.balance);

  final Supplier supplier;
  final int balance;
}
