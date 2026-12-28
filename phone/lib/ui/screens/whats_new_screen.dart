/// الجديد في هذا الإصدار: ملخص تغييرات كل نسخة.
library;
import 'package:flutter/material.dart';

import '../../core/build_config.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// ما الجديد: سجل الإصدارات داخل التطبيق، بدون إنترنت.
class WhatsNewScreen extends StatelessWidget {
  const WhatsNewScreen({super.key});

  static final List<Map<String, Object>> _releases = [
    {
      'v': '1.5.2',
      'title': L.tr('نسخة التكافؤ الكامل مع الكمبيوتر'),
      'items': [
        L.tr('فواتير معلّقة: تعلّق سلة الزبون وترجعها له بعدين.'),
        L.tr('عربون على الطلب ينزل من الدين ويظهر في الفاتورة.'),
        L.tr('منع البيع عند صفر مخزون، مع مفتاح واستثناء لكل صنف.'),
        L.tr('مزامنة جهازين على نفس الشبكة أو هوت سبوت كل 10 ثواني.'),
        L.tr('نبض اليوم أعلى شاشة البيع: مبيعات، كاش، ديون، نواقص، صلاحية.'),
        L.tr('استيراد أصناف من ملف CSV، وحضور وانصراف الموظفين.'),
        L.tr('مبيعات الموظفين وقيمة المخزون والمقارنة بأمس.'),
        L.tr('واتساب: فاتورة، تذكير دين، مندوب، وملخص يومي.'),
        L.tr('الفاتورة تطبع اسم الزبون وهاتفه والعربون.'),
      ],
    },
    {
      'v': '1.5',
      'title': L.tr('الولاء والعروض والمخزون المتقدم'),
      'items': [
        L.tr('نقاط ولاء وقوائم أسعار وعروض تلقائية.'),
        L.tr('أوامر شراء وتشغيلات صلاحية وجرد دوري.'),
        L.tr('طرق دفع متعددة وجلسات كاش لكل كاشير.'),
      ],
    },
    {
      'v': '1.3',
      'title': L.tr('التكافؤ مع نسخة الكمبيوتر'),
      'items': [
        L.tr('سطر مبلغ حر في الفاتورة (خدمة أو طلب خاص).'),
        L.tr('موافقة المدير على الخصم الزائد للكاشير.'),
        L.tr('قفل الدخول بعد 5 محاولات خاطئة.'),
        L.tr('سداد الموردين كحركة صندوق مستقلة.'),
        L.tr('إلغاء آخر فاتورة مع رجوع المخزون والنقاط.'),
        L.tr('ضريبة المرتجع تُخصم من تقرير الضريبة.'),
      ],
    },
    {
      'v': '1.2.9',
      'title': L.tr('اختبارات محاسبية'),
      'items': [
        L.tr('محاكاة يوم محل كامل ومطابقة الأرقام بالملّيم.'),
        L.tr('إصلاح خلل كان يمنع حفظ البيع.'),
      ],
    },
    {
      'v': '1.2.8',
      'title': L.tr('الحماية والنسخ'),
      'items': [
        L.tr('نسخة احتياطية بضغطة واستعادة.'),
        L.tr('ترخيص بدون إنترنت وتجربة 14 يوم.'),
      ],
    },
    {
      'v': '1.2.3',
      'title': L.tr('أوامر الشراء والجرد'),
      'items': [
        L.tr('أوامر شراء باستلام جزئي.'),
        L.tr('صلاحية الدفعات والمخزون الراكد.'),
        L.tr('جرد دوري باعتماد المدير.'),
      ],
    },
    {
      'v': '1.2.0',
      'title': L.tr('الدفع خطوة مستقلة'),
      'items': [
        L.tr('شاشة دفع بتأكيد قبل تسجيل البيع.'),
        L.tr('الباقي للزبون وبطاقات الهدايا.'),
      ],
    },
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('ما الجديد'))),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: context.gc.bar),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('${L.tr('نسختك الحالية')} ${BuildConfig.version}',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                  ),
                ],
              ),
            ),
          ),
          for (final release in _releases)
            Card(
              margin: const EdgeInsets.only(top: 8),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${release['v']} · ${release['title']}',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                    const SizedBox(height: 6),
                    for (final item in (release['items'] as List<String>))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('• ', style: TextStyle(fontSize: 12)),
                            Expanded(
                              child: Text(item, style: const TextStyle(fontSize: 12)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
