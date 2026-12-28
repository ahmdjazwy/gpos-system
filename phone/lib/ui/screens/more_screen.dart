/// المزيد: بوابة لكل الشاشات الإدارية والإعدادات.
library;
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/daily_summary_dialog.dart';
import 'audit_screen.dart';
import 'customers_screen.dart';
import 'debts_screen.dart';
import 'sync_screen.dart';
import 'attendance_screen.dart';
import 'expenses_screen.dart';
import 'expiry_screen.dart';
import 'gift_cards_screen.dart';
import 'price_lists_screen.dart';
import 'help_screen.dart';
import 'orders_screen.dart';
import 'promotions_screen.dart';
import 'purchase_orders_screen.dart';
import 'purchases_screen.dart';
import 'settings_screen.dart';
import 'shifts_screen.dart';
import 'stock_count_screen.dart';
import 'whats_new_screen.dart';
import 'suppliers_screen.dart';
import '../../core/i18n.dart';

/// تبويب "المزيد": بوابة لكل الشاشات الإدارية.
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final items = <_MoreItem>[
      _MoreItem(L.tr('العملاء والديون'), L.tr('أرصدة الزبائن والسدادات'), Icons.people_alt_outlined,
          () => const CustomersScreen()),
      _MoreItem(L.tr('المزامنة بين جهازين'), L.tr('جهازين في نفس المحل بدون إنترنت'),
          Icons.sync_alt, () => const SyncScreen()),
      _MoreItem(L.tr('ملخص اليوم'), L.tr('مبيعات وكاش ومصروفات وديون، وزر واتساب'),
          Icons.summarize_outlined, () => const DailySummaryLauncher()),
      _MoreItem(L.tr('الديون وأعمارها'), L.tr('من عليه كم ومنذ متى، وتذكير واتساب'),
          Icons.hourglass_bottom_outlined, () => const DebtsScreen()),
      _MoreItem(L.tr('الموردون'), L.tr('أرصدة المستحق للموردين'), Icons.local_shipping_outlined,
          () => const SuppliersScreen()),
      _MoreItem(L.tr('المشتريات'), L.tr('تسجيل فواتير الشراء وزيادة المخزون'), Icons.shopping_cart_outlined,
          () => const PurchasesScreen()),
      _MoreItem(L.tr('أوامر الشراء'), L.tr('طلب من المورد واستلام كامل أو جزئي'),
          Icons.assignment_outlined, () => const PurchaseOrdersScreen()),
      _MoreItem(L.tr('الطلبات'), L.tr('استلام لاحق وتوصيل: معلق، جاهز، تم'),
          Icons.delivery_dining_outlined, () => const OrdersScreen()),
      _MoreItem(L.tr('المصروفات'), L.tr('إيجار، كهرباء، رواتب...'), Icons.payments_outlined,
          () => const ExpensesScreen()),
      _MoreItem(L.tr('بطاقات الهدايا'), L.tr('أرصدة البطاقات وإنشاء وشحن'), Icons.card_giftcard,
          () => const GiftCardsScreen()),
      _MoreItem(L.tr('قوائم الأسعار'), L.tr('سعر خاص لكل نوع زبون (جملة...)'), Icons.sell_outlined,
          () => const PriceListsScreen()),
      _MoreItem(L.tr('العروض التلقائية'), L.tr('خصم % عند كمية دنيا'), Icons.local_offer_outlined,
          () => const PromotionsScreen()),
      _MoreItem(L.tr('الصلاحية والمخزون الراكد'), L.tr('اللي قرب ينتهي واللي ما تحرك'),
          Icons.event_busy_outlined, () => const ExpiryScreen()),
      _MoreItem(L.tr('الجرد الدوري'), L.tr('عدّ الأصناف واعتماد الفروقات'),
          Icons.playlist_add_check, () => const StockCountScreen()),
      _MoreItem(L.tr('حضور الموظفين'), L.tr('تسجيل دخول وخروج الموظف وساعاته'),
          Icons.badge_outlined, () => const AttendanceScreen()),
      _MoreItem(L.tr('الورديات'), L.tr('فتح وإغلاق وردية الكاش'), Icons.lock_clock_outlined,
          () => const ShiftsScreen()),
      _MoreItem(L.tr('سجل التدقيق'), L.tr('كل عملية مسجّلة ومحمية'), Icons.verified_user_outlined,
          () => const AuditScreen()),
      _MoreItem(L.tr('مساعدة وأسئلة شائعة'), L.tr('شرح سريع يعمل بدون إنترنت'), Icons.help_outline,
          () => const HelpScreen()),
      _MoreItem(L.tr('ما الجديد'), L.tr('سجل إصدارات التطبيق'), Icons.new_releases_outlined,
          () => const WhatsNewScreen()),
      _MoreItem(L.tr('الإعدادات'), L.tr('بيانات المتجر وطرق الدفع'), Icons.settings_outlined,
          () => const SettingsScreen()),
    ];

    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('المزيد'))),
      body: ListView.separated(
        padding: const EdgeInsets.all(12),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final item = items[index];
          return Card(
            child: ListTile(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => item.builder()),
              ),
              leading: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: context.gc.bar.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(item.icon, color: context.gc.bar, size: 20),
              ),
              title: Text(item.title,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
              subtitle: Text(item.subtitle, style: const TextStyle(fontSize: 11)),
              trailing: const Icon(Icons.chevron_left, color: AppColors.muted),
            ),
          );
        },
      ),
    );
  }
}

class _MoreItem {
  const _MoreItem(this.title, this.subtitle, this.icon, this.builder);

  final String title;
  final String subtitle;
  final IconData icon;
  final Widget Function() builder;
}
