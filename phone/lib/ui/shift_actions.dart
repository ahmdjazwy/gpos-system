/// إجراءات الوردية المشتركة: فتح وردية وإغلاقها مع عدّ الفئات.
/// تُستخدم من شاشة الورديات ومن زر الوردية في شاشة البيع.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/i18n.dart';
import '../core/money.dart';
import '../state/app_state.dart';
import 'theme/app_theme.dart';

/// يفتح وردية جديدة. يرجّع true لو انفتحت فعلاً.
Future<bool> openShiftFlow(BuildContext context, {AppState? appState}) async {
  final state = appState ?? context.read<AppState>();
  final controller = TextEditingController();
  final amount = await showDialog<int>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(L.tr('فتح وردية')),
      content: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: L.tr('عهدة البداية (د.ل)')),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(L.tr('إلغاء'))),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, Money.parse(controller.text) ?? 0),
          child: Text(L.tr('فتح')),
        ),
      ],
    ),
  );
  if (amount == null) return false;
  await state.openShift(amount);
  return true;
}

/// يغلق الوردية بعد عدّ الدرج. يرجّع الفرق بين المتوقع والمعدود، أو null لو ألغى.
Future<int?> closeShiftFlow(BuildContext context, {AppState? appState}) async {
  final state = appState ?? context.read<AppState>();
  final expected = await state.expectedCash();
  if (!context.mounted) return null;

  final typedController = TextEditingController();
  const denominations = <int>[50000, 20000, 10000, 5000, 1000, 500, 250];
  final counts = <int, TextEditingController>{
    for (final value in denominations) value: TextEditingController(),
  };
  int countedFromDenominations() => counts.entries.fold<int>(
      0, (sum, entry) => sum + entry.key * (int.tryParse(entry.value.text.trim()) ?? 0));

  final result = await showDialog<Map<String, Object?>>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(L.tr('إغلاق الوردية')),
      content: StatefulBuilder(
        builder: (builderContext, setDialogState) => SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${L.tr('المتوقع في الدرج:')} ${Money.fmtCurrency(expected)}',
                  style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 10),
              Text(L.tr('عدّ الفئات (اختياري):'),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              for (final value in denominations)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 90,
                        child: Text(Money.fmt(value), style: const TextStyle(fontSize: 12)),
                      ),
                      Expanded(
                        child: TextField(
                          controller: counts[value],
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(labelText: L.tr('العدد'), isDense: true),
                          onChanged: (_) => setDialogState(() {}),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Text('${L.tr('مجموع الفئات:')} ${Money.fmtCurrency(countedFromDenominations())}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              TextField(
                controller: typedController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: L.tr('المبلغ بعد العدّ (د.ل)')),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(L.tr('إلغاء'))),
        FilledButton(
          onPressed: () {
            final typed = Money.parse(typedController.text);
            final fromCounts = countedFromDenominations();
            final value = typed != null && typed > 0 ? typed : fromCounts;
            Navigator.pop(dialogContext, {
              'counted': value,
              'counts': {
                for (final entry in counts.entries)
                  if ((int.tryParse(entry.value.text.trim()) ?? 0) > 0)
                    entry.key: int.parse(entry.value.text.trim()),
              },
            });
          },
          child: Text(L.tr('إغلاق')),
        ),
      ],
    ),
  );
  if (result == null) return null;
  final counted = (result['counted'] as int?) ?? 0;
  if (counted < 0) return null;
  final closed = await state.closeShift(
    counted,
    counts: Map<int, int>.from(result['counts'] as Map),
  );
  return closed.difference ?? 0;
}

/// ورقة صغيرة تظهر عند لمس شريط الوردية: تفتح وردية أو تقفلها.
Future<void> showShiftSheet(BuildContext context) async {
  final state = context.read<AppState>();
  final shift = state.activeShift;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final colors = sheetContext.gc;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                shift == null ? L.tr('لا وردية مفتوحة') : L.tr('وردية مفتوحة'),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              if (shift != null) ...[
                const SizedBox(height: 6),
                Text(
                  '${shift.userName} · ${Money.fmtCurrency(shift.opening)}',
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ],
              const SizedBox(height: 14),
              if (shift == null)
                FilledButton.icon(
                  onPressed: () async {
                    Navigator.pop(sheetContext);
                    final opened = await openShiftFlow(context, appState: state);
                    if (opened && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(L.tr('الوردية اتفتحت'))),
                      );
                    }
                  },
                  icon: const Icon(Icons.lock_open),
                  label: Text(L.tr('بدء وردية')),
                )
              else
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: colors.accent),
                  onPressed: () async {
                    Navigator.pop(sheetContext);
                    final diff = await closeShiftFlow(context, appState: state);
                    if (diff != null && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(diff == 0
                              ? L.tr('الوردية اتقفلت والفرق صفر')
                              : '${L.tr('الفرق:')} ${Money.fmtCurrency(diff)}'),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.lock_outline),
                  label: Text(L.tr('إغلاق الوردية')),
                ),
            ],
          ),
        ),
      );
    },
  );
}
