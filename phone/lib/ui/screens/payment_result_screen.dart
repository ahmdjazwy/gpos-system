/// شاشة نتيجة الدفع: تظهر بعد تأكيد الكاشير وقبل أي طباعة.
/// نجاح: "تم تأكيد الدفع" + زر طباعة الإيصال + زر بيع جديد.
/// فشل: "تم رفض الدفع" + إعادة المحاولة + رجوع للسلة (السلة تبقى كما هي).
library;

import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../theme/app_theme.dart';

/// نتيجة الدفع اللي يرجعها المستخدم: طباعة، إعادة محاولة، أو إغلاق.
enum PayOutcome { print, retry, close }

/// يفتح شاشة نتيجة الدفع. ترجع PayOutcome.
Future<PayOutcome> showPaymentResult(
  BuildContext context, {
  required bool ok,
  Sale? sale,
  String? message,
}) async {
  final outcome = await showDialog<PayOutcome>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PaymentResultDialog(ok: ok, sale: sale, message: message),
  );
  return outcome ?? PayOutcome.close;
}

class _PaymentResultDialog extends StatelessWidget {
  const _PaymentResultDialog({required this.ok, this.sale, this.message});

  final bool ok;
  final Sale? sale;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final accent = ok ? AppColors.success : AppColors.danger;
    return Dialog(
      backgroundColor: context.gc.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(ok ? Icons.check_circle : Icons.cancel, color: accent, size: 64),
            const SizedBox(height: 10),
            Text(
              ok ? L.tr('تم تأكيد الدفع') : L.tr('تم رفض الدفع'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: accent),
            ),
            const SizedBox(height: 6),
            if (ok && sale != null) ...[
              Text(
                Money.fmtCurrency(sale!.total),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${L.tr('فاتورة رقم')} ${sale!.number} · ${sale!.payMethod}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              if (sale!.change > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${L.tr('الباقي للزبون:')} ${Money.fmtCurrency(sale!.change)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w800, color: context.gc.accent),
                  ),
                ),
              const SizedBox(height: 6),
              Text(
                L.tr('البيع اتسجّل. تقدر تطبع الإيصال أو تبدأ بيع جديد.'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
              ),
            ] else ...[
              Text(
                message ?? L.tr('ما اتسجّل بيع، والسلة باقية زي ما هي.'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 18),
            if (ok) ...[
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(PayOutcome.print),
                icon: const Icon(Icons.print_outlined, size: 18),
                label: Text(L.tr('طباعة الإيصال')),
                style: FilledButton.styleFrom(
                  backgroundColor: context.gc.bar,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(PayOutcome.close),
                child: Text(L.tr('بيع جديد')),
              ),
            ] else ...[
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(PayOutcome.retry),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(L.tr('إعادة المحاولة')),
                style: FilledButton.styleFrom(
                  backgroundColor: context.gc.accent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(PayOutcome.close),
                child: Text(L.tr('رجوع للسلة')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
