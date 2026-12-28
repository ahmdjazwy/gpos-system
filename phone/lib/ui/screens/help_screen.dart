/// المساعدة: خطوات مختصرة لأشهر المهام داخل المحل.
library;
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// مساعدة وأسئلة شائعة، تعمل بدون إنترنت.
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  static final List<(String, String)> _faq = [
    (L.tr('كيف أبيع؟'), L.tr('اختار الأصناف من شاشة البيع، اضغط السلة، بعدها الدفع. ما تتسجل الفاتورة إلا بعد تأكيد الدفع.')),
    (L.tr('كيف أرجع صنف؟'), L.tr('افتح الفاتورة من شاشة الفواتير واختار الاسترجاع. المبلغ يرجع بسعر السطر بعد الخصم، وأجور التوصيل ما ترجع.')),
    (L.tr('كيف أعمل خصم؟'), L.tr('من السلة تكتب مبلغ الخصم. لو كنت كاشير وتجاوزت النسبة المسموحة يطلب رقم المدير.')),
    (L.tr('كيف أضيف صنف؟'), L.tr('من تبويب المخزون، زر الإضافة. حدد السعر والكلفة والحد الأدنى والباركود.')),
    (L.tr('كيف أعمل جرد؟'), L.tr('المزيد ← الجرد الدوري، ابدأ جرد، عدّ الأصناف، وبعدها المدير يعتمد الفروقات.')),
    (L.tr('كيف أستلم بضاعة ناقصة؟'), L.tr('المزيد ← أوامر الشراء، افتح الأمر، اكتب الكمية اللي وصلت فقط، والباقي يظل في الأمر.')),
    (L.tr('كيف أطبع إيصال؟'), L.tr('بعد البيع يظهر الإيصال مع زر الطباعة، ويحتاج طابعة حرارية 80 ملم متصلة.')),
    (L.tr('كيف أنسخ بياناتي؟'), L.tr('الإعدادات ← نسخة احتياطية، وترسل الملف لنفسك. والاستعادة من نفس المكان.')),
    (L.tr('ليش توقف البيع؟'), L.tr('إما انتهت تجربة 14 يوم، أو تاريخ الجهاز رجع للخلف. الإعدادات تعرض السبب.')),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('مساعدة'))),
      body: ListView.separated(
        padding: const EdgeInsets.all(12),
        itemCount: _faq.length,
        separatorBuilder: (_, __) => const SizedBox(height: 6),
        itemBuilder: (context, index) {
          final entry = _faq[index];
          return Card(
            child: ExpansionTile(
              title: Text(entry.$1,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(entry.$2, style: const TextStyle(fontSize: 12)),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
