/// المصروفات: تسجيل مصروف بفئة ومبلغ وملاحظة.
library;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// المصروفات التشغيلية.
class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  late Future<List<Expense>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = context.read<AppState>().expenses.recent();
  }

  Future<void> _add() async {
    final state = context.read<AppState>();
    final amountController = TextEditingController();
    final categoryController = TextEditingController(text: L.tr('مستلزمات'));
    final noteController = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(L.tr('مصروف جديد')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: L.tr('المبلغ (د.ل)')),
            ),
            const SizedBox(height: 10),
            TextField(controller: categoryController, decoration: InputDecoration(labelText: L.tr('التصنيف'))),
            const SizedBox(height: 10),
            TextField(controller: noteController, decoration: InputDecoration(labelText: L.tr('ملاحظة'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L.tr('إلغاء'))),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(L.tr('حفظ')),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    final amount = Money.parse(amountController.text);
    final user = state.currentUser;
    if (amount == null || amount <= 0 || user == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.tr('أدخل مبلغاً صحيحاً'))),
      );
      return;
    }
    await state.expenses.add(
      Expense(
        id: newId('e'),
        ts: DateTime.now().millisecondsSinceEpoch,
        amount: amount,
        category: categoryController.text.trim(),
        pay: 'كاش',
        note: noteController.text.trim().isEmpty ? null : noteController.text.trim(),
        userName: user.name,
      ),
      user: user,
    );
    if (!mounted) return;
    setState(_reload);
  }

  @override
  Widget build(BuildContext context) {
    final format = DateFormat('d MMM · HH:mm', 'ar');
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('المصروفات'))),
      floatingActionButton: FloatingActionButton(
        onPressed: _add,
        backgroundColor: context.gc.accent,
        child: const Icon(Icons.add, color: Colors.white),
      ),
      body: FutureBuilder<List<Expense>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final expenses = snapshot.data!;
          if (expenses.isEmpty) {
            return Center(
              child: Text(L.tr('لا مصروفات مسجّلة'), style: const TextStyle(color: AppColors.muted)),
            );
          }
          final total = expenses.fold<int>(0, (sum, expense) => sum + expense.amount);
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 80),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Text(L.tr('المجموع'), style: const TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Text(Money.fmtCurrency(total),
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              for (final expense in expenses)
                Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    title: Text(expense.category ?? L.tr('مصروف'),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    subtitle: Text(
                      '${format.format(DateTime.fromMillisecondsSinceEpoch(expense.ts))}'
                      '${expense.note == null ? '' : ' · ${expense.note}'}',
                      style: const TextStyle(fontSize: 10.5),
                    ),
                    trailing: Text(
                      Money.fmtCurrency(expense.amount),
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
