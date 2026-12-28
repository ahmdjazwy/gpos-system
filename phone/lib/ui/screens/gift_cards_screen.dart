/// بطاقات الهدايا: إصدار، شحن، ورصيد.
library;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// بطاقات الهدايا: الأرصدة، إنشاء بطاقة، وشحن رصيد.
class GiftCardsScreen extends StatefulWidget {
  const GiftCardsScreen({super.key});

  @override
  State<GiftCardsScreen> createState() => _GiftCardsScreenState();
}

class _GiftCardsScreenState extends State<GiftCardsScreen> {
  late Future<List<GiftCard>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = context.read<AppState>().giftCards.all();
  }

  void _refresh() {
    setState(_reload);
  }

  String get _user => context.read<AppState>().currentUser?.name ?? L.tr('مدير');

  Future<void> _create() async {
    final codeController = TextEditingController();
    final amountController = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(L.tr('بطاقة هدية جديدة')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: codeController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9]'))],
              decoration: InputDecoration(labelText: L.tr('رقم البطاقة')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: InputDecoration(labelText: L.tr('الرصيد (د.ل)')),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L.tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(L.tr('حفظ'))),
        ],
      ),
    );
    if (result != true || !mounted) return;
    final code = codeController.text.trim();
    final amount = Money.parse(amountController.text) ?? 0;
    if (code.isEmpty || amount <= 0) {
      _snack(L.tr('أدخل رقم البطاقة ومبلغ أكبر من صفر'));
      return;
    }
    final repo = context.read<AppState>().giftCards;
    final existing = await repo.byCode(code);
    if (!mounted) return;
    if (existing != null) {
      _snack(L.tr('فيه بطاقة بنفس الرقم'));
      return;
    }
    await repo.create(code: code, amount: amount, user: _user);
    if (!mounted) return;
    _refresh();
  }

  Future<void> _topUp(GiftCard card) async {
    final controller = TextEditingController();
    final amount = await showDialog<int>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('${L.tr('شحن بطاقة')} ${card.code}'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          decoration: InputDecoration(labelText: '${L.tr('المبلغ (الرصيد')} ${Money.fmt(card.balance)})'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(L.tr('إلغاء'))),
          FilledButton(
            onPressed: () => Navigator.pop(context, Money.parse(controller.text)),
            child: Text(L.tr('شحن')),
          ),
        ],
      ),
    );
    if (amount == null || amount <= 0 || !mounted) return;
    final repo = context.read<AppState>().giftCards;
    final user = _user;
    await repo.topUp(id: card.id, amount: amount, user: user);
    if (!mounted) return;
    _refresh();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('بطاقات الهدايا'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        backgroundColor: context.gc.bar,
        foregroundColor: const Color(0xFFF3EAD7),
        icon: const Icon(Icons.add_card),
        label: Text(L.tr('بطاقة جديدة')),
      ),
      body: FutureBuilder<List<GiftCard>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final cards = snapshot.data!;
          if (cards.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(L.tr('ما فيه بطاقات هدايا بعد.\nأضف بطاقة برقم ورصيد من الزر تحت.'),
                    textAlign: TextAlign.center),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
            itemCount: cards.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final card = cards[index];
              final empty = card.balance <= 0;
              return Card(
                child: ListTile(
                  onTap: () => _topUp(card),
                  leading: Icon(Icons.card_giftcard,
                      color: empty ? AppColors.muted : context.gc.bar),
                  title: Text(card.code,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  subtitle: Text(empty ? L.tr('الرصيد صفر') : '${L.tr('الرصيد')} ${Money.fmtCurrency(card.balance)}',
                      style: TextStyle(
                          fontSize: 12,
                          color: empty ? AppColors.muted : AppColors.ink)),
                  trailing: const Icon(Icons.add, color: AppColors.muted, size: 18),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
