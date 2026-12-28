/// ملخص اليوم للمالك: تنبيه داخل التطبيق الساعة 9 مساءً، وزر يفتح واتساب برسالة جاهزة.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/whatsapp.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';

/// يفتح نافذة ملخص اليوم (يستخدمها التنبيه التلقائي وزر "ملخص اليوم").
Future<void> showDailySummary(BuildContext context, {DailySummary? summary}) async {
  final state = context.read<AppState>();
  final data = summary ?? await state.todaySummary();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: dialogContext.gc.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Row(
        children: [
          const Icon(Icons.summarize_outlined, color: AppColors.palm),
          const SizedBox(width: 8),
          Expanded(
            child: Text(L.tr('ملخص اليوم'),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _row(L.tr('عدد الفواتير'), '${data.salesCount}'),
            _row(L.tr('المبيعات'), Money.fmtCurrency(data.revenue)),
            _row(L.tr('الربح'), Money.fmtCurrency(data.profit)),
            _row(L.tr('الكاش في الدرج'), Money.fmtCurrency(data.cashInDrawer)),
            _row(L.tr('المصروفات'), Money.fmtCurrency(data.expenses)),
            _row(L.tr('ديون جديدة'), Money.fmtCurrency(data.newDebts)),
            if (data.lowStock.isNotEmpty) ...[
              const Divider(),
              Text('${L.tr('أصناف قربت تخلص')}: ${data.lowStock.length}',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.danger)),
              for (final name in data.lowStock.take(6))
                Text('• $name', style: const TextStyle(fontSize: 11)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () async {
            final ok = await WhatsApp.open(
              phone: state.settings['owner_phone'],
              message: WhatsApp.dailySummaryText(
                shopName: state.settings['store_name'] ?? 'GPOS',
                date: data.date,
                salesCount: data.salesCount,
                revenue: data.revenue,
                profit: data.profit,
                cashInDrawer: data.cashInDrawer,
                expenses: data.expenses,
                newDebts: data.newDebts,
                lowStock: data.lowStock,
              ),
            );
            if (!ok && dialogContext.mounted) {
              ScaffoldMessenger.of(dialogContext).showSnackBar(
                SnackBar(content: Text(L.tr('ما قدرنا نفتح واتساب على هذا الجهاز'))),
              );
            }
          },
          icon: const Icon(Icons.chat, size: 18),
          label: Text(L.tr('واتساب')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(L.tr('تم')),
        ),
      ],
    ),
  );
}

Widget _row(String label, String value) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Text(label, style: const TextStyle(fontSize: 12)),
        const Spacer(),
        Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
      ],
    ),
  );
}

/// يظهر تنبيه الملخص مرة واحدة في اليوم بعد الساعة 9 مساءً (لو الخيار مفعّل).
Future<void> maybeShowDailySummary(BuildContext context) async {
  final state = context.read<AppState>();
  if ((state.settings['daily_summary_enabled'] ?? '1') != '1') return;
  final now = DateTime.now();
  if (now.hour < 21) return;
  final today = '${now.year}-${now.month}-${now.day}';
  if (state.settings['daily_summary_date'] == today) return;
  await state.saveSetting('daily_summary_date', today);
  if (!context.mounted) return;
  DailySummary summary;
  try {
    summary = await state.todaySummary();
  } catch (_) {
    return;
  }
  if (!context.mounted) return;
  await showDailySummary(context, summary: summary);
}

/// صفحة صغيرة تفتح ملخص اليوم (تُستخدم من قائمة "المزيد").
class DailySummaryLauncher extends StatefulWidget {
  const DailySummaryLauncher({super.key});

  @override
  State<DailySummaryLauncher> createState() => _DailySummaryLauncherState();
}

class _DailySummaryLauncherState extends State<DailySummaryLauncher> {
  bool _opened = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _opened) return;
      _opened = true;
      await showDailySummary(context);
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
