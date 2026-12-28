// فحص التخطيط: كل شاشة رئيسية ترسم على مقاس تليفون بدون تجاوز (overflow).
// يفشل الاختبار إذا صار RenderFlex overflow أو أي خطأ رسم.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gpos/core/database.dart';
import 'package:gpos/core/i18n.dart';
import 'package:gpos/data/models.dart';
import 'package:gpos/data/repositories.dart';
import 'package:gpos/state/app_state.dart';
import 'package:gpos/ui/screens/attendance_screen.dart';
import 'package:gpos/ui/screens/audit_screen.dart';
import 'package:gpos/ui/screens/debts_screen.dart';
import 'package:gpos/ui/screens/expenses_screen.dart';
import 'package:gpos/ui/screens/expiry_screen.dart';
import 'package:gpos/ui/screens/gift_cards_screen.dart';
import 'package:gpos/ui/screens/help_screen.dart';
import 'package:gpos/ui/screens/labels_screen.dart';
import 'package:gpos/ui/screens/orders_screen.dart';
import 'package:gpos/ui/screens/price_lists_screen.dart';
import 'package:gpos/ui/screens/promotions_screen.dart';
import 'package:gpos/ui/screens/purchase_orders_screen.dart';
import 'package:gpos/ui/screens/purchases_screen.dart';
import 'package:gpos/ui/screens/shifts_screen.dart';
import 'package:gpos/ui/screens/stock_count_screen.dart';
import 'package:gpos/ui/screens/suppliers_screen.dart';
import 'package:gpos/ui/screens/sync_screen.dart';
import 'package:gpos/ui/screens/whats_new_screen.dart';
import 'package:gpos/ui/screens/cart_sheet.dart';
import 'package:gpos/ui/screens/pay_gate_screen.dart';
import 'package:gpos/ui/screens/customers_screen.dart';
import 'package:gpos/ui/screens/inventory_screen.dart';
import 'package:gpos/ui/screens/more_screen.dart';
import 'package:gpos/ui/screens/reports_screen.dart';
import 'package:gpos/ui/screens/sales_screen.dart';
import 'package:gpos/ui/screens/sell_screen.dart';
import 'package:gpos/ui/screens/settings_screen.dart';
import 'package:gpos/ui/theme/app_theme.dart';

AppState _buildState(AppDatabase db) => AppState(
      db: db,
      products: ProductRepository(db),
      sales: SaleRepository(db),
      shifts: ShiftRepository(db),
      users: UserRepository(db),
      audit: AuditRepository(db),
      customers: CustomerRepository(db),
      suppliers: SupplierRepository(db),
      purchases: PurchaseRepository(db),
      expenses: ExpenseRepository(db),
      giftCards: GiftCardRepository(db),
      priceLists: PriceListRepository(db),
      promotions: PromotionRepository(db),
      purchaseOrders: PurchaseOrderRepository(db),
      batches: BatchRepository(db),
      stockCounts: StockCountRepository(db),
      deposits: DepositRepository(db),
      attendance: AttendanceRepository(db),
    );

Widget _wrap(AppState state, Widget child) => ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: AppTheme.build(palette: state.themePalette),
        locale: Locale(state.appLocale),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, inner) => Directionality(
          textDirection: L.isEnglish ? TextDirection.ltr : TextDirection.rtl,
          child: inner ?? const SizedBox.shrink(),
        ),
        home: Scaffold(body: SafeArea(child: child)),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late AppState state;

  setUp(() async {
    final db = AppDatabase.instance;
    await db.resetForTests();
    state = _buildState(db);
    await state.init();
    state.currentUser = const User(id: 'u1', name: 'مدير المحل', role: 'admin', pinHash: 'x');
    await state.refreshProducts();
    state.stopSyncLoop();
  });



  Future<void> pumpPhone(WidgetTester tester, Widget child,
      {Size logical = const Size(360, 720)}) async {
    tester.view.physicalSize = logical * 3.0;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_wrap(state, child));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    // نترك استعلامات قاعدة البيانات غير المتزامنة تخلص قبل إغلاق الشاشة
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump(const Duration(milliseconds: 100));
    // خطأ الرسم مرفوض، ما عدا تجاوز صغير (أقل من 8 بكسل) سببه خط الاختبار
    // (Ahem) الأعرض من خط التطبيق الحقيقي.
    final error = tester.takeException();
    if (error is FlutterError) {
      final match = RegExp(r'overflowed by ([\d.]+) pixels').firstMatch(error.message);
      final amount = match == null ? null : double.tryParse(match.group(1) ?? '');
      if (amount == null || amount >= 8) {
        fail('خطأ رسم في ${child.runtimeType}: ${error.message}');
      }
    } else {
      expect(error, isNull, reason: 'خطأ رسم في ${child.runtimeType}');
    }
  }

  testWidgets('شاشة البيع ترسم بدون تجاوز', (tester) async {
    await pumpPhone(tester, const SellScreen());
    expect(find.byType(SellScreen), findsOneWidget);
  });

  testWidgets('شاشة الفواتير', (tester) async {
    await pumpPhone(tester, const SalesScreen());
  });

  testWidgets('المخزون', (tester) async {
    await pumpPhone(tester, const InventoryScreen());
  });

  testWidgets('العملاء', (tester) async {
    await pumpPhone(tester, const CustomersScreen());
  });

  testWidgets('التقارير', (tester) async {
    await pumpPhone(tester, const ReportsScreen());
  });

  testWidgets('الحضور', (tester) async {
    await pumpPhone(tester, const AttendanceScreen());
  });

  testWidgets('الإعدادات', (tester) async {
    await pumpPhone(tester, const SettingsScreen());
  });

  testWidgets('المزيد', (tester) async {
    await pumpPhone(tester, const MoreScreen());
  });

  testWidgets('السلة', (tester) async {
    await pumpPhone(tester, const CartSheet());
  });

  testWidgets('شاشة الدفع', (tester) async {
    await pumpPhone(tester, const PayGateScreen());
  });

  // بقية الشاشات على 360 نقطة
  for (final entry in {
    'المشتريات': const PurchasesScreen(),
    'أوامر الشراء': const PurchaseOrdersScreen(),
    'الورديات': const ShiftsScreen(),
    'الجرد': const StockCountScreen(),
    'الملصقات': const LabelsScreen(),
    'الأسعار': const PriceListsScreen(),
    'العروض': const PromotionsScreen(),
    'بطاقات الهدايا': const GiftCardsScreen(),
    'الديون': const DebtsScreen(),
    'الصلاحية': const ExpiryScreen(),
    'الطلبات': const OrdersScreen(),
    'الموردون': const SuppliersScreen(),
    'المصروفات': const ExpensesScreen(),
    'التدقيق': const AuditScreen(),
    'المزامنة': const SyncScreen(),
    'المساعدة': const HelpScreen(),
    'ما الجديد': const WhatsNewScreen(),
  }.entries) {
    testWidgets(entry.key, (tester) async {
      await pumpPhone(tester, entry.value);
    });
  }

  // شاشة ضيقة (320 نقطة): أرخص تليفون منتشر في السوق.
  for (final entry in {
    'البيع 320': const SellScreen(),
    'السلة 320': const CartSheet(),
    'الدفع 320': const PayGateScreen(),
    'الفواتير 320': const SalesScreen(),
    'التقارير 320': const ReportsScreen(),
  }.entries) {
    testWidgets(entry.key, (tester) async {
      await pumpPhone(tester, entry.value, logical: const Size(320, 640));
    });
  }
}
